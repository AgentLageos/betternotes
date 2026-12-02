//! PDF pages via pdfium (M6, D8): opening a PDF stored anywhere in a file (the `pdf` block of a
//! `.bnf`, or an original `.pdf` while importing), page sizes, rendering any part of a page at any
//! resolution, and saving a copy without encryption (password-protected PDFs, R3-05).
//!
//! pdfium is not thread-safe, so a single worker thread owns the library and every document; the
//! public functions send it a job and wait for the answer. The library is loaded at runtime
//! (`libloading`) from the prebuilt binaries of `tool/fetch_pdfium.sh`.
//!
//! Documents are read on demand through pdfium's custom file access: only the byte ranges pdfium
//! asks for are read, so a PDF of hundreds of MB is never held in memory.
use std::collections::HashMap;
use std::ffi::{c_char, c_int, c_uchar, c_ulong, c_void, CString};
use std::fs::File;
use std::sync::mpsc::{channel, Sender};
use std::sync::{Mutex, OnceLock};
use std::thread;

use libloading::Library;

/// Why a call failed.
#[derive(Debug, Clone, PartialEq)]
pub enum PdfFailure {
    /// The PDF is encrypted and the password is missing or wrong.
    Password,
    /// Anything else, with a message for the log / the user.
    Other(String),
}

impl std::fmt::Display for PdfFailure {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            PdfFailure::Password => write!(f, "password required"),
            PdfFailure::Other(message) => write!(f, "{message}"),
        }
    }
}

pub type PdfResult<T> = Result<T, PdfFailure>;

fn other<T>(message: impl Into<String>) -> PdfResult<T> {
    Err(PdfFailure::Other(message.into()))
}

/// An opened document: its handle and the size of each page in points (1/72 inch), after the
/// page's rotation and crop box (as it is shown).
#[derive(Debug, Clone)]
pub struct OpenedPdf {
    pub handle: u64,
    pub page_sizes: Vec<(f32, f32)>,
}

// ============================================================
// pdfium C API (the few functions used; fpdfview.h, fpdf_save.h)
// ============================================================

type Doc = *mut c_void;
type Page = *mut c_void;
type Bitmap = *mut c_void;

#[repr(C)]
struct FileAccess {
    file_len: c_ulong,
    get_block: extern "C" fn(param: *mut c_void, position: c_ulong, buf: *mut c_uchar, size: c_ulong) -> c_int,
    param: *mut c_void,
}

#[repr(C)]
struct FileWrite {
    version: c_int,
    write_block: extern "C" fn(this: *mut FileWrite, data: *const c_void, size: c_ulong) -> c_int,
}

/// [`FileWrite`] followed by the state of the write (pdfium hands back the pointer it was given).
#[repr(C)]
struct FileWriter {
    base: FileWrite,
    out: *mut Vec<u8>,
}

#[repr(C)]
struct SizeF {
    width: f32,
    height: f32,
}

const ERR_PASSWORD: c_ulong = 4;
const BITMAP_BGRA: c_int = 4;
/// Annotations (highlights, notes, form field appearances) are drawn too.
const RENDER_ANNOT: c_int = 0x01;
/// Bytes in R, G, B, A order instead of B, G, R, A.
const RENDER_REVERSE_BYTE_ORDER: c_int = 0x10;
const SAVE_REMOVE_SECURITY: c_ulong = 3;

struct Api {
    _library: Library,
    load_custom_document: unsafe extern "C" fn(*mut FileAccess, *const c_char) -> Doc,
    get_last_error: unsafe extern "C" fn() -> c_ulong,
    close_document: unsafe extern "C" fn(Doc),
    get_page_count: unsafe extern "C" fn(Doc) -> c_int,
    get_page_size_by_index_f: unsafe extern "C" fn(Doc, c_int, *mut SizeF) -> c_int,
    load_page: unsafe extern "C" fn(Doc, c_int) -> Page,
    close_page: unsafe extern "C" fn(Page),
    bitmap_create_ex: unsafe extern "C" fn(c_int, c_int, c_int, *mut c_void, c_int) -> Bitmap,
    bitmap_destroy: unsafe extern "C" fn(Bitmap),
    render_page_bitmap: unsafe extern "C" fn(Bitmap, Page, c_int, c_int, c_int, c_int, c_int, c_int),
    save_as_copy: unsafe extern "C" fn(Doc, *mut FileWrite, c_ulong) -> c_int,
    get_security_handler_revision: unsafe extern "C" fn(Doc) -> c_int,
}

