//! Temporary: renders a patch of handwriting at two detail levels, magnified, to compare shapes.
use bn_renderer::engine::geometry::Point;
use bn_renderer::engine::mesh::stroke_mesh;
use bn_renderer::engine::mesh_page::params;
use tiny_skia::{FillRule, Paint, PathBuilder, Pixmap, Transform};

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
    let args: Vec<String> = std::env::args().collect();
    let out = &args[1];
    let levels: Vec<usize> = args[2].split(',').map(|s| s.parse().unwrap()).collect();
    let scale: f32 = args[3].parse().unwrap(); // px per mm
    let strokes = handwriting(400, &mut Rng(0x9e3779b97f4a7c15));
    let (x0, y0, w, h) = (14.0f32, 16.0f32, 60.0f32, 14.0f32);
    let (pw, ph) = ((w * scale) as u32, (h * scale) as u32);
        let mut paint = Paint::default();
    paint.set_color_rgba8(0, 0, 0, 255);
    paint.anti_alias = scale < 10.0;
    for &level in levels.iter() {
        let mut pixmap = Pixmap::new(pw, ph).unwrap();
        pixmap.fill(tiny_skia::Color::WHITE);
        let p = params(level, true);
        let mut pb = PathBuilder::new();
        for s in &strokes {
            let m = stroke_mesh(s, true, &p);
            let v = |i: u32| ((m.positions[2 * i as usize] - x0) * scale, (m.positions[2 * i as usize + 1] - y0) * scale);
            for t in m.indices.chunks(3) {
                let (a, b, c) = (v(t[0]), v(t[1]), v(t[2]));
                pb.move_to(a.0, a.1);
                pb.line_to(b.0, b.1);
                pb.line_to(c.0, c.1);
                pb.close();
            }
        }
        if let Some(path) = pb.finish() {
            pixmap.fill_path(&path, &paint, FillRule::Winding, Transform::identity(), None);
        }
        pixmap.save_png(format!("{out}_L{level}.png")).unwrap();
    }
}
