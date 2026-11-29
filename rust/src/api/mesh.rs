//! Dart-facing API of the mesh renderer (roadmap D15, R12-01).
//!
//! Change calls are `sync` and only store data (they keep their order and return the page version
//! after the change). [`mesh_fetch_page`] is async: it builds missing meshes of the requested
//! detail level (R8-03) on a worker thread and returns all chunks of the page; Dart drops results
//! older than what it already shows.
//! [`mesh_stroke`] builds the mesh of a single stroke synchronously for strokes being drawn, with
//! the same geometry as the page meshes, so a stroke doesn't change at pen-up.
use std::sync::LazyLock;

use flutter_rust_bridge::frb;

use crate::engine::geometry::Point;
use crate::engine::dash::Dash;
use crate::engine::mesh::{stroke_mesh_dashed, stroke_mesh_rough};
use crate::engine::mesh_page::{self, ColorChunk, MeshPages, StrokeInput};

static PAGES: LazyLock<MeshPages> = LazyLock::new(MeshPages::default);

/// A stroke for the mesh renderer. `points` holds x, y, width per point (mm).
pub struct MeshStroke {
    pub id: i64,
    /// 0xAARRGGBB
    pub color: u32,
    /// Freehand stroke (smoothed); false for shapes and lines (straight segments).
    pub smooth: bool,
    /// Marker (ET-02): see-through under the ink; returned merged in [`MeshPageData::markers`].
    pub marker: bool,
    /// Dash pattern (ET-03): dash length and gap in mm (`dash_off` 0: solid; `dash_on` 0: dots),
    /// points from `solid_from` on drawn solid (arrow heads).
    pub dash_on: f32,
    pub dash_off: f32,
    pub solid_from: u32,
    /// Pencil (ET-04): merged overlap-free per stroke, chunks marked [`MeshChunk::pencil`].
    pub pencil: bool,
    pub points: Vec<f32>,
}

/// Triangles of one colour; `indices` refer to x, y pairs in `positions`.
pub struct MeshChunk {
    pub color: u32,
    /// Pencil strokes: drawn see-through with the grain texture of their colour.
    pub pencil: bool,
    pub positions: Vec<f32>,
    pub indices: Vec<u16>,
}

pub struct MeshPageData {
    pub version: u64,
    /// Detail level of the chunks (R8-03).
    pub level: u32,
    /// Measurement: Rust time for building missing stroke meshes / packing (µs), meshes built.
    pub build_us: u64,
    pub pack_us: u64,
    pub built: u32,
    pub background: Vec<MeshChunk>,
    pub ink: Vec<MeshChunk>,
    /// Markers, merged per colour (no overlaps inside a colour); drawn see-through under the ink.
    pub markers: Vec<MeshChunk>,
}

fn input(s: MeshStroke) -> StrokeInput {
    StrokeInput {
        id: s.id,
        color: s.color,
        smooth: s.smooth,
        marker: s.marker,
        pencil: s.pencil,
        dash: (s.dash_off > 0.0).then_some(Dash { on: s.dash_on, off: s.dash_off, solid_from: s.solid_from as usize }),
        points: s.points.chunks_exact(3).map(|p| Point::new(p[0], p[1], p[2])).collect(),
    }
}

fn inputs(strokes: Vec<MeshStroke>) -> Vec<StrokeInput> {
    strokes.into_iter().map(input).collect()
}

fn chunk(c: ColorChunk) -> MeshChunk {
    MeshChunk { color: c.color, pencil: c.pencil, positions: c.positions, indices: c.indices }
}

/// Drops all pages (after a hot restart Rust may still hold pages of the previous run).
#[frb(sync)]
pub fn mesh_reset() {
    PAGES.reset();
}

#[frb(sync)]
pub fn mesh_open_page(doc: i64, page: i64, background: Vec<MeshStroke>, strokes: Vec<MeshStroke>) {
    PAGES.open_page((doc, page), inputs(background), inputs(strokes));
}