impl Api {
    fn load(path: &str) -> PdfResult<Api> {
        // SAFETY: loading pdfium runs no code with preconditions beyond its own initializers.
        let library = unsafe { Library::new(path) }.map_err(|e| PdfFailure::Other(format!("loading {path}: {e}")))?;
        macro_rules! symbol {
            ($name:literal) => {
                // SAFETY: the types above match the declarations in pdfium's public headers.
                *unsafe { library.get(concat!($name, "\0").as_bytes()) }
                    .map_err(|e| PdfFailure::Other(format!("{}: {e}", $name)))?
            };
        }
        let init: unsafe extern "C" fn() = symbol!("FPDF_InitLibrary");
        let api = Api {
            load_custom_document: symbol!("FPDF_LoadCustomDocument"),
            get_last_error: symbol!("FPDF_GetLastError"),
            close_document: symbol!("FPDF_CloseDocument"),
            get_page_count: symbol!("FPDF_GetPageCount"),
            get_page_size_by_index_f: symbol!("FPDF_GetPageSizeByIndexF"),
            load_page: symbol!("FPDF_LoadPage"),
            close_page: symbol!("FPDF_ClosePage"),
            bitmap_create_ex: symbol!("FPDFBitmap_CreateEx"),
            bitmap_destroy: symbol!("FPDFBitmap_Destroy"),
            render_page_bitmap: symbol!("FPDF_RenderPageBitmap"),
            save_as_copy: symbol!("FPDF_SaveAsCopy"),
            get_security_handler_revision: symbol!("FPDF_GetSecurityHandlerRevision"),
            _library: library,
        };
        // SAFETY: called once, before any other pdfium function (only the worker thread calls it).
        unsafe { init() };
        Ok(api)
    }
}

// ============================================================
// Reading a byte range of a file
// ============================================================

/// The bytes `offset..offset + length` of a file, as pdfium reads them.
struct Source {
    file: File,
    offset: u64,
    length: u64,
}

impl Source {
    fn read(&self, position: u64, buf: &mut [u8]) -> bool {
        if position.checked_add(buf.len() as u64).is_none_or(|end| end > self.length) {
            return false;
        }
        read_exact_at(&self.file, buf, self.offset + position).is_ok()
    }
}

#[cfg(unix)]
fn read_exact_at(file: &File, buf: &mut [u8], offset: u64) -> std::io::Result<()> {
    std::os::unix::fs::FileExt::read_exact_at(file, buf, offset)
}

#[cfg(windows)]
fn read_exact_at(file: &File, mut buf: &mut [u8], mut offset: u64) -> std::io::Result<()> {
    use std::os::windows::fs::FileExt;
    while !buf.is_empty() {
        let n = file.seek_read(buf, offset)?;
        if n == 0 {
            return Err(std::io::ErrorKind::UnexpectedEof.into());
        }
        buf = &mut buf[n..];
        offset += n as u64;
    }
    Ok(())
}

// `c_ulong` is 64 bits on Linux/Android but 32 on Windows, so the casts are needed there.
#[allow(clippy::unnecessary_cast)]
extern "C" fn get_block(param: *mut c_void, position: c_ulong, buf: *mut c_uchar, size: c_ulong) -> c_int {
    // SAFETY: `param` is the `Source` of an open document (it lives as long as the document) and
    // pdfium hands a buffer of `size` bytes.
    let source = unsafe { &*(param as *const Source) };
    let buf = unsafe { std::slice::from_raw_parts_mut(buf, size as usize) };
    source.read(position as u64, buf) as c_int
}

extern "C" fn write_block(this: *mut FileWrite, data: *const c_void, size: c_ulong) -> c_int {
    // SAFETY: `this` is the `FileWriter` passed to FPDF_SaveAsCopy; `data` holds `size` bytes.
    let writer = unsafe { &mut *(this as *mut FileWriter) };
    let data = unsafe { std::slice::from_raw_parts(data as *const u8, size as usize) };
    unsafe { &mut *writer.out }.extend_from_slice(data);
    1
}

// ============================================================
// Worker thread
// ============================================================

struct OpenDoc {
    doc: Doc,
    // pdfium reads through these while the document is open.
    _source: Box<Source>,
    _access: Box<FileAccess>,
}

