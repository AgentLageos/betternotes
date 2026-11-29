//! Page mirror for the mesh renderer (R12-01, first in-app version).
//!
//! Dart owns the documents (D4) and reports changes per page: strokes added or removed, strokes
//! hidden (being erased or moved by a selection), background strokes replaced. These calls only
//! store data and bump the page's version. Meshes are built when Dart asks for them
//! ([`MeshPages::fetch`], meant to run off the UI thread): each stroke's mesh is built once and
//! kept; the page's visible strokes are then packed into chunks for `Canvas.drawVertices`.
//!
//! Chunks hold strokes of one colour (one draw call each, painted with that colour), keep the
//! stroke order (so overlaps look the same as with the old renderer) and have at most
//! [`CHUNK_VERTICES`] vertices (cheap to re-send after a change, R7-05).
//!
//! Detail levels (R8-03): meshes are built per level, lazily, for the level Dart asks for
//! ([`level_for`] picks it from the device pixels per mm). Each stroke keeps the meshes of the levels
//! built so far, so switching back is only packing.
//!
//! Markers (ET-02) are not packed with the ink: per colour, the visible markers of a page are
//! merged into one mesh without overlaps ([`super::marker`]) and returned separately, so Dart can
//! draw them see-through under the ink. Merged meshes are cached per level and colour until a
//! marker of that colour changes or the set of visible ones does.
//!
//! Not yet (later roadmap items): re-sending only changed chunks (R8-02), selection moves without
//! rebuilding (R10-03).
use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex};

use super::geometry::Point;
use super::marker;
use super::dash::Dash;
use super::mesh::{stroke_mesh_dashed, stroke_mesh_rough, MeshParams, StrokeMesh, NO_ROUND_JOINS};

/// Soft size limit of a chunk (R7-05: ~8k vertices keeps re-sending a chunk under 1 ms).
pub const CHUNK_VERTICES: usize = 8000;
/// Hard limit of one `Vertices` object (16-bit indices).
const MAX_VERTICES: usize = 65535;

/// Number of detail levels (R8-03). Level 0 is the finest.
pub const LEVELS: usize = 5;
/// Device pixels per mm from which level 0 is used: the editor's maximum zoom (16) × the tablet's
/// device pixel ratio (2.5) = 40 px/mm; level 0 covers 20–40, each further level half the scale
/// of the one before (10–20, 5–10, 2.5–5, below).
const LEVEL0_FROM: f32 = 20.0;
/// Error allowed (device px, at the largest scale a level is used at) on the normal levels.
const MAX_ERROR_PX: f32 = 0.4;
/// From this level on (below 5 px/mm on the tablet: zoomed out, strokes thinner than a pixel) the
/// levels can be made coarser ([`MeshPages::set_coarse_overview`], a developer setting): up to
/// [`OVERVIEW_ERROR_PX`] and no round joins, about half the vertices there. Off by default: the
/// slowness zoomed out was draw calls (fixed by merging chunks), and the coarse shapes (small loops
/// as polygons) cost quality.
pub const OVERVIEW_FROM: usize = 3;
const OVERVIEW_ERROR_PX: f32 = 1.0;

/// Largest device px per mm a level is used at (level 0: the maximum zoom).
fn upper_scale(level: usize) -> f32 {
    2.0 * LEVEL0_FROM / (1u32 << level.min(LEVELS - 1)) as f32
}

/// Whether `level` is built coarser (overview level with the coarse setting on).
fn is_coarse(level: usize, coarse_overview: bool) -> bool {
    coarse_overview && level >= OVERVIEW_FROM
}

/// Tolerance (mm) of a detail level.
pub fn tolerance(level: usize, coarse_overview: bool) -> f32 {
    let error_px = if is_coarse(level, coarse_overview) { OVERVIEW_ERROR_PX } else { MAX_ERROR_PX };
    error_px / upper_scale(level)
}

/// Mesh parameters of a detail level.
pub fn params(level: usize, coarse_overview: bool) -> MeshParams {
    let p = MeshParams::for_tolerance(tolerance(level, coarse_overview));
    if is_coarse(level, coarse_overview) { MeshParams { join_angle: NO_ROUND_JOINS, ..p } } else { p }
}

/// How far (fraction of the boundary scale) the zoom may go past a level's range before switching
/// away from it, so zooming around a boundary doesn't switch back and forth (each switch re-sends
/// the loaded pages). Within the margin a level is used up to 10 % beyond its scale (0.44 px error
/// instead of 0.4 px; overview levels 1.1 px).
const HYSTERESIS: f32 = 0.1;

/// Detail level for `px_per_mm` when `current` is shown: `current` stays while the scale is within
/// [`HYSTERESIS`] of its range, otherwise [`level_for`].
pub fn level_for_current(px_per_mm: f32, current: usize) -> usize {
    let wanted = level_for(px_per_mm);
    if current >= LEVELS || wanted == current {
        return wanted;
    }
    let lower = if current == LEVELS - 1 { 0.0 } else { LEVEL0_FROM / (1u32 << current) as f32 };
    let upper = if current == 0 { f32::INFINITY } else { upper_scale(current) };
    if px_per_mm >= lower * (1.0 - HYSTERESIS) && px_per_mm < upper * (1.0 + HYSTERESIS) {
        current
    } else {
        wanted
    }
}

/// Detail level for a view with `px_per_mm` device pixels per mm (zoom × device pixel ratio).
pub fn level_for(px_per_mm: f32) -> usize {
    let mut level = 0;
    let mut from = LEVEL0_FROM;
    while level < LEVELS - 1 && !(px_per_mm >= from) {
        level += 1;
        from /= 2.0;
    }
    level
}

/// A stroke as sent by Dart.
#[derive(Clone, Debug)]
pub struct StrokeInput {
    pub id: i64,
    /// 0xAARRGGBB
    pub color: u32,
    /// Freehand (smoothed) or shape (straight segments), Dart `Stroke.kind`.
    pub smooth: bool,
    /// Marker (ET-02): drawn see-through under the ink, merged with the page's other markers of
    /// its colour.
    pub marker: bool,
    /// Dash pattern (ET-03), None for solid strokes.
    pub dash: Option<Dash>,
    /// Pencil (ET-04): see-through with grain; its mesh is made overlap-free (a stroke never gets
    /// darker where it overlaps itself), and its chunks are kept apart from pen chunks.
    pub pencil: bool,
    pub points: Vec<Point>,
}

