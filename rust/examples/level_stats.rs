//! Vertex counts and build times per detail level (R8-03) for one dense page, with strokes shaped
//! like `tool/generate_perf_document_test.dart` (3000 handwriting strokes, 20–60 points each).
//! Run: `cargo run --release --example level_stats`.
use std::time::Instant;

use bn_renderer::engine::geometry::Point;
use bn_renderer::engine::mesh::stroke_mesh;
use bn_renderer::engine::mesh_page::{params, tolerance, MeshPages, StrokeInput, LEVELS};

/// Small deterministic generator (xorshift), so the numbers are repeatable.
struct Rng(u64);
impl Rng {
    fn next(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 >> 40) as f32 / (1u64 << 24) as f32
    }
}

fn handwriting(count: usize, rng: &mut Rng) -> Vec<Vec<Point>> {
    let (left, right, top, bottom, line_gap) = (15.0f32, 195.0f32, 20.0f32, 285.0f32, 8.0f32);
    let (mut x, mut line_y, mut pass) = (left, top, 0.0f32);
    let mut strokes = Vec::new();
    while strokes.len() < count {
        let n = 20 + (rng.next() * 41.0) as usize;
        let (mut px, mut py) = (x, line_y + pass + (rng.next() - 0.5) * 2.0);
        let (mut heading, mut turn) = (rng.next() * 2.0 * std::f32::consts::PI, 0.0f32);
        let base_w = 0.35 + rng.next() * 0.25;
        let (mut min_x, mut max_x) = (px, px);
        let mut points = Vec::with_capacity(n);
        for i in 0..n {
            let t = i as f32 / (n - 1) as f32;
            let pressure = (0.35 + 0.65 * (std::f32::consts::PI * t).sin().sqrt() + (rng.next() - 0.5) * 0.1).clamp(0.2, 1.1);
            points.push(Point::new(px, py, base_w * pressure));
            turn = (turn + (rng.next() - 0.5) * 0.35).clamp(-0.5, 0.5);
            heading += turn;
            let dy = py - (line_y + pass);
            if dy.abs() > 2.5 {
                heading = (-dy).atan2(0.4) + (rng.next() - 0.5) * 0.5;
            }
            let step = 0.25 + rng.next() * 0.15;
            px += heading.cos() * step;
            py += heading.sin() * step;
            min_x = min_x.min(px);
            max_x = max_x.max(px);
        }
        strokes.push(points);
        x += (max_x - min_x) * 0.8 + 0.5 + rng.next() * 1.5;
        if rng.next() < 0.12 {
            x += 3.0;
        }
        if x > right {
            x = left;
            line_y += line_gap;
            if line_y > bottom {
                line_y = top;
                pass += 2.7;
            }
        }
    }
    strokes
}

fn main() {
    let strokes = handwriting(3000, &mut Rng(0x9e3779b97f4a7c15));
    let points: usize = strokes.iter().map(|s| s.len()).sum();
    println!("one page: {} strokes, {} points", strokes.len(), points);
    println!("{:<6} {:>14} {:>12} {:>10}", "level", "tolerance mm", "vertices", "build ms");
    // Old single level (before R8-03) for comparison.
    let old = bn_renderer::engine::mesh::MeshParams::for_tolerance(0.004);
    let t = Instant::now();
    let v: usize = strokes.iter().map(|s| stroke_mesh(s, true, &old).vertex_count()).sum();
    println!("{:<6} {:>14.4} {:>12} {:>10.1}", "old", 0.004, v, t.elapsed().as_secs_f64() * 1000.0);
    for level in 0..LEVELS {
        let p = params(level, false);
        let t = Instant::now();
        let v: usize = strokes.iter().map(|s| stroke_mesh(s, true, &p).vertex_count()).sum();
        println!("{:<6} {:>14.4} {:>12} {:>10.1}", level, tolerance(level, false), v, t.elapsed().as_secs_f64() * 1000.0);
    }
    // Chunks (draw calls) with the test document's colours: 10 % blue, 5 % red, rest black.
    let mut rng = Rng(0x1234567);
    let pages = MeshPages::default();
    let inputs: Vec<StrokeInput> = strokes
        .iter()
        .enumerate()
        .map(|(i, s)| {
            let r = rng.next();
            let color = if r < 0.1 { 0xff1565c0 } else if r < 0.15 { 0xffc62828 } else { 0xff000000 };
            StrokeInput { id: i as i64, color, smooth: true, marker: false, dash: None, pencil: false, points: s.clone() }
        })
        .collect();
    let runs = 1 + inputs.windows(2).filter(|w| w[0].color != w[1].color).count();
    pages.open_page((1, 1), vec![], inputs);
    println!("colour runs in drawing order (chunks without merging, at least): {runs}");
    for level in 0..LEVELS {
        let m = pages.fetch((1, 1), level).unwrap();
        println!("level {level}: {} chunks, pack {:.1} ms", m.ink.len(), m.pack_us as f64 / 1000.0);
    }
}