struct State {
    api: Api,
    docs: HashMap<u64, OpenDoc>,
    next_handle: u64,
}

type Job = Box<dyn FnOnce(&mut State) + Send>;

static WORKER: OnceLock<Sender<Job>> = OnceLock::new();
/// Serializes [`init`] calls.
static INIT: Mutex<()> = Mutex::new(());

/// Loads pdfium from `library_path` and starts the worker thread. Later calls do nothing.
pub fn init(library_path: &str) -> PdfResult<()> {
    let _guard = INIT.lock().unwrap_or_else(|e| e.into_inner());
    if WORKER.get().is_some() {
        return Ok(());
    }
    let (ready_tx, ready_rx) = channel();
    let (tx, rx) = channel::<Job>();
    let path = library_path.to_string();
    thread::Builder::new()
        .name("pdfium".into())
        .spawn(move || {
            let api = match Api::load(&path) {
                Ok(api) => api,
                Err(e) => {
                    let _ = ready_tx.send(Err(e));
                    return;
                }
            };
            let _ = ready_tx.send(Ok(()));
            let mut state = State { api, docs: HashMap::new(), next_handle: 1 };
            for job in rx {
                job(&mut state);
            }
        })
        .map_err(|e| PdfFailure::Other(format!("starting the pdfium thread: {e}")))?;
    ready_rx.recv().map_err(|_| PdfFailure::Other("pdfium thread ended".into()))??;
    let _ = WORKER.set(tx);
    Ok(())
}

/// Runs `job` on the worker thread and returns its result.
fn run<T: Send + 'static>(job: impl FnOnce(&mut State) -> PdfResult<T> + Send + 'static) -> PdfResult<T> {
    let Some(worker) = WORKER.get() else {
        return other("pdfium is not loaded");
    };
    let (tx, rx) = channel();
    worker
        .send(Box::new(move |state| {
            let _ = tx.send(job(state));
        }))
        .map_err(|_| PdfFailure::Other("pdfium thread ended".into()))?;
    rx.recv().map_err(|_| PdfFailure::Other("pdfium thread ended".into()))?
}

/// Opens the PDF in bytes `offset..offset + length` of the file at `path`.
#[allow(clippy::unnecessary_cast)] // c_ulong: see get_block
pub fn open(path: &str, offset: u64, length: u64, password: Option<String>) -> PdfResult<OpenedPdf> {
    let path = path.to_string();
    run(move |state| {
        let file = File::open(&path).map_err(|e| PdfFailure::Other(format!("{path}: {e}")))?;
        let file_length = file.metadata().map_err(|e| PdfFailure::Other(format!("{path}: {e}")))?.len();
        if offset.checked_add(length).is_none_or(|end| end > file_length) {
            return other(format!("{path}: bytes {offset}+{length} lie outside the file ({file_length})"));
        }
        if length > c_ulong::MAX as u64 {
            return other("PDF too large for this platform");
        }
        let password = match password {
            Some(p) => Some(CString::new(p).map_err(|_| PdfFailure::Password)?),
            None => None,
        };
        let source = Box::new(Source { file, offset, length });
        let mut access = Box::new(FileAccess {
            file_len: length as c_ulong,
            get_block,
            param: &*source as *const Source as *mut c_void,
        });
        let api = &state.api;
        // SAFETY: `access` and `source` are kept with the document until it is closed.
        let doc = unsafe {
            (api.load_custom_document)(&mut *access, password.as_ref().map_or(std::ptr::null(), |p| p.as_ptr()))
        };
        if doc.is_null() {
            let error = unsafe { (api.get_last_error)() };
            return if error == ERR_PASSWORD { Err(PdfFailure::Password) } else { other(format!("not a readable PDF (pdfium error {error})")) };
        }
        let count = unsafe { (api.get_page_count)(doc) }.max(0);
        let mut page_sizes = Vec::with_capacity(count as usize);
        for i in 0..count {
            let mut size = SizeF { width: 0.0, height: 0.0 };
            if unsafe { (api.get_page_size_by_index_f)(doc, i, &mut size) } == 0 {
                unsafe { (api.close_document)(doc) };
                return other(format!("page {} has no size", i + 1));
            }
            page_sizes.push((size.width, size.height));
        }
        let handle = state.next_handle;
        state.next_handle += 1;
        state.docs.insert(handle, OpenDoc { doc, _source: source, _access: access });
        Ok(OpenedPdf { handle, page_sizes })
    })
}