impl StrokeInput {
    /// The stroke's mesh with the given parameters (dashed if it has a pattern, merged if pencil).
    pub fn mesh(&self, params: &MeshParams) -> StrokeMesh {
        if !self.pencil {
            return stroke_mesh_dashed(&self.points, self.smooth, self.dash.as_ref(), params);
        }
        let mesh = stroke_mesh_rough(&self.points, self.smooth, params);
        let mut merged = marker::merge(&[&mesh]);
        merged.outline = mesh.outline;
        merged
    }

    fn key(&self) -> PaintKey {
        paint_key(self.color, self.pencil)
    }
}

/// Triangles of one colour, ready for `Vertices.raw`.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct ColorChunk {
    pub color: u32,
    /// Pencil strokes (ET-04): drawn with the grain texture, never packed with pen strokes.
    pub pencil: bool,
    pub positions: Vec<f32>,
    pub indices: Vec<u16>,
}

/// What chunks are grouped by: the colour, and bit 32 for pencil strokes.
type PaintKey = u64;

fn paint_key(color: u32, pencil: bool) -> PaintKey {
    color as u64 | (pencil as u64) << 32
}

impl ColorChunk {
    fn new(key: PaintKey) -> Self {
        Self { color: key as u32, pencil: key >> 32 != 0, ..Default::default() }
    }

    fn key(&self) -> PaintKey {
        paint_key(self.color, self.pencil)
    }
}

#[derive(Clone, Debug, Default)]
pub struct PageMeshes {
    /// Version of the page these meshes show (Dart drops results older than what it has).
    pub version: u64,
    /// Detail level of these meshes.
    pub level: usize,
    /// Measurement (R8-03 switch stutter): time spent building missing stroke meshes and packing
    /// chunks, in microseconds, and how many stroke meshes were built.
    pub build_us: u64,
    pub pack_us: u64,
    pub built: usize,
    pub background: Vec<ColorChunk>,
    pub ink: Vec<ColorChunk>,
    /// Markers, merged per colour (no overlaps inside a colour); drawn under the ink.
    pub markers: Vec<ColorChunk>,
}

struct StrokeEntry {
    input: StrokeInput,
    /// Mesh per detail level, built when first needed.
    meshes: [Option<Arc<StrokeMesh>>; LEVELS],
}

impl StrokeEntry {
    fn new(input: StrokeInput) -> Self {
        Self { input, meshes: Default::default() }
    }
}

/// Merged markers of one colour at one level, with the IDs of the markers they contain.
struct MarkerCache {
    ids: Vec<i64>,
    chunks: Vec<ColorChunk>,
}

#[derive(Default)]
struct Page {
    version: u64,
    background: Vec<StrokeEntry>,
    ink: Vec<StrokeEntry>,
    hidden: HashSet<i64>,
    /// Merged markers per (level, colour).
    markers: HashMap<(usize, u32), MarkerCache>,
    /// Bumped whenever cached markers are dropped, so a merge that ran meanwhile (outside the
    /// lock) doesn't store a result built from old strokes.
    marker_epoch: u64,
}

impl Page {
    fn bump(&mut self) {
        self.version += 1;
    }

    /// Drops the merged markers of `colors` (all levels).
    fn drop_markers(&mut self, colors: &HashSet<u32>) {
        if colors.is_empty() {
            return;
        }
        self.markers.retain(|(_, c), _| !colors.contains(c));
        self.marker_epoch += 1;
    }
}

pub type PageKey = (i64, i64);

/// All open pages. Every method locks only briefly; mesh building happens outside the lock.
#[derive(Default)]
pub struct MeshPages {
    pages: Mutex<HashMap<PageKey, Arc<Mutex<Page>>>>,
    /// Coarser overview levels (developer setting), see [`OVERVIEW_FROM`].
    coarse_overview: std::sync::atomic::AtomicBool,
}

/// Frees `value` on a background thread. A page with built meshes holds thousands of allocations;
/// freeing them took 11–21 ms on the UI thread of the tablet at every page change (R9-07).
fn free_later<T: Send + 'static>(value: T) {
    let spawned = std::thread::Builder::new().name("bn-free".into()).spawn(move || drop(value));
    // If no thread can be started, the value comes back in the error and is freed right here.
    drop(spawned);
}

fn entries(strokes: Vec<StrokeInput>) -> Vec<StrokeEntry> {
    strokes.into_iter().map(StrokeEntry::new).collect()
}

impl MeshPages {
    fn page(&self, key: PageKey) -> Option<Arc<Mutex<Page>>> {
        self.pages.lock().unwrap().get(&key).cloned()
    }

    /// Mesh parameters of `level` with the current settings (pages and single strokes alike).
    pub fn params(&self, level: usize) -> MeshParams {
        params(level, self.coarse_overview.load(std::sync::atomic::Ordering::Relaxed))
    }

    /// Turns the coarser overview levels on or off. Their built meshes are dropped and every page's
    /// version bumped, so the next fetch of an overview level rebuilds them.
    pub fn set_coarse_overview(&self, on: bool) {
        if self.coarse_overview.swap(on, std::sync::atomic::Ordering::Relaxed) == on {
            return;
        }
        let pages: Vec<_> = self.pages.lock().unwrap().values().cloned().collect();
        for page in pages {
            let mut p = page.lock().unwrap();
            let p_ref = &mut *p;
            for e in p_ref.background.iter_mut().chain(p_ref.ink.iter_mut()) {
                for m in &mut e.meshes[OVERVIEW_FROM..] {
                    *m = None;
                }
            }
            p.markers.clear();
            p.marker_epoch += 1;
            p.bump();
        }
    }

    pub fn reset(&self) {
        let pages = std::mem::take(&mut *self.pages.lock().unwrap());
        free_later(pages);
    }

    pub fn open_page(&self, key: PageKey, background: Vec<StrokeInput>, strokes: Vec<StrokeInput>) {
        let page = Page { version: 1, background: entries(background), ink: entries(strokes), ..Default::default() };
        self.pages.lock().unwrap().insert(key, Arc::new(Mutex::new(page)));
    }

    /// The page is freed on a background thread, outside the lock (see [`free_later`]).
    pub fn close_page(&self, key: PageKey) {
        let removed = self.pages.lock().unwrap().remove(&key);
        if let Some(page) = removed {
            free_later(page);
        }
    }

    pub fn close_document(&self, doc: i64) {
        let removed: Vec<_> = {
            let mut pages = self.pages.lock().unwrap();
            let keys: Vec<_> = pages.keys().filter(|(d, _)| *d == doc).copied().collect();
            keys.into_iter().filter_map(|k| pages.remove(&k)).collect()
        };
        if !removed.is_empty() {
            free_later(removed);
        }
    }