#[frb(sync)]
pub fn mesh_close_page(doc: i64, page: i64) {
    PAGES.close_page((doc, page));
}

#[frb(sync)]
pub fn mesh_close_document(doc: i64) {
    PAGES.close_document(doc);
}

/// Adds strokes (same ID replaces). Returns the page version after the change (0: not open).
/// `positions` empty: new strokes go on top. Otherwise one per stroke, its index in the page's
/// stroke list after the change, strokes sorted by it (undo puts strokes back where they were).
#[frb(sync)]
pub fn mesh_add_strokes(doc: i64, page: i64, strokes: Vec<MeshStroke>, positions: Vec<u32>) -> u64 {
    PAGES.add_strokes((doc, page), inputs(strokes), &positions)
}

#[frb(sync)]
pub fn mesh_remove_strokes(doc: i64, page: i64, ids: Vec<i64>) -> u64 {
    PAGES.remove_strokes((doc, page), &ids)
}

/// Strokes not drawn (being erased or moved by a selection); replaces the previous set.
#[frb(sync)]
pub fn mesh_set_hidden(doc: i64, page: i64, ids: Vec<i64>) -> u64 {
    PAGES.set_hidden((doc, page), &ids)
}

#[frb(sync)]
pub fn mesh_set_background(doc: i64, page: i64, strokes: Vec<MeshStroke>) -> u64 {
    PAGES.set_background((doc, page), inputs(strokes))
}

/// All chunks of a page at a detail level (None if the page isn't open). Runs on a worker thread.
pub fn mesh_fetch_page(doc: i64, page: i64, level: u32) -> Option<MeshPageData> {
    PAGES.fetch((doc, page), level as usize).map(|m| MeshPageData {
        version: m.version,
        level: m.level as u32,
        build_us: m.build_us,
        pack_us: m.pack_us,
        built: m.built as u32,
        background: m.background.into_iter().map(chunk).collect(),
        ink: m.ink.into_iter().map(chunk).collect(),
        markers: m.markers.into_iter().map(chunk).collect(),
    })
}

/// Builds a page's meshes of a detail level ahead (for zooming in), without returning them. Runs on
/// a worker thread.
pub fn mesh_prepare_level(doc: i64, page: i64, level: u32) {
    PAGES.prepare((doc, page), level as usize);
}

/// Coarser overview levels on or off (developer setting). Dart fetches the open pages again.
#[frb(sync)]
pub fn mesh_set_coarse_overview(enabled: bool) {
    PAGES.set_coarse_overview(enabled);
}

/// Detail level for a view with `px_per_mm` device pixels per mm (zoom × device pixel ratio) while
/// `current` is shown; `current` stays near its range boundaries (hysteresis).
#[frb(sync)]
pub fn mesh_level_for(px_per_mm: f32, current: u32) -> u32 {
    mesh_page::level_for_current(px_per_mm, current as usize) as u32
}

/// Mesh of one stroke (being drawn) at a detail level, same geometry as the page meshes of that
/// level. Usually one chunk; very long strokes are split.
#[frb(sync)]
pub fn mesh_stroke(stroke: MeshStroke, level: u32) -> Vec<MeshChunk> {
    let s = input(stroke);
    // Pencil strokes are not merged here (this runs on the UI thread at every pen move and the
    // merge grows with the stroke): Dart draws them in a layer with replacing blend, which covers
    // each pixel once like the merged page mesh (ET-04).
    let params = PAGES.params(level as usize);
    let mesh = if s.pencil { stroke_mesh_rough(&s.points, s.smooth, &params) } else { stroke_mesh_dashed(&s.points, s.smooth, s.dash.as_ref(), &params) };
    let mut chunks = Vec::new();
    if !mesh.indices.is_empty() {
        mesh_page::append_stroke(&mut chunks, s.color, s.pencil, &mesh);
    }
    chunks.into_iter().map(chunk).collect()
}
