//! Dashed and dotted strokes (ET-03).
//!
//! A dashed stroke is still one stroke (one object for the eraser, selection and undo); only its
//! mesh has gaps. The input points are cut by arc length into pieces of `on` mm separated by `off`
//! mm, and each piece is meshed like a stroke of its own (round caps). `on == 0` gives dots: each
//! piece is a single point, meshed as a disc of the stroke width. Points from `solid_from` on are
//! drawn as one solid piece (an arrow's head on a dashed arrow).
use super::geometry::Point;

/// Dash pattern of a stroke, in mm along the stroke.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Dash {
    /// Length of each dash (0: dots).
    pub on: f32,
    /// Gap after each dash (measured between the dash ends, i.e. between the caps' centres).
    pub off: f32,
    /// Index of the first input point that is drawn solid (input length: no solid part).
    pub solid_from: usize,
}

/// Upper bound for pieces per stroke, so a tiny pattern on a long line can't explode.
const MAX_PIECES: usize = 20_000;
/// Smallest pattern period (mm); smaller ones are drawn solid.
const MIN_PERIOD: f32 = 0.05;

/// The pieces of `points` to draw with `dash`.
pub fn pieces(points: &[Point], dash: &Dash) -> Vec<Vec<Point>> {
    let split = dash.solid_from.min(points.len());
    let (dashed, solid) = points.split_at(split);
    let mut out = Vec::new();
    let period = dash.on.max(0.0) + dash.off.max(0.0);
    if dashed.len() >= 2 && period >= MIN_PERIOD && dash.off > 0.0 {
        cut(dashed, dash.on.max(0.0), dash.off, &mut out);
    } else if !dashed.is_empty() {
        out.push(dashed.to_vec());
    }
    if !solid.is_empty() {
        // The solid part starts where the dashed part ended (shared corner point).
        let mut s = Vec::with_capacity(solid.len() + 1);
        if let Some(last) = dashed.last() {
            s.push(*last);
        }
        s.extend_from_slice(solid);
        out.push(s);
    }
    out
}

fn lerp(a: Point, b: Point, t: f32) -> Point {
    Point::new(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.width + (b.width - a.width) * t)
}

/// Walks the polyline and cuts it into dashes of `on` separated by gaps of `off`.
fn cut(points: &[Point], on: f32, off: f32, out: &mut Vec<Vec<Point>>) {
    let mut drawing = true; // the pattern starts with a dash
    let mut left = on; // length left in the current dash or gap
    let mut current: Vec<Point> = vec![points[0]];
    for w in points.windows(2) {
        let (a, b) = (w[0], w[1]);
        let len = ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt();
        let mut pos = 0.0; // distance along this segment
        while len - pos >= left {
            pos += left;
            let p = lerp(a, b, if len > 0.0 { pos / len } else { 0.0 });
            if drawing {
                current.push(p);
                out.push(std::mem::take(&mut current));
                if out.len() >= MAX_PIECES {
                    return;
                }
                left = off;
            } else {
                current = vec![p];
                left = on;
            }
            drawing = !drawing;
        }
        left -= len - pos;
        if drawing && len - pos > 0.0 {
            current.push(b);
        }
    }
    // A dash cut short by the end of the stroke (a lone point here means a gap ended exactly at
    // the end: nothing to draw).
    if drawing && current.len() >= 2 {
        out.push(current);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(len: f32) -> Vec<Point> {
        vec![Point::new(0.0, 0.0, 0.5), Point::new(len, 0.0, 0.5)]
    }

    fn span(piece: &[Point]) -> (f32, f32) {
        (piece.first().unwrap().x, piece.last().unwrap().x)
    }

    #[test]
    fn dashes_follow_the_pattern() {
        let p = pieces(&line(10.0), &Dash { on: 2.0, off: 1.0, solid_from: 2 });
        let spans: Vec<_> = p.iter().map(|s| span(s)).collect();
        assert_eq!(spans.len(), 4);
        for (i, (a, b)) in spans.iter().enumerate() {
            assert!((a - i as f32 * 3.0).abs() < 1e-4 && (b - (i as f32 * 3.0 + 2.0).min(10.0)).abs() < 1e-4, "{spans:?}");
        }
    }

    #[test]
    fn dots_are_single_points() {
        let p = pieces(&line(10.0), &Dash { on: 0.0, off: 2.5, solid_from: 2 });
        // dots at 0, 2.5, 5, 7.5, 10
        let xs: Vec<f32> = p.iter().map(|s| s[0].x).collect();
        assert_eq!(xs.len(), 5, "{xs:?}");
        assert!(p.iter().all(|s| s.len() == 1 || (s.len() == 2 && (s[0].x - s[1].x).abs() < 1e-4)));
    }

    #[test]
    fn dashes_continue_around_corners() {
        // 3 mm right, then 3 mm down: pattern 2 on / 1 off -> dash 0..2, gap 2..3, dash 3..5 (round the corner)
        let pts = vec![Point::new(0.0, 0.0, 0.5), Point::new(3.0, 0.0, 0.5), Point::new(3.0, 3.0, 0.5)];
        let p = pieces(&pts, &Dash { on: 2.0, off: 1.0, solid_from: 3 });
        assert_eq!(p.len(), 2);
        assert_eq!(p[1].first().unwrap().x, 3.0);
        assert!((p[1].last().unwrap().y - 2.0).abs() < 1e-4, "{:?}", p[1]);
    }

    #[test]
    fn solid_tail_and_degenerate_patterns() {
        // Arrow: shaft dashed, head (from point 2) solid and attached to the last shaft point.
        let pts = vec![Point::new(0.0, 0.0, 0.5), Point::new(10.0, 0.0, 0.5), Point::new(8.0, 2.0, 0.5)];
        let p = pieces(&pts, &Dash { on: 2.0, off: 1.0, solid_from: 2 });
        assert_eq!(p.last().unwrap(), &vec![pts[1], pts[2]]);
        // No gap: one solid piece.
        assert_eq!(pieces(&line(10.0), &Dash { on: 2.0, off: 0.0, solid_from: 2 }).len(), 1);
        // Tiny pattern on a long line stays bounded.
        assert!(pieces(&line(1e6), &Dash { on: 0.0, off: 0.05, solid_from: 2 }).len() <= MAX_PIECES);
    }
}