    /// Adds strokes and returns the new version.
    ///
    /// Without `positions`, a stroke with an existing ID replaces it in place and new strokes go to
    /// the end (drawn on top). With `positions` (one per stroke: its index in the page's stroke
    /// list after the change, strokes sorted by it), each stroke is inserted there (an existing
    /// stroke with the same ID is removed first). Undo uses this to put strokes back where they were.
    pub fn add_strokes(&self, key: PageKey, strokes: Vec<StrokeInput>, positions: &[u32]) -> u64 {
        let Some(page) = self.page(key) else { return 0 };
        let mut page = page.lock().unwrap();
        let positioned = positions.len() == strokes.len();
        let mut marker_colors = HashSet::new();
        for (i, input) in strokes.into_iter().enumerate() {
            let existing = page.ink.iter().position(|e| e.input.id == input.id);
            if input.marker {
                marker_colors.insert(input.color);
            }
            if let Some(old) = existing.map(|at| &page.ink[at].input).filter(|old| old.marker) {
                marker_colors.insert(old.color);
            }
            if positioned {
                if let Some(at) = existing {
                    page.ink.remove(at);
                }
                let at = (positions[i] as usize).min(page.ink.len());
                page.ink.insert(at, StrokeEntry::new(input));
            } else if let Some(at) = existing {
                page.ink[at] = StrokeEntry::new(input);
            } else {
                page.ink.push(StrokeEntry::new(input));
            }
        }
        page.drop_markers(&marker_colors);
        page.bump();
        page.version
    }

    pub fn remove_strokes(&self, key: PageKey, ids: &[i64]) -> u64 {
        let Some(page) = self.page(key) else { return 0 };
        let mut page = page.lock().unwrap();
        let ids: HashSet<i64> = ids.iter().copied().collect();
        let marker_colors: HashSet<u32> =
            page.ink.iter().filter(|e| e.input.marker && ids.contains(&e.input.id)).map(|e| e.input.color).collect();
        page.drop_markers(&marker_colors);
        page.ink.retain(|e| !ids.contains(&e.input.id));
        page.bump();
        page.version
    }

    /// Strokes not drawn (being erased, or moved by a selection). Replaces the previous set.
    pub fn set_hidden(&self, key: PageKey, ids: &[i64]) -> u64 {
        let Some(page) = self.page(key) else { return 0 };
        let mut page = page.lock().unwrap();
        page.hidden = ids.iter().copied().collect();
        page.bump();
        page.version
    }

    pub fn set_background(&self, key: PageKey, strokes: Vec<StrokeInput>) -> u64 {
        let Some(page) = self.page(key) else { return 0 };
        let mut page = page.lock().unwrap();
        page.background = entries(strokes);
        page.bump();
        page.version
    }

    /// Builds the missing stroke meshes of `level` (outside the lock) and packs the visible strokes
    /// into chunks. None if the page isn't open.
    pub fn fetch(&self, key: PageKey, level: usize) -> Option<PageMeshes> {
        let level = level.min(LEVELS - 1);
        let page = self.page(key)?;
        let t0 = std::time::Instant::now();
        let (p, built) = self.build(&page, level);
        let build_us = t0.elapsed().as_micros() as u64;
        let t1 = std::time::Instant::now();
        let mesh = |e: &'_ StrokeEntry| e.meshes[level].clone().unwrap();
        let background: Vec<_> = p.background.iter().map(|e| (e.input.key(), mesh(e))).collect();
        let pens: Vec<&StrokeEntry> = p.ink.iter().filter(|e| !e.input.marker).collect();
        let ink: Vec<_> = pens.iter().map(|e| (e.input.key(), mesh(e))).collect();
        let ids: Vec<i64> = pens.iter().map(|e| e.input.id).collect();
        let background = pack(background.iter().map(|(c, m)| (*c, m.as_ref())), &HashSet::new(), &[]);
        let ink = pack(ink.iter().map(|(c, m)| (*c, m.as_ref())), &p.hidden, &ids);

        // Markers: the visible ones per colour (in order of first appearance); merged ones come
        // from the cache, the others are merged below without holding the lock.
        let mut groups: Vec<(u32, Vec<i64>, Vec<Arc<StrokeMesh>>)> = Vec::new();
        for e in p.ink.iter().filter(|e| e.input.marker && !p.hidden.contains(&e.input.id)) {
            let at = match groups.iter().position(|g| g.0 == e.input.color) {
                Some(at) => at,
                None => {
                    groups.push((e.input.color, Vec::new(), Vec::new()));
                    groups.len() - 1
                }
            };
            groups[at].1.push(e.input.id);
            groups[at].2.push(mesh(e));
        }
        let mut merged: Vec<Option<Vec<ColorChunk>>> = groups
            .iter()
            .map(|(color, ids, _)| p.markers.get(&(level, *color)).filter(|c| &c.ids == ids).map(|c| c.chunks.clone()))
            .collect();
        let version = p.version;
        let epoch = p.marker_epoch;
        drop(p);

        let mut fresh = Vec::new();
        for (i, (color, ids, meshes)) in groups.into_iter().enumerate() {
            if merged[i].is_some() {
                continue;
            }
            let refs: Vec<&StrokeMesh> = meshes.iter().map(|m| m.as_ref()).collect();
            let mesh = marker::merge(&refs);
            let mut chunks = Vec::new();
            if !mesh.indices.is_empty() {
                append(&mut chunks, color, &mesh);
            }
            fresh.push((color, ids, chunks.clone()));
            merged[i] = Some(chunks);
        }
        if !fresh.is_empty() {
            let mut p = page.lock().unwrap();
            if p.marker_epoch == epoch {
                for (color, ids, chunks) in fresh {
                    p.markers.insert((level, color), MarkerCache { ids, chunks });
                }
            }
        }
        let markers = merged.into_iter().flatten().flatten().collect();
        Some(PageMeshes { version, level, build_us, pack_us: t1.elapsed().as_micros() as u64, built, background, ink, markers })
    }

    /// Builds the missing stroke meshes of `level` without packing them, so a later [`Self::fetch`]
    /// of that level is quick (the next finer level is prepared ahead for zooming in).
    pub fn prepare(&self, key: PageKey, level: usize) {
        if let Some(page) = self.page(key) {
            drop(self.build(&page, level.min(LEVELS - 1)).0);
        }
    }

