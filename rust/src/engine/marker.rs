//! Marker strokes without overlaps (ET-02).
//!
//! Markers are drawn see-through (Dart applies the opacity) under all other ink. Drawn as plain
//! stroke meshes they would get darker wherever triangles overlap: inside one stroke (joins, caps,
//! sharp turns) and where two markers of the same colour cross. So all markers of one colour on a
//! page are merged into one shape (union of their triangles, non-zero fill) and triangulated
//! again: every point of the page is covered at most once per colour.
//!
//! Measured on the tablet (2026-11-29, throwaway benchmark): 30 markers per page take 2 ms per page
//! and 0.5 ms for one colour again; 200 markers 19 ms / 6 ms. The merged mesh has fewer triangles
//! than its input. A see-through layer per page instead cost too many frames with several pages
//! visible (roadmap ET-02).
use i_overlay::core::fill_rule::FillRule;
use i_overlay::core::overlay_rule::OverlayRule;
use i_overlay::float::overlay::FloatOverlay;
use i_triangle::float::triangulatable::Triangulatable;

use super::mesh::StrokeMesh;

/// One mesh without overlapping triangles covering exactly the area of `meshes`.
pub fn merge(meshes: &[&StrokeMesh]) -> StrokeMesh {
    // The triangles as counter-clockwise contours: fans and strips have either orientation, and
    // mixed orientation would cancel out under the non-zero rule.
    let mut contours: Vec<Vec<[f32; 2]>> = Vec::new();
    for m in meshes {
        for t in m.indices.chunks_exact(3) {
            let p = |i: u32| [m.positions[2 * i as usize], m.positions[2 * i as usize + 1]];
            let (a, b, c) = (p(t[0]), p(t[1]), p(t[2]));
            let cross = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
            if cross.abs() < 1e-12 {
                continue; // degenerate, covers nothing
            }
            contours.push(if cross > 0.0 { vec![a, b, c] } else { vec![a, c, b] });
        }
    }
    let mut out = StrokeMesh::default();
    if contours.is_empty() {
        return out;
    }
    let shapes = FloatOverlay::with_subj(&contours).overlay(OverlayRule::Subject, FillRule::NonZero);
    if shapes.is_empty() {
        return out;
    }
    let tri = shapes.triangulate().to_triangulation::<u32>();
    out.positions = tri.points.iter().flat_map(|p| [p[0], p[1]]).collect();
    out.indices = tri.indices;
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::geometry::Point;
    use crate::engine::mesh::{stroke_mesh, MeshParams};

    fn area(m: &StrokeMesh) -> f32 {
        m.indices
            .chunks_exact(3)
            .map(|t| {
                let p = |i: u32| (m.positions[2 * i as usize], m.positions[2 * i as usize + 1]);
                let (a, b, c) = (p(t[0]), p(t[1]), p(t[2]));
                ((b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)).abs() / 2.0
            })
            .sum()
    }

    fn marker(points: &[(f32, f32)]) -> StrokeMesh {
        let pts: Vec<Point> = points.iter().map(|&(x, y)| Point::new(x, y, 4.0)).collect();
        stroke_mesh(&pts, true, &MeshParams::for_tolerance(0.01))
    }

    // Two crossing markers: the merged area is the area covered once, less than the sum of both
    // meshes (which count the crossing twice), and no triangle of the result overlaps another
    // (total triangle area = covered area, checked against a sampled coverage count).
    #[test]
    fn crossing_markers_are_covered_once() {
        let a = marker(&[(0.0, 10.0), (20.0, 10.0)]);
        let b = marker(&[(10.0, 0.0), (10.0, 20.0)]);
        let merged = merge(&[&a, &b]);
        let sum = area(&a) + area(&b);
        // Two 20 × 4 bars with round caps crossing in a 4 × 4 square.
        let expected = 2.0 * (20.0 * 4.0 + std::f32::consts::PI * 4.0) - 16.0;
        assert!((area(&merged) - expected).abs() < 0.5, "merged {} expected {expected}", area(&merged));
        assert!(area(&merged) < sum - 10.0);

        // Coverage count on a grid: never more than 1.
        let inside = |m: &StrokeMesh, x: f32, y: f32| {
            m.indices
                .chunks_exact(3)
                .filter(|t| {
                    let p = |i: u32| (m.positions[2 * i as usize], m.positions[2 * i as usize + 1]);
                    let (a, b, c) = (p(t[0]), p(t[1]), p(t[2]));
                    let s = |p: (f32, f32), q: (f32, f32)| (q.0 - p.0) * (y - p.1) - (q.1 - p.1) * (x - p.0);
                    let (d1, d2, d3) = (s(a, b), s(b, c), s(c, a));
                    (d1 > 0.0 && d2 > 0.0 && d3 > 0.0) || (d1 < 0.0 && d2 < 0.0 && d3 < 0.0)
                })
                .count()
        };
        for i in 0..100 {
            for j in 0..100 {
                let (x, y) = (-3.0 + i as f32 * 0.263, -3.0 + j as f32 * 0.263);
                assert!(inside(&merged, x, y) <= 1, "covered twice at {x}, {y}");
            }
        }
    }

    #[test]
    fn nothing_in_nothing_out() {
        assert!(merge(&[]).indices.is_empty());
        assert!(merge(&[&StrokeMesh::default()]).indices.is_empty());
    }
}
