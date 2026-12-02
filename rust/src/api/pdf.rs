//! Dart-facing API of the PDF engine (M6, [`crate::engine::pdf`]). All calls are async: they run
//! on frb's worker pool and wait for the pdfium thread.

use crate::engine::pdf::{self, PdfFailure};

/// Error of a PDF call. `password`: the PDF is encrypted and the password is missing or wrong.
#[derive(Debug)]
pub struct PdfError {
    pub password: bool,
    pub message: String,
}

impl From<PdfFailure> for PdfError {
    fn from(failure: PdfFailure) -> Self {
        PdfError { password: failure == PdfFailure::Password, message: failure.to_string() }
    }
}

/// An open PDF. `page_sizes` holds width, height per page in points (1/72 inch), as shown (after
/// the page's rotation and crop box).
pub struct PdfInfo {
    pub handle: i64,
    pub page_sizes: Vec<f32>,
}

/// Loads pdfium from `library_path` (once; later calls do nothing).
pub fn pdf_init(library_path: String) -> Result<(), PdfError> {
    Ok(pdf::init(&library_path)?)
}

/// Opens the PDF in bytes `offset..offset + length` of the file at `path` (a `pdf` block of a
/// `.bnf`, or a whole `.pdf` file).
pub fn pdf_open(path: String, offset: i64, length: i64, password: Option<String>) -> Result<PdfInfo, PdfError> {
    if offset < 0 || length < 0 {
        return Err(PdfFailure::Other("negative offset or length".into()).into());
    }
    let opened = pdf::open(&path, offset as u64, length as u64, password)?;
    Ok(PdfInfo {
        handle: opened.handle as i64,
        page_sizes: opened.page_sizes.iter().flat_map(|&(w, h)| [w, h]).collect(),
    })
}

/// RGBA pixels (opaque) of the rectangle `x`, `y`, `width` × `height` px of page `page` (0-based)
/// scaled to `page_width` × `page_height` px.
#[allow(clippy::too_many_arguments)]
pub fn pdf_render(handle: i64, page: u32, page_width: u32, page_height: u32, x: i32, y: i32, width: u32, height: u32) -> Result<Vec<u8>, PdfError> {
    Ok(pdf::render(handle as u64, page, page_width, page_height, x, y, width, height)?)
}

/// The whole page `page` (0-based) at `width` × `height` px as a JPEG of `quality` (1–100), for
/// importing pages as pictures (the old import, developer setting).
pub fn pdf_render_jpeg(handle: i64, page: u32, width: u32, height: u32, quality: u8) -> Result<Vec<u8>, PdfError> {
    Ok(pdf::render_jpeg(handle as u64, page, width, height, quality)?)
}

/// Whether the PDF is encrypted.
pub fn pdf_is_encrypted(handle: i64) -> Result<bool, PdfError> {
    Ok(pdf::is_encrypted(handle as u64)?)
}

/// The PDF without encryption (opened with its password before).
pub fn pdf_save_decrypted(handle: i64) -> Result<Vec<u8>, PdfError> {
    Ok(pdf::save_decrypted(handle as u64)?)
}

pub fn pdf_close(handle: i64) {
    pdf::close(handle as u64);
}