/// Renders part of page `page` (0-based): the page is scaled to `page_width` × `page_height` px
/// and the rectangle at `x`, `y` with `width` × `height` px of that is returned as RGBA bytes
/// (row by row, opaque, white where the page has nothing).
#[allow(clippy::too_many_arguments)]
pub fn render(handle: u64, page: u32, page_width: u32, page_height: u32, x: i32, y: i32, width: u32, height: u32) -> PdfResult<Vec<u8>> {
    const MAX_SIDE: u32 = 16384;
    if width == 0 || height == 0 || width > MAX_SIDE || height > MAX_SIDE || page_width > 1 << 20 || page_height > 1 << 20 {
        return other(format!("invalid render size {width}×{height} of {page_width}×{page_height}"));
    }
    run(move |state| {
        let api = &state.api;
        let Some(open) = state.docs.get(&handle) else {
            return other(format!("no open PDF {handle}"));
        };
        let raw_page = unsafe { (api.load_page)(open.doc, page as c_int) };
        if raw_page.is_null() {
            return other(format!("page {} could not be loaded", page + 1));
        }
        let mut pixels = vec![0xFFu8; width as usize * height as usize * 4];
        // SAFETY: the bitmap uses `pixels` (width × height × 4 bytes, stride width × 4) and is
        // destroyed before `pixels` is moved.
        unsafe {
            let bitmap = (api.bitmap_create_ex)(width as c_int, height as c_int, BITMAP_BGRA, pixels.as_mut_ptr() as *mut c_void, (width * 4) as c_int);
            if bitmap.is_null() {
                (api.close_page)(raw_page);
                return other("no memory for the page bitmap");
            }
            (api.render_page_bitmap)(bitmap, raw_page, -x, -y, page_width as c_int, page_height as c_int, 0, RENDER_ANNOT | RENDER_REVERSE_BYTE_ORDER);
            (api.bitmap_destroy)(bitmap);
            (api.close_page)(raw_page);
        }
        Ok(pixels)
    })
}

/// The whole page `page` (0-based) at `width` × `height` px as a JPEG of `quality` (1–100). For
/// the old import, which stores pages as pictures (developer setting). The encoding runs on the
/// calling thread, not the pdfium thread.
pub fn render_jpeg(handle: u64, page: u32, width: u32, height: u32, quality: u8) -> PdfResult<Vec<u8>> {
    if width > u16::MAX as u32 || height > u16::MAX as u32 {
        return other(format!("JPEG too large: {width}×{height}"));
    }
    let pixels = render(handle, page, width, height, 0, 0, width, height)?;
    let mut out = Vec::new();
    jpeg_encoder::Encoder::new(&mut out, quality.clamp(1, 100))
        .encode(&pixels, width as u16, height as u16, jpeg_encoder::ColorType::Rgba)
        .map_err(|e| PdfFailure::Other(format!("JPEG: {e}")))?;
    Ok(out)
}

/// Whether the document is encrypted (opened with a password).
pub fn is_encrypted(handle: u64) -> PdfResult<bool> {
    run(move |state| {
        let Some(open) = state.docs.get(&handle) else {
            return other(format!("no open PDF {handle}"));
        };
        Ok(unsafe { (state.api.get_security_handler_revision)(open.doc) } != -1)
    })
}

/// The document as a PDF without encryption (it must have been opened with its password).
pub fn save_decrypted(handle: u64) -> PdfResult<Vec<u8>> {
    run(move |state| {
        let Some(open) = state.docs.get(&handle) else {
            return other(format!("no open PDF {handle}"));
        };
        let mut out = Vec::new();
        let mut writer = FileWriter { base: FileWrite { version: 1, write_block }, out: &mut out };
        // SAFETY: `writer` outlives the call; pdfium passes it back to `write_block`.
        let ok = unsafe { (state.api.save_as_copy)(open.doc, &mut writer.base, SAVE_REMOVE_SECURITY) };
        if ok == 0 {
            return other("saving the PDF without encryption failed");
        }
        Ok(out)
    })
}

/// Closes a document; unknown handles are ignored.
pub fn close(handle: u64) {
    let _ = run(move |state| {
        if let Some(open) = state.docs.remove(&handle) {
            unsafe { (state.api.close_document)(open.doc) };
        }
        Ok(())
    });
}