    /// Builds the missing meshes of `level` and returns the locked page with all of them present,
    /// and how many were built.
    fn build<'p>(&self, page: &'p Mutex<Page>, level: usize) -> (std::sync::MutexGuard<'p, Page>, usize) {
        // 1) Collect strokes without a mesh.
        let todo: Vec<StrokeInput> = {
            let p = page.lock().unwrap();
            p.background.iter().chain(&p.ink).filter(|e| e.meshes[level].is_none()).map(|e| e.input.clone()).collect()
        };
        // 2) Build them without holding the lock (Dart's change calls stay fast).
        let params = self.params(level);
        let built: HashMap<i64, (StrokeInput, Arc<StrokeMesh>)> = todo
            .into_iter()
            .map(|s| {
                let mesh = Arc::new(s.mesh(&params));
                (s.id, (s, mesh))
            })
            .collect();
        // 3) Store them. Entries added meanwhile, or replaced under the same ID with other points
        //    (a moved selection), are built here.
        let count = built.len();
        let mut p = page.lock().unwrap();
        // The coarse setting changed meanwhile: the meshes built above are for the old one.
        let current = self.params(level);
        let built = if current == params { built } else { HashMap::new() };
        let params = current;
        let p_ref = &mut *p;
        for e in p_ref.background.iter_mut().chain(p_ref.ink.iter_mut()) {
            if e.meshes[level].is_none() {
                e.meshes[level] = Some(match built.get(&e.input.id) {
                    Some((input, mesh))
                        if input.smooth == e.input.smooth && input.dash == e.input.dash && input.points == e.input.points =>
                    {
                        mesh.clone()
                    }
                    _ => Arc::new(e.input.mesh(&params)),
                });
            }
        }
        (p, count)
    }
}

/// How many chunks [`pack`] looks back for an earlier chunk of a stroke's colour.
const MERGE_LOOKBACK: usize = 64;

/// Packs stroke meshes into chunks of one colour (one draw call each), so that the picture is the
/// same as drawing every stroke in order. `ids` (same order) are checked against `hidden`; an
/// empty `ids` means nothing is hidden.
///
/// Order only matters where strokes overlap: a stroke joins an earlier chunk of its colour if no
/// stroke in the chunks after that one overlaps it (bounding boxes). Otherwise a colour change
/// would start a new chunk, and pages with mixed colours had ~800 draw calls (measured on the
/// tablet 2026-11-28: raster 12 ms per frame with 3 pages visible).
fn pack<'a>(meshes: impl Iterator<Item = (PaintKey, &'a StrokeMesh)>, hidden: &HashSet<i64>, ids: &[i64]) -> Vec<ColorChunk> {
    let mut chunks: Vec<ColorChunk> = Vec::new();
    // Per chunk: the bounding boxes of its strokes and their union.
    let mut boxes: Vec<(Vec<[f32; 4]>, [f32; 4])> = Vec::new();
    for (i, (key, mesh)) in meshes.enumerate() {
        if ids.get(i).is_some_and(|id| hidden.contains(id)) || mesh.indices.is_empty() {
            continue;
        }
        let b = mesh.bounds();
        let n = mesh.vertex_count();
        let mut target = None;
        if n <= MAX_VERTICES {
            for k in (0..chunks.len()).rev().take(MERGE_LOOKBACK) {
                let c = &chunks[k];
                if c.key() == key && c.positions.len() / 2 + n <= CHUNK_VERTICES {
                    target = Some(k);
                    break;
                }
                let (list, union) = &boxes[k];
                if overlaps(union, &b) && list.iter().any(|x| overlaps(x, &b)) {
                    break; // drawn after the stroke's earlier chunks and overlapping it
                }
            }
        }
        match target {
            Some(k) => {
                append_to(&mut chunks[k], mesh);
                let (list, union) = &mut boxes[k];
                list.push(b);
                *union = join(union, &b);
            }
            None => {
                let before = chunks.len();
                append_new(&mut chunks, key, mesh);
                for _ in before..chunks.len() {
                    boxes.push((vec![b], b));
                }
            }
        }
    }
    chunks
}

fn overlaps(a: &[f32; 4], b: &[f32; 4]) -> bool {
    a[0] <= b[2] && b[0] <= a[2] && a[1] <= b[3] && b[1] <= a[3]
}

fn join(a: &[f32; 4], b: &[f32; 4]) -> [f32; 4] {
    [a[0].min(b[0]), a[1].min(b[1]), a[2].max(b[2]), a[3].max(b[3])]
}

/// Appends a mesh that fits into `c` (checked by the caller).
fn append_to(c: &mut ColorChunk, mesh: &StrokeMesh) {
    let base = (c.positions.len() / 2) as u32;
    c.positions.extend_from_slice(&mesh.positions);
    c.indices.extend(mesh.indices.iter().map(|&i| (i + base) as u16));
}

/// Appends a mesh as new chunk(s) at the end (split if it is too big for one `Vertices`).
fn append_new(chunks: &mut Vec<ColorChunk>, key: PaintKey, mesh: &StrokeMesh) {
    if mesh.vertex_count() > MAX_VERTICES {
        append_split(chunks, key, mesh);
    } else {
        let mut c = ColorChunk::new(key);
        append_to(&mut c, mesh);
        chunks.push(c);
    }
}

/// Appends one pen stroke mesh, starting a new chunk on a colour change or when the chunk is full.
pub fn append(chunks: &mut Vec<ColorChunk>, color: u32, mesh: &StrokeMesh) {
    append_key(chunks, paint_key(color, false), mesh);
}

/// [`append`] for a pen or pencil stroke.
pub fn append_stroke(chunks: &mut Vec<ColorChunk>, color: u32, pencil: bool, mesh: &StrokeMesh) {
    append_key(chunks, paint_key(color, pencil), mesh);
}

fn append_key(chunks: &mut Vec<ColorChunk>, key: PaintKey, mesh: &StrokeMesh) {
    let n = mesh.vertex_count();
    let fits = |c: &ColorChunk| c.key() == key && (c.positions.len() / 2 == 0 || c.positions.len() / 2 + n <= CHUNK_VERTICES);
    if n > MAX_VERTICES {
        append_split(chunks, key, mesh);
        return;
    }
    if !chunks.last().is_some_and(fits) {
        chunks.push(ColorChunk::new(key));
    }
    let c = chunks.last_mut().unwrap();
    let base = (c.positions.len() / 2) as u32;
    if base as usize + n > MAX_VERTICES {
        chunks.push(ColorChunk::new(key));
        return append_key(chunks, key, mesh);
    }
    c.positions.extend_from_slice(&mesh.positions);
    c.indices.extend(mesh.indices.iter().map(|&i| (i + base) as u16));
}

