# [Linux][Wayland] Subsurface renderer triggers a full-window GTK software repaint (new wl_shm buffer) on every frame

## Summary

The Wayland subsurface renderer added in 3.50 (`FlViewRendererSubsurface`, flutter#191389) presents each frame through its EGL subsurface. Then, from `redraw_cb` (scheduled with `g_idle_add` in `fl_view_renderer_subsurface_present_layers`), it calls `gtk_widget_queue_draw()` on the renderer widget. The draw handler only paints the background, but GTK3 on Wayland still repaints the whole widget area on the CPU into a **newly allocated `wl_shm` buffer** and commits the parent `wl_surface`. The compositor then has to upload that buffer as a texture.

So every Flutter frame costs one window-sized CPU repaint, an shm allocation and a texture upload, in addition to the GL frame. On weak hardware this caps the frame rate well below the refresh rate, even for trivial apps, and the cost grows with window size. Pointer-driven apps (drawing, scrolling) and plain UI (menus, animations) are all affected.

The subsurface appears to stay in the default *synchronized* mode (no `wl_subsurface_set_desync` in `fl_subsurface_egl.cc`). If so, the parent commit is what makes the new subsurface buffer visible, which may be why the redraw is there. Committing the parent surface without a GTK repaint, or using a desynchronized subsurface while the size isn't changing, would avoid the cost.

## Environment

- Flutter 3.50.1 (stable), release build, Impeller (default)
- Fedora 45, KDE Plasma / KWin 6.8.3, Wayland session, scale 100 %
- Lenovo ThinkPad Yoga 260: Intel Core i5-6300U, Intel HD Graphics 520, Mesa 26.2.7 (i915/iris)
- Also seen on an RTX 2080 Super desktop (KDE Wayland, 4K at 120 Hz), less severe there

## Steps to reproduce

1. `flutter create repro`, replace `lib/main.dart` with the code below, then `flutter build linux --release`.
2. Run it in a Wayland session and maximize the window:
   ```
   WAYLAND_DEBUG=client ./build/linux/x64/release/bundle/repro 2> wl.txt
   ```
   Let it animate for a few seconds, then close it.
3. Count the parent surface's shm allocations against the EGL subsurface commits:
   ```
   grep -c 'mesa egl surface queue.*-> wl_surface#.*\.commit' wl.txt   # Flutter frames (subsurface)
   grep -c 'Default Queue.*-> wl_surface#.*\.commit' wl.txt            # GTK parent commits
   grep -c -- '-> wl_shm#.*create_pool' wl.txt                         # new shm pools
   grep -- '-> wl_surface#.*\.damage(' wl.txt | sort | uniq -c | sort -rn | head -3
   ```

## Code sample

```dart
import 'package:flutter/material.dart';

void main() => runApp(const MaterialApp(home: Dot()));

class Dot extends StatefulWidget {
  const Dot({super.key});
  @override
  State<Dot> createState() => _DotState();
}

class _DotState extends State<Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  int _frames = 0;
  final Stopwatch _sw = Stopwatch()..start();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        _frames++;
        if (_sw.elapsedMilliseconds >= 1000) {
          debugPrint('fps: $_frames');
          _frames = 0;
          _sw.reset();
        }
        return CustomPaint(painter: _DotPainter(_c.value), child: const SizedBox.expand());
      },
    );
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(Offset(size.width * t, size.height / 2), 20, Paint()..color = Colors.red);
  }

  @override
  bool shouldRepaint(_DotPainter old) => old.t != t;
}
```

## Expected results

Each Flutter frame is one EGL buffer commit on the subsurface. The parent surface isn't repainted (or at most gets a commit with no new buffer), and the frame rate reaches the display refresh rate for a trivial app.

## Actual results

Each subsurface commit is paired with a parent-surface commit that attaches a **new shm buffer the size of the whole window**, with damage covering the entire Flutter area. GTK also resends `set_min_size`, `set_max_size` and `set_window_geometry` each time. Excerpt from one frame (maximized, 1920×1036 window incl. header bar):

```
{mesa egl surface queue}  -> wl_surface#45.attach(wl_buffer#64, 0, 0)
{mesa egl surface queue}  -> wl_surface#45.damage_buffer(0, 0, 2147483647, 2147483647)
{mesa egl surface queue}  -> wl_surface#45.commit()
{mesa egl surface queue}  -> wl_display#1.sync(new id wl_callback#52)
{Default Queue}  -> wl_shm#7.create_pool(new id wl_shm_pool#48, fd 25, 7956480)
{Default Queue}  -> wl_shm_pool#48.create_buffer(new id wl_buffer#57, 0, 1920, 1036, 7680, 0)
{Default Queue}  -> wl_surface#35.attach(wl_buffer#57, 0, 0)
{Default Queue}  -> wl_surface#35.set_buffer_scale(1)
{Default Queue}  -> wl_surface#35.damage(0, 48, 1920, 988)
{Default Queue}  -> xdg_toplevel#37.set_min_size(190, 48)
{Default Queue}  -> xdg_toplevel#37.set_max_size(0, 0)
{Default Queue}  -> xdg_surface#36.set_window_geometry(0, 0, 1920, 1036)
{Default Queue}  -> wl_surface#35.frame(new id wl_callback#56)
{Default Queue}  -> wl_surface#35.commit()
```

(`#45` = Flutter's EGL subsurface, `#35` = GTK's toplevel surface; `damage(0, 48, 1920, 988)` is the entire FlView area below the header bar.)

Counts over a ~5 min session: **556 subsurface commits, 600 parent commits, 516 `wl_shm.create_pool`**.

Measured on the HD 520 machine:

- Native GL (`es2gears_wayland -fullscreen`, 1920×1080): steady **60 fps**, so the compositor and driver can present full-screen frames at the refresh rate.
- Flutter app, maximized, under continuous pointer input: **20–30 fps**. The main thread runs at 50–60 % of a core, while the measured Flutter work is only ~1.5 ms build + 5–7 ms raster per frame.
- Minimal animation app (like the sample above), maximized at 100 %: **52–60 fps with visible stutter**. At 120 % scale (GTK renders at scale 2): ~30 fps.
- RTX 2080 Super desktop, 4K, minimal app: maximized 20 fps on 3.47.6 → 30–33 fps on 3.50.1. Better with the subsurface renderer, but still far from 60/120.

At 30 fps that is about 240 MB/s of CPU-written shm buffers that the compositor must also upload. On an integrated GPU sharing memory bandwidth with a dual-core CPU, that dominates the frame time.

## Relevant code (3.50.1)

- `engine/src/flutter/shell/platform/linux/fl_view_renderer_subsurface.cc`
  - `fl_view_renderer_subsurface_present_layers()`: presents via `fl_subsurface_egl_present()`, then `g_idle_add(redraw_cb, ...)`.
  - `redraw_cb()`: when not sized to content, calls `gtk_widget_queue_draw(GTK_WIDGET(self))`.
  - draw handler: `fl_view_renderer_paint_background()` (full widget area), returns `TRUE`.
- `engine/src/flutter/shell/platform/linux/fl_subsurface_egl.cc`: `eglSwapBuffers()` on the subsurface; no `wl_subsurface_set_desync`.

## Possible fixes

- Don't queue a GTK redraw per frame. If the parent commit is needed (synchronized subsurface), commit the parent `wl_surface` directly without attaching a new buffer, or
- Switch the subsurface to desynchronized mode outside of resizes (only resizes need parent/child atomicity), or
- At least restrict the redraw to a minimal damage region, so GTK doesn't repaint and reupload the full window.

## Related

- flutter#191389: subsurface renderer (introduced the code path)
- Before 3.50, the GTK path (`gdk_cairo_draw_from_gl`) showed the same scaling with window size; see the RTX numbers above.