#[cfg(test)]
mod tests {
    //! Need the Linux pdfium from `tool/fetch_pdfium.sh`; skipped (passing) without it.
    use super::*;
    use std::io::Write;

    fn library() -> Option<String> {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../third_party/pdfium/linux-x64/libpdfium.so");
        std::path::Path::new(path).exists().then(|| path.to_string())
    }

    /// A one-page PDF (200 × 100 pt) with a black 100 × 50 rectangle in its lower left quarter.
    pub(crate) fn sample_pdf() -> Vec<u8> {
        let content = "0 0 0 rg 0 0 100 50 re f";
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>".to_string(),
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".to_string(),
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Contents 4 0 R >>".to_string(),
            format!("<< /Length {} >>\nstream\n{content}\nendstream", content.len()),
        ];
        let mut pdf = b"%PDF-1.4\n".to_vec();
        let mut offsets = vec![];
        for (i, object) in objects.iter().enumerate() {
            offsets.push(pdf.len());
            pdf.extend_from_slice(format!("{} 0 obj\n{object}\nendobj\n", i + 1).as_bytes());
        }
        let xref = pdf.len();
        pdf.extend_from_slice(format!("xref\n0 {}\n0000000000 65535 f \n", objects.len() + 1).as_bytes());
        for offset in offsets {
            pdf.extend_from_slice(format!("{offset:010} 00000 n \n").as_bytes());
        }
        pdf.extend_from_slice(format!("trailer\n<< /Size {} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n", objects.len() + 1).as_bytes());
        pdf
    }

    #[test]
    fn opens_a_pdf_inside_a_file_and_renders_parts_of_a_page() {
        let Some(lib) = library() else { return };
        init(&lib).unwrap();
        // The PDF sits between other bytes, like a block in a .bnf file.
        let pdf = sample_pdf();
        let path = std::env::temp_dir().join(format!("fn_pdf_test_{}.bin", std::process::id()));
        let mut file = File::create(&path).unwrap();
        file.write_all(b"0123456789").unwrap();
        file.write_all(&pdf).unwrap();
        file.write_all(b"trailing").unwrap();
        drop(file);

        let opened = open(path.to_str().unwrap(), 10, pdf.len() as u64, None).unwrap();
        assert_eq!(opened.page_sizes, vec![(200.0, 100.0)]);
        assert!(!is_encrypted(opened.handle).unwrap());

        // Whole page at 1 px per point: black in the lower left, white elsewhere.
        let pixels = render(opened.handle, 0, 200, 100, 0, 0, 200, 100).unwrap();
        let at = |p: &[u8], w: usize, x: usize, y: usize| p[(y * w + x) * 4..(y * w + x) * 4 + 4].to_vec();
        assert_eq!(at(&pixels, 200, 10, 90), vec![0, 0, 0, 255]);
        assert_eq!(at(&pixels, 200, 150, 20), vec![255, 255, 255, 255]);

        // The upper right 50 × 50 px of the page scaled to 400 × 200: all white; the lower left: black.
        let white = render(opened.handle, 0, 400, 200, 350, 0, 50, 50).unwrap();
        assert!(white.iter().all(|&b| b == 255));
        let black = render(opened.handle, 0, 400, 200, 0, 150, 50, 50).unwrap();
        assert!(black.chunks(4).all(|p| p == [0, 0, 0, 255]));

        let jpeg = render_jpeg(opened.handle, 0, 200, 100, 90).unwrap();
        assert_eq!(&jpeg[..3], &[0xFF, 0xD8, 0xFF], "a JPEG");

        assert!(render(opened.handle, 1, 200, 100, 0, 0, 10, 10).is_err(), "no page 2");
        close(opened.handle);
        assert!(render(opened.handle, 0, 200, 100, 0, 0, 10, 10).is_err(), "closed");
        std::fs::remove_file(&path).unwrap();
    }

    #[test]
    fn garbage_is_not_a_pdf() {
        let Some(lib) = library() else { return };
        init(&lib).unwrap();
        let path = std::env::temp_dir().join(format!("fn_pdf_garbage_{}.bin", std::process::id()));
        std::fs::write(&path, b"this is not a pdf at all").unwrap();
        assert!(matches!(open(path.to_str().unwrap(), 0, 24, None), Err(PdfFailure::Other(_))));
        assert!(open(path.to_str().unwrap(), 0, 999, None).is_err(), "range outside the file");
        std::fs::remove_file(&path).unwrap();
    }
}