/// A stroke too big for one `Vertices` object: split by triangles (very long strokes only).
fn append_split(chunks: &mut Vec<ColorChunk>, key: PaintKey, mesh: &StrokeMesh) {
    let mut remap: HashMap<u32, u16> = HashMap::new();
    let mut current = ColorChunk::new(key);
    for t in mesh.indices.chunks(3) {
        if current.positions.len() / 2 + 3 > MAX_VERTICES {
            chunks.push(std::mem::replace(&mut current, ColorChunk::new(key)));
            remap.clear();
        }
        for &i in t {
            let local = *remap.entry(i).or_insert_with(|| {
                current.positions.push(mesh.positions[2 * i as usize]);
                current.positions.push(mesh.positions[2 * i as usize + 1]);
                (current.positions.len() / 2 - 1) as u16
            });
            current.indices.push(local);
        }
    }
    if !current.indices.is_empty() {
        chunks.push(current);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::mesh::stroke_mesh;

    fn line(id: i64, color: u32, y: f32) -> StrokeInput {
        StrokeInput { id, color, smooth: true, marker: false, dash: None, pencil: false, points: vec![Point::new(0.0, y, 0.5), Point::new(10.0, y, 0.5)] }
    }

    fn vertices(chunks: &[ColorChunk]) -> usize {
        chunks.iter().map(|c| c.positions.len() / 2).sum()
    }

    // Closed pages are freed on a background thread (R9-07); closing must still remove exactly
    // the closed pages right away, and a reopened page starts from its new content.
    #[test]
    fn closing_removes_only_the_closed_pages() {
        let pages = MeshPages::default();
        for key in [(1, 1), (1, 2), (2, 1)] {
            pages.open_page(key, vec![], vec![line(1, 0xff000000, 0.0)]);
            pages.fetch(key, 0).unwrap();
        }
        pages.close_page((1, 1));
        assert!(pages.fetch((1, 1), 0).is_none());
        assert!(pages.fetch((1, 2), 0).is_some());
        pages.close_document(1);
        assert!(pages.fetch((1, 2), 0).is_none());
        assert!(pages.fetch((2, 1), 0).is_some());

        pages.open_page((1, 1), vec![], vec![line(1, 0xff000000, 0.0), line(2, 0xff000000, 2.0)]);
        let reopened = pages.fetch((1, 1), 0).unwrap();
        assert_eq!(vertices(&reopened.ink), 2 * vertices(&pages.fetch((2, 1), 0).unwrap().ink));
        pages.reset();
        assert!(pages.fetch((2, 1), 0).is_none());
    }

    #[test]
    fn fetch_builds_and_hides() {
        let pages = MeshPages::default();
        let key = (1, 1);
        pages.open_page(key, vec![], vec![line(1, 0xff000000, 0.0), line(2, 0xff000000, 2.0)]);
        let all = pages.fetch(key, 0).unwrap();
        assert_eq!(all.ink.len(), 1, "same colour, one chunk");
        let v = pages.set_hidden(key, &[2]);
        let hidden = pages.fetch(key, 0).unwrap();
        assert_eq!(hidden.version, v);
        assert_eq!(vertices(&hidden.ink) * 2, vertices(&all.ink));
    }

    #[test]
    fn colours_split_chunks_and_keep_order() {
        let pages = MeshPages::default();
        let key = (1, 2);
        // Overlapping strokes (width 0.5, 0.2 apart): the red one must stay between the black ones.
        pages.open_page(key, vec![], vec![line(1, 0xff000000, 0.0), line(2, 0xffff0000, 0.2), line(3, 0xff000000, 0.4)]);
        let m = pages.fetch(key, 0).unwrap();
        assert_eq!(m.ink.iter().map(|c| c.color).collect::<Vec<_>>(), vec![0xff000000, 0xffff0000, 0xff000000]);
    }

    #[test]
    fn strokes_that_do_not_overlap_share_a_chunk_across_colours() {
        let pages = MeshPages::default();
        let key = (1, 6);
        pages.open_page(key, vec![], vec![line(1, 0xff000000, 0.0), line(2, 0xffff0000, 5.0), line(3, 0xff000000, 10.0)]);
        let m = pages.fetch(key, 0).unwrap();
        assert_eq!(m.ink.iter().map(|c| c.color).collect::<Vec<_>>(), vec![0xff000000, 0xffff0000]);
        let one = vertices(&pages.fetch(key, 0).unwrap().ink[1..]);
        assert_eq!(vertices(&m.ink[..1]), 2 * one);
        // A stroke crossing both goes on top of everything again.
        let cross = StrokeInput { points: vec![Point::new(5.0, -1.0, 0.5), Point::new(5.0, 11.0, 0.5)], ..line(4, 0xff000000, 0.0) };
        pages.add_strokes(key, vec![cross], &[]);
        let m = pages.fetch(key, 0).unwrap();
        assert_eq!(m.ink.iter().map(|c| c.color).collect::<Vec<_>>(), vec![0xff000000, 0xffff0000, 0xff000000]);
    }

    /// Fills triangles (no anti-aliasing) into a pixmap: positions in mm, 4 px per mm.
    fn draw(pixmap: &mut tiny_skia::Pixmap, color: u32, positions: &[f32], indices: impl Iterator<Item = usize>) {
        let mut paint = tiny_skia::Paint::default();
        paint.set_color_rgba8((color >> 16) as u8, (color >> 8) as u8, color as u8, 255);
        paint.anti_alias = false;
        let mut pb = tiny_skia::PathBuilder::new();
        let idx: Vec<usize> = indices.collect();
        for t in idx.chunks(3) {
            let v = |i: usize| (positions[2 * i] * 4.0, positions[2 * i + 1] * 4.0);
            let (a, b, c) = (v(t[0]), v(t[1]), v(t[2]));
            pb.move_to(a.0, a.1);
            pb.line_to(b.0, b.1);
            pb.line_to(c.0, c.1);
            pb.close();
        }
        if let Some(path) = pb.finish() {
            pixmap.fill_path(&path, &paint, tiny_skia::FillRule::Winding, tiny_skia::Transform::identity(), None);
        }
    }

    #[test]
    fn merged_chunks_draw_the_same_picture_as_strokes_in_order() {
        // Random strokes in three colours, many overlapping: drawing the merged chunks must give
        // exactly the pixels of drawing every stroke in its order.
        let mut seed = 0x2545f4914f6cdd1du64;
        let mut rnd = || {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            (seed >> 40) as f32 / (1u64 << 24) as f32
        };
        let colors = [0xff000000u32, 0xff1565c0, 0xffc62828];
        let strokes: Vec<StrokeInput> = (0..600)
            .map(|i| {
                let (x, y) = (rnd() * 90.0, rnd() * 60.0);
                let (dx, dy) = (rnd() * 8.0 - 4.0, rnd() * 8.0 - 4.0);
                StrokeInput {
                    id: i,
                    color: colors[(rnd() * 3.0) as usize % 3],
                    smooth: true,
                    marker: false, dash: None, pencil: false,
                    points: (0..8).map(|k| Point::new(x + dx * k as f32 / 7.0, y + dy * (k as f32 / 7.0).powi(2), 0.3 + rnd() * 0.6)).collect(),
                }
            })
            .collect();
        let params = params(1, false);
        let mut expected = tiny_skia::Pixmap::new(400, 280).unwrap();
        for s in &strokes {
            let m = stroke_mesh(&s.points, s.smooth, &params);
            draw(&mut expected, s.color, &m.positions, m.indices.iter().map(|&i| i as usize));
        }
        let pages = MeshPages::default();
        pages.open_page((9, 1), vec![], strokes);
        let page = pages.fetch((9, 1), 1).unwrap();
        assert!(page.ink.len() < 300, "{} chunks for 600 strokes", page.ink.len());
        let mut actual = tiny_skia::Pixmap::new(400, 280).unwrap();
        for c in &page.ink {
            draw(&mut actual, c.color, &c.positions, c.indices.iter().map(|&i| i as usize));
        }
        let differing = expected.data().chunks(4).zip(actual.data().chunks(4)).filter(|(a, b)| a != b).count();
        assert_eq!(differing, 0, "{differing} pixels differ ({} chunks)", page.ink.len());
    }

    #[test]
    fn merged_chunks_respect_the_size_limit() {
        // Many separate strokes of alternating colours: merged, but never above the chunk limit.
        let pages = MeshPages::default();
        let strokes: Vec<StrokeInput> = (0..2000)
            .map(|i| StrokeInput {
                id: i,
                color: if i % 2 == 0 { 0xff000000 } else { 0xff0000ff },
                smooth: true,
                marker: false, dash: None, pencil: false,
                points: (0..20).map(|k| Point::new((i % 40) as f32 * 5.0 + k as f32 * 0.2, (i / 40) as f32 * 3.0, 0.4)).collect(),
            })
            .collect();
        pages.open_page((1, 7), vec![], strokes);
        let m = pages.fetch((1, 7), 0).unwrap();
        assert!(m.ink.len() < 2000 / 10, "{} chunks", m.ink.len());
        assert!(m.ink.iter().all(|c| c.positions.len() / 2 <= CHUNK_VERTICES));
        assert!(m.ink.iter().all(|c| c.indices.iter().all(|&i| (i as usize) < c.positions.len() / 2)));
    }

    #[test]
    fn strokes_added_at_positions_keep_the_page_order() {
        // Undo of an erase: strokes 2 and 4 come back between the others, not on top.
        let pages = MeshPages::default();
        let key = (1, 5);
        let colors = [0, 0xff000000, 0xffff0000, 0xff00ff00, 0xff0000ff, 0xffffff00];
        pages.open_page(key, vec![], vec![line(1, colors[1], 0.0), line(3, colors[3], 2.0), line(5, colors[5], 4.0)]);
        pages.add_strokes(key, vec![line(2, colors[2], 1.0), line(4, colors[4], 3.0)], &[1, 3]);
        let m = pages.fetch(key, 0).unwrap();
        assert_eq!(m.ink.iter().map(|c| c.color).collect::<Vec<_>>(), colors[1..].to_vec());

        // Without positions new strokes go on top (this one crosses all others).
        let cross = StrokeInput { points: vec![Point::new(5.0, -1.0, 0.5), Point::new(5.0, 6.0, 0.5)], ..line(6, colors[1], 0.0) };
        pages.add_strokes(key, vec![cross], &[]);
        assert_eq!(pages.fetch(key, 0).unwrap().ink.last().unwrap().color, colors[1]);
    }

    #[test]
    fn same_points_give_the_same_triangles_as_a_single_stroke_mesh() {
        // Pen-up: the page draws the committed stroke exactly like the active stroke before.
        let s = StrokeInput {
            id: 7,
            color: 0xff000000,
            smooth: true,
            marker: false, dash: None, pencil: false,
            points: (0..80).map(|i| Point::new(i as f32 * 0.1, (i as f32 * 0.2).sin(), 0.4)).collect(),
        };
        let mut single = Vec::new();
        append(&mut single, s.color, &stroke_mesh(&s.points, true, &params(0, false)));
        let pages = MeshPages::default();
        pages.open_page((1, 3), vec![], vec![s]);
        assert_eq!(pages.fetch((1, 3), 0).unwrap().ink, single);
    }

    #[test]
    fn levels_follow_the_scale() {
        // Tablet: max zoom 16 × 2.5 = 40 px/mm, fit width landscape ~13.6, portrait ~8.4, min 0.5.
        assert_eq!(level_for(40.0), 0);
        assert_eq!(level_for(20.0), 0);
        assert_eq!(level_for(19.9), 1);
        assert_eq!(level_for(13.6), 1);
        assert_eq!(level_for(8.4), 2);
        assert_eq!(level_for(4.0), 3);
        assert_eq!(level_for(0.5), LEVELS - 1);
        assert_eq!(level_for(0.0), LEVELS - 1);
        assert_eq!(level_for(f32::NAN), LEVELS - 1);
        assert_eq!(level_for(1000.0), 0);
        // Within 0.4 px (overview levels: 1 px) at the largest scale each level is used at.
        let mut upper = 40.0;
        for level in 0..LEVELS {
            assert!((tolerance(level, false) * upper - 0.4).abs() < 1e-5, "level {level}");
            let coarse = if level >= OVERVIEW_FROM { 1.0 } else { 0.4 };
            assert!((tolerance(level, true) * upper - coarse).abs() < 1e-5, "level {level} coarse");
            upper /= 2.0;
        }
        assert!((tolerance(0, false) - 0.01).abs() < 1e-7);
        assert!(params(OVERVIEW_FROM, false).join_angle < NO_ROUND_JOINS);
        assert!(params(OVERVIEW_FROM - 1, true).join_angle < NO_ROUND_JOINS);
        assert_eq!(params(OVERVIEW_FROM, true).join_angle, NO_ROUND_JOINS);
    }

    #[test]
    fn coarse_overview_setting_rebuilds_only_overview_levels() {
        let s = StrokeInput {
            id: 1,
            color: 0xff000000,
            smooth: true,
            marker: false, dash: None, pencil: false,
            points: (0..200).map(|i| Point::new(i as f32 * 0.05, (i as f32 * 0.1).sin() * 3.0, 0.4)).collect(),
        };
        let pages = MeshPages::default();
        let key = (4, 1);
        pages.open_page(key, vec![], vec![s.clone()]);
        let fine = [pages.fetch(key, 2).unwrap(), pages.fetch(key, OVERVIEW_FROM).unwrap()];
        let v = fine[1].version;
        pages.set_coarse_overview(true);
        let coarse = pages.fetch(key, OVERVIEW_FROM).unwrap();
        assert!(coarse.version > v, "the page version changes so Dart takes the new meshes");
        assert!(vertices(&coarse.ink) < vertices(&fine[1].ink));
        assert_eq!(coarse.built, 1, "overview level rebuilt");
        let mut single = Vec::new();
        append(&mut single, s.color, &stroke_mesh(&s.points, true, &pages.params(OVERVIEW_FROM)));
        assert_eq!(coarse.ink, single, "single strokes (live, pending) use the same setting");
        let level2 = pages.fetch(key, 2).unwrap();
        assert_eq!((level2.built, &level2.ink), (0, &fine[0].ink), "finer levels kept");
        pages.set_coarse_overview(false);
        assert_eq!(pages.fetch(key, OVERVIEW_FROM).unwrap().ink, fine[1].ink);
    }

    #[test]
    fn levels_switch_only_past_a_margin() {
        // L1 covers 10–20 px/mm: it stays from 9 to 22, then the neighbour takes over.
        assert_eq!(level_for_current(19.0, 1), 1);
        assert_eq!(level_for_current(21.0, 1), 1);
        assert_eq!(level_for_current(22.5, 1), 0);
        assert_eq!(level_for_current(9.1, 1), 1);
        assert_eq!(level_for_current(8.9, 1), 2);
        // Coming from L0, the switch to L1 also waits until 18 px/mm.
        assert_eq!(level_for_current(19.0, 0), 0);
        assert_eq!(level_for_current(17.9, 0), 1);
        // Big jumps go straight to the right level; ends of the range and unknown levels work.
        assert_eq!(level_for_current(1.0, 0), LEVELS - 1);
        assert_eq!(level_for_current(1000.0, LEVELS - 1), 0);
        assert_eq!(level_for_current(0.1, LEVELS - 1), LEVELS - 1);
        assert_eq!(level_for_current(13.6, 99), 1);
        assert_eq!(level_for_current(f32::NAN, 1), level_for(f32::NAN));
    }

    #[test]
    fn each_level_matches_the_single_stroke_mesh_and_coarser_levels_are_smaller() {
        // Pen-up at any zoom: the live stroke is built with the same level as the page.
        let s = StrokeInput {
            id: 8,
            color: 0xff000000,
            smooth: true,
            marker: false, dash: None, pencil: false,
            points: (0..200).map(|i| Point::new(i as f32 * 0.05, (i as f32 * 0.1).sin() * 3.0, 0.4)).collect(),
        };
        let pages = MeshPages::default();
        pages.open_page((3, 1), vec![], vec![s.clone()]);
        let mut last = usize::MAX;
        for level in 0..LEVELS {
            let mut single = Vec::new();
            append(&mut single, s.color, &stroke_mesh(&s.points, true, &params(level, false)));
            let m = pages.fetch((3, 1), level).unwrap();
            assert_eq!(m.level, level);
            assert_eq!(m.ink, single, "level {level}");
            let n = vertices(&m.ink);
            assert!(n < last, "level {level}: {n} vertices, finer level had {last}");
            last = n;
        }
    }

    #[test]
    fn prepared_level_is_kept_and_changes_reset_all_levels() {
        let pages = MeshPages::default();
        let key = (3, 2);
        pages.open_page(key, vec![], vec![line(1, 0xff000000, 0.0)]);
        pages.prepare(key, 2);
        let a = pages.fetch(key, 2).unwrap();
        // Replacing the stroke (same ID, other points) must not reuse any level's old mesh.
        pages.add_strokes(key, vec![StrokeInput { points: vec![Point::new(0.0, 5.0, 2.0), Point::new(30.0, 5.0, 2.0)], ..line(1, 0xff000000, 0.0) }], &[]);
        for level in [0, 2] {
            assert!(vertices(&pages.fetch(key, level).unwrap().ink) > 0);
        }
        assert_ne!(pages.fetch(key, 2).unwrap().ink, a.ink);
        assert_eq!(pages.fetch(key, 99).unwrap().level, LEVELS - 1);
    }

    #[test]
    fn chunks_respect_the_size_limit() {
        let pages = MeshPages::default();
        let strokes: Vec<StrokeInput> = (0..300)
            .map(|i| StrokeInput {
                id: i,
                color: 0xff000000,
                smooth: true,
                marker: false, dash: None, pencil: false,
                points: (0..40).map(|k| Point::new(k as f32 * 0.2, (k as f32 * 0.7 + i as f32).sin(), 0.4)).collect(),
            })
            .collect();
        pages.open_page((1, 4), vec![], strokes);
        let m = pages.fetch((1, 4), 0).unwrap();
        assert!(m.ink.len() > 1);
        assert!(m.ink.iter().all(|c| c.positions.len() / 2 <= CHUNK_VERTICES));
        assert!(m.ink.iter().all(|c| c.indices.iter().all(|&i| (i as usize) < c.positions.len() / 2)));
    }

    #[test]
    fn huge_strokes_are_split() {
        let mesh = stroke_mesh(
            &(0..40000).map(|k| Point::new(k as f32 * 0.05, (k as f32 * 0.3).sin(), 0.4)).collect::<Vec<_>>(),
            true,
            &params(0, false),
        );
        assert!(mesh.vertex_count() > MAX_VERTICES);
        let mut chunks = Vec::new();
        append(&mut chunks, 0xff000000, &mesh);
        assert!(chunks.len() > 1);
        assert_eq!(chunks.iter().map(|c| c.indices.len()).sum::<usize>(), mesh.indices.len());
        assert!(chunks.iter().all(|c| c.indices.iter().all(|&i| (i as usize) < c.positions.len() / 2)));
    }

    #[test]
    fn changes_bump_the_version_and_replace_by_id() {
        let pages = MeshPages::default();
        let key = (2, 1);
        pages.open_page(key, vec![], vec![line(1, 0xff000000, 0.0)]);
        let v1 = pages.add_strokes(key, vec![line(1, 0xff0000ff, 0.0)], &[]);
        let m = pages.fetch(key, 0).unwrap();
        assert_eq!(m.version, v1);
        assert_eq!(m.ink.len(), 1);
        assert_eq!(m.ink[0].color, 0xff0000ff);
        let v2 = pages.remove_strokes(key, &[1]);
        assert!(v2 > v1);
        assert!(pages.fetch(key, 0).unwrap().ink.is_empty());
        pages.close_page(key);
        assert!(pages.fetch(key, 0).is_none());
    }

    fn chunk_area(chunks: &[ColorChunk]) -> f32 {
        chunks
            .iter()
            .map(|c| {
                c.indices
                    .chunks_exact(3)
                    .map(|t| {
                        let p = |i: u16| (c.positions[2 * i as usize], c.positions[2 * i as usize + 1]);
                        let (a, b, d) = (p(t[0]), p(t[1]), p(t[2]));
                        ((b.0 - a.0) * (d.1 - a.1) - (b.1 - a.1) * (d.0 - a.0)).abs() / 2.0
                    })
                    .sum::<f32>()
            })
            .sum()
    }

    fn marker(id: i64, color: u32, from: (f32, f32), to: (f32, f32)) -> StrokeInput {
        StrokeInput { marker: true, points: vec![Point::new(from.0, from.1, 4.0), Point::new(to.0, to.1, 4.0)], ..line(id, color, 0.0) }
    }

    // ET-02: markers are not in the ink chunks; per colour they come merged (the crossing counts
    // once), hidden ones are left out, and replacing or removing a marker updates the merged mesh.
    #[test]
    fn markers_are_merged_per_colour_and_follow_changes() {
        let pages = MeshPages::default();
        let key = (1, 1);
        let yellow = 0xffffeb3b;
        let a = marker(1, yellow, (0.0, 10.0), (20.0, 10.0));
        let b = marker(2, yellow, (10.0, 0.0), (10.0, 20.0));
        pages.open_page(key, vec![], vec![line(3, 0xff000000, 30.0), a.clone(), b.clone()]);
        let m = pages.fetch(key, 0).unwrap();
        assert!(m.ink.iter().all(|c| c.color == 0xff000000), "markers must not be in the ink");
        assert!(!m.markers.is_empty() && m.markers.iter().all(|c| c.color == yellow));
        let bar = 20.0 * 4.0 + std::f32::consts::PI * 4.0; // one marker: 20 × 4 with round caps
        assert!((chunk_area(&m.markers) - (2.0 * bar - 16.0)).abs() < 0.5, "area {}", chunk_area(&m.markers));

        // Hidden (being erased): left out; shown again: back.
        pages.set_hidden(key, &[2]);
        assert!((chunk_area(&pages.fetch(key, 0).unwrap().markers) - bar).abs() < 0.5);
        pages.set_hidden(key, &[]);
        assert!((chunk_area(&pages.fetch(key, 0).unwrap().markers) - (2.0 * bar - 16.0)).abs() < 0.5);

        // Moved (same ID, new points) so they no longer cross: both count fully.
        pages.add_strokes(key, vec![marker(2, yellow, (0.0, 30.0), (20.0, 30.0))], &[]);
        assert!((chunk_area(&pages.fetch(key, 0).unwrap().markers) - 2.0 * bar).abs() < 0.5);

        // A pen stroke doesn't touch the markers; removing a marker does.
        pages.add_strokes(key, vec![line(4, 0xff000000, 40.0)], &[]);
        assert!((chunk_area(&pages.fetch(key, 0).unwrap().markers) - 2.0 * bar).abs() < 0.5);
        pages.remove_strokes(key, &[1, 2]);
        assert!(pages.fetch(key, 0).unwrap().markers.is_empty());

        // A pen stroke of the same colour as a marker stays ink.
        pages.add_strokes(key, vec![line(5, yellow, 50.0), marker(6, yellow, (0.0, 60.0), (20.0, 60.0))], &[]);
        let m = pages.fetch(key, 0).unwrap();
        assert!(m.ink.iter().any(|c| c.color == yellow));
        assert!((chunk_area(&m.markers) - bar).abs() < 0.5);
    }

    // ET-04: a pencil stroke's mesh covers each point once (it never darkens where it overlaps
    // itself), and pencil chunks are never packed with pen chunks of the same colour.
    #[test]
    fn pencil_strokes_are_overlap_free_and_kept_apart() {
        let pages = MeshPages::default();
        let key = (1, 1);
        // An hourglass of straight segments: the first and third segment cross.
        let looped = vec![Point::new(0.0, 0.0, 2.0), Point::new(10.0, 10.0, 2.0), Point::new(10.0, 0.0, 2.0), Point::new(0.0, 10.0, 2.0)];
        let pencil = StrokeInput { pencil: true, smooth: false, points: looped.clone(), ..line(1, 0xff000000, 0.0) };
        let pen = StrokeInput { smooth: false, points: looped, ..line(2, 0xff000000, 0.0) };
        pages.open_page(key, vec![], vec![pencil.clone(), pen.clone()]);
        let m = pages.fetch(key, 0).unwrap();
        assert!(m.ink.iter().any(|c| c.pencil) && m.ink.iter().any(|c| !c.pencil));
        let area = |chunks: &[ColorChunk]| chunk_area(chunks);
        let pencil_area = area(&m.ink.iter().filter(|c| c.pencil).cloned().collect::<Vec<_>>());
        let pen_area = area(&m.ink.iter().filter(|c| !c.pencil).cloned().collect::<Vec<_>>());
        // Same shape: the pen mesh counts the overlaps, the pencil mesh doesn't.
        assert!(pencil_area < pen_area - 1.0, "pencil {pencil_area} pen {pen_area}");
        let single = marker::merge(&[&crate::engine::mesh::stroke_mesh_rough(&pencil.points, false, &pages.params(0))]);
        assert!((pencil_area - chunk_area(&{ let mut c = Vec::new(); append(&mut c, 0, &single); c })).abs() < 0.01);
    }

    // ET-04: the rough pencil edge is the same every time (stroke being drawn and stored stroke
    // match) and only moves the edge a little (area within 10 % of the plain stroke).
    #[test]
    fn rough_pencil_edge_is_deterministic_and_small() {
        use crate::engine::mesh::stroke_mesh_rough;
        let pts: Vec<Point> = (0..60).map(|i| Point::new(i as f32 * 0.3, (i as f32 * 0.2).sin() * 2.0, 0.6)).collect();
        let p = params(0, false);
        let a = stroke_mesh_rough(&pts, true, &p);
        assert_eq!(a, stroke_mesh_rough(&pts, true, &p));
        let mesh_area = |m: &StrokeMesh| { let mut c = Vec::new(); append(&mut c, 0, &marker::merge(&[m])); chunk_area(&c) };
        let plain = mesh_area(&stroke_mesh(&pts, true, &p));
        let rough = mesh_area(&a);
        assert!((rough - plain).abs() < plain * 0.1, "plain {plain} rough {rough}");
        assert_ne!(a.positions, stroke_mesh(&pts, true, &p).positions);
    }
}
