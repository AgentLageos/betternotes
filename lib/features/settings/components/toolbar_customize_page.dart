import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/core/components/color_picker.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/tool_button.dart' show ToolButton;
import 'package:frognotes/features/editor/components/top_bar/buttons/tool_options_menus.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/width_selector_bar.dart'
    show StrokeWidthDot, showStrokeWidthDialog;
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/toolbar_layout.dart';
import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
import 'package:frognotes/features/editor/models/tools/laser_tool.dart';
import 'package:frognotes/features/editor/models/tools/text_tool.dart';
import 'package:frognotes/features/editor/models/tools/line_tool.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';
import 'package:frognotes/features/editor/models/tools/selection_tool.dart';
import 'package:frognotes/features/editor/models/tools/shape_tool.dart';
import 'package:frognotes/features/editor/models/tools/tool.dart';
import 'package:frognotes/l10n/app_localizations.dart';

// ---------------------------------------------------------------------------
// Drag payloads. Everything on this page is moved with Flutter's Draggable /
// DragTarget, so items can travel between areas (palette -> toolbar -> trash),
// which the built-in reorderable lists can't do.
// ---------------------------------------------------------------------------

sealed class _Drag {
  const _Drag();
}

/// An item that is already in the toolbar.
class _ItemDrag extends _Drag {
  const _ItemDrag(this.kind, this.index);
  final ToolbarItemKind kind;
  final int index;
}

/// A new item from the palette; [newTool] creates the tool on drop.
class _NewItemDrag extends _Drag {
  const _NewItemDrag(this.kind, [this.newTool]);
  final ToolbarItemKind kind;
  final Tool Function()? newTool;
}

/// A section that is already in the toolbar (by position).
class _SectionDrag extends _Drag {
  const _SectionDrag(this.position);
  final int position;
}

/// A hidden section from the palette.
class _NewSectionDrag extends _Drag {
  const _NewSectionDrag(this.type);
  final int type;
}

ToolbarItemKind? _kindOfSection(int type) => switch (type) {
      ToolbarSection.tools => ToolbarItemKind.tool,
      ToolbarSection.widths => ToolbarItemKind.width,
      ToolbarSection.colors => ToolbarItemKind.color,
      _ => null,
    };

int _sectionOfKind(ToolbarItemKind kind) => switch (kind) {
      ToolbarItemKind.tool => ToolbarSection.tools,
      ToolbarItemKind.width => ToolbarSection.widths,
      ToolbarItemKind.color => ToolbarSection.colors,
    };

String _sectionLabel(AppLocalizations l, int type) => switch (type) {
      ToolbarSection.tools => l.tools,
      ToolbarSection.widths => l.widths,
      ToolbarSection.colors => l.colors,
      _ => l.undo_redo,
    };

/// Full-screen editor for the toolbar layout. Every change applies and is saved
/// immediately.
class ToolbarCustomizePage extends ConsumerStatefulWidget {
  const ToolbarCustomizePage({super.key});

  @override
  ConsumerState<ToolbarCustomizePage> createState() => _ToolbarCustomizePageState();
}

class _ToolbarCustomizePageState extends ConsumerState<ToolbarCustomizePage> with ToolOptionsMenus {
  static const double handleWidth = 18;
  static const double headerHeight = 34;
  static const double bodyHeight = 64;

  /// Where a dragged item would be inserted: (kind, index), shown as a bar.
  (ToolbarItemKind, int)? itemInsert;

  /// Where a dragged section would be inserted (position), shown as a bar.
  int? sectionInsert;

  /// The drag in progress, if any (sections that can't take it are faded).
  _Drag? activeDrag;
  bool get dragging => activeDrag != null;

  void startDrag(_Drag d) => setState(() => activeDrag = d);

  void endDrag() {
    setState(() => activeDrag = null);
    clearMarkers();
  }

  /// Item kind of the drag in progress (null for sections or no drag).
  ToolbarItemKind? get draggedKind => switch (activeDrag) {
        _ItemDrag(kind: final k) => k,
        _NewItemDrag(kind: final k) => k,
        _ => null,
      };

  EditorSetup get setup => ref.read(editorSetupProvider)[editorIndex];

  void change(EditorSetup Function(EditorSetup s) f, {bool save = true}) =>
      ref.read(editorSetupProvider.notifier).updateSetup(editorIndex, f, save: save);

  void clearMarkers() {
    if (itemInsert != null || sectionInsert != null) {
      setState(() {
        itemInsert = null;
        sectionInsert = null;
      });
    }
  }

  // ---- actions ----

  void insertNew(_NewItemDrag d, [int? at]) {
    change((s) {
      var n = switch (d.kind) {
        ToolbarItemKind.tool => s.insertTool(d.newTool!(), at),
        ToolbarItemKind.width => s.insertWidth(s.suggestedNewWidth, at),
        ToolbarItemKind.color => s.insertColor(s.suggestedNewColor, at),
      };
      return n.addSection(_sectionOfKind(d.kind));     // adding an item shows its section
    });
  }

  void dropItem(_Drag data, ToolbarItemKind kind, int at) {
    switch (data) {
      case _ItemDrag(kind: final k, index: final from) when k == kind:
        change((s) => s.moveItem(kind, from, at));
      case _NewItemDrag(kind: final k) when k == kind:
        insertNew(data, at);
      default:
        break;
    }
  }

  void dropSection(_Drag data, int at) {
    switch (data) {
      case _SectionDrag(position: final from):
        change((s) => s.moveSection(from, at));
      case _NewSectionDrag(type: final type):
        change((s) => s.addSection(type, at));
      default:
        break;
    }
  }

  void remove(_Drag data) {
    switch (data) {
      case _ItemDrag(kind: final kind, index: final index):
        change((s) => s.removeItem(kind, index));
      case _SectionDrag(position: final pos):
        change((s) => s.removeSection(s.selectorPools[pos]));
      default:
        break;
    }
  }

  bool canRemove(_Drag data) {
    final s = setup;
    return switch (data) {
      _ItemDrag(kind: final kind) => s.itemCount(kind) > 1,
      _SectionDrag() => s.selectorPools.length > 1,
      _ => false,
    };
  }

  Future<void> editItem(ToolbarItemKind kind, int index, GlobalKey key) async {
    final s = setup;
    switch (kind) {
      case ToolbarItemKind.tool:
        editTool(s.tools[index], index, key);
      case ToolbarItemKind.width:
        final w = await showStrokeWidthDialog(context, s.widths[index]);
        if (w != null) change((s) => s.replaceWidth(index, w));
      case ToolbarItemKind.color:
        final c = await pickColor(context, s.colors[index]);
        if (c != null) change((s) => s.replaceColor(index, c));
    }
  }

  Future<void> confirmReset() async {
    final l = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.toolbar_reset_confirm),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l.toolbar_reset)),
        ],
      ),
    );
    if (ok == true) change((s) => s.resetToolbar());
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final s = ref.watch(editorSetupProvider)[editorIndex];
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.toolbar_customize),
        actions: [
          TextButton.icon(
            onPressed: confirmReset,
            icon: const Icon(Icons.restart_alt),
            label: Text(l.toolbar_reset),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.toolbar_hint, style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.75))),
          const SizedBox(height: 16),
          _buildToolbar(context, s),
          const SizedBox(height: 28),
          Text(l.toolbar_add_hint, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          _buildPalette(context, s, l),
          const SizedBox(height: 28),
          _buildTrash(context, l),
        ],
      ),
    );
  }

  // ---- toolbar ----

  Widget _buildToolbar(BuildContext context, EditorSetup s) {
    final scheme = Theme.of(context).colorScheme;
    final pools = s.selectorPools;
    final fractions = s.sectionFractions;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.5), width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      // Measured inside the border, so the sections fill exactly the inner width.
      child: LayoutBuilder(builder: (context, constraints) {
        final available = constraints.maxWidth - handleWidth * (pools.length - 1);
        final children = <Widget>[];
        for (var pos = 0; pos < pools.length; pos++) {
          if (pos > 0) children.add(_buildResizeHandle(context, pools[pos - 1], pools[pos], available));
          children.add(SizedBox(
            width: available * fractions[pos],
            child: _buildSection(context, s, pos),
          ));
        }
        return Row(children: children);
      }),
    );
  }

  Widget _buildResizeHandle(BuildContext context, int leftType, int rightType, double available) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) =>
          change((s) => s.resizeSections(leftType, rightType, d.delta.dx / available), save: false),
      onHorizontalDragEnd: (_) => ref.read(editorSetupProvider.notifier).saveToJson(),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: SizedBox(
          width: handleWidth,
          height: headerHeight + bodyHeight,
          child: Center(
            child: Container(
              width: 5,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSection(BuildContext context, EditorSetup s, int pos) {
    final l = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final type = s.selectorPools[pos];
    final canRemoveSection = s.selectorPools.length > 1;

    final header = Container(
      height: headerHeight,
      color: scheme.primary.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Icon(Icons.drag_indicator, size: 20, color: scheme.onSurface.withValues(alpha: 0.7)),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              _sectionLabel(l, type),
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          if (canRemoveSection)
            InkWell(
              onTap: () => change((s) => s.removeSection(type)),
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.close, size: 16, color: scheme.onSurface.withValues(alpha: 0.7)),
              ),
            ),
        ],
      ),
    );

    final draggableHeader = Draggable<_Drag>(
      data: _SectionDrag(pos),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => startDrag(_SectionDrag(pos)),
      onDragEnd: (_) => endDrag(),
      feedback: _feedbackChip(context, Icons.drag_indicator, _sectionLabel(l, type)),
      childWhenDragging: Opacity(opacity: 0.4, child: header),
      child: header,
    );

    final kind = _kindOfSection(type);
    final body = SizedBox(
      height: bodyHeight,
      child: kind == null ? _buildUndoRedoBody(context) : _buildItemList(context, s, kind),
    );

    // The whole section accepts sections (reorder / show hidden ones); its left or
    // right half decides whether the dropped section goes before or after it.
    return DragTarget<_Drag>(
      onWillAcceptWithDetails: (d) => d.data is _SectionDrag || d.data is _NewSectionDrag,
      onMove: (d) {
        final box = _sectionBoxes[pos]?.currentContext?.findRenderObject() as RenderBox?;
        if (box == null) return;
        final at = box.globalToLocal(d.offset).dx < box.size.width / 2 ? pos : pos + 1;
        if (sectionInsert != at || itemInsert != null) {
          setState(() {
            sectionInsert = at;
            itemInsert = null;
          });
        }
      },
      onLeave: (_) => clearMarkers(),
      onAcceptWithDetails: (d) {
        final at = sectionInsert ?? pos;
        clearMarkers();
        dropSection(d.data, at);
      },
      builder: (context, candidate, rejected) {
        final showBefore = sectionInsert == pos;
        final showAfter = sectionInsert == pos + 1 && pos == s.selectorPools.length - 1;
        final dragged = draggedKind;
        final faded = dragged != null && _kindOfSection(type) != dragged;
        return AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: faded ? 0.3 : 1,
          child: Container(
          key: _sectionBoxes.putIfAbsent(pos, () => GlobalKey()),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: showBefore ? scheme.primary : Colors.transparent, width: 4),
              right: BorderSide(color: showAfter ? scheme.primary : Colors.transparent, width: 4),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [draggableHeader, body],
          ),
        ),
        );
      },
    );
  }

  // Stable keys: a new key on every rebuild would recreate the draggables in the
  // middle of a drag (the markers rebuild the page while dragging).
  final Map<int, GlobalKey> _sectionBoxes = {};
  final Map<(ToolbarItemKind, int), GlobalKey> _targetKeys = {};
  final Map<(ToolbarItemKind, int), GlobalKey> _itemKeys = {};

  Widget _buildUndoRedoBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget circle(IconData icon) => Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary.withValues(alpha: 0.4)),
          child: Icon(icon, color: scheme.onSurface),
        );
    return ClipRect(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            SizedBox(height: bodyHeight, child: Center(child: circle(Icons.undo))),
            const SizedBox(width: 6),
            circle(Icons.redo),
          ],
        ),
      ),
    );
  }

  Widget _buildItemList(BuildContext context, EditorSetup s, ToolbarItemKind kind) {
    final count = s.itemCount(kind);
    final scheme = Theme.of(context).colorScheme;
    final insert = itemInsert;
    final insertAt = (insert != null && insert.$1 == kind) ? insert.$2 : null;

    bool accepts(_Drag data) => switch (data) {
          _ItemDrag(kind: final k) => k == kind,
          _NewItemDrag(kind: final k) => k == kind,
          _ => false,
        };

    void markInsert(int at) {
      if (itemInsert != (kind, at) || sectionInsert != null) {
        setState(() {
          itemInsert = (kind, at);
          sectionInsert = null;
        });
      }
    }

    final items = <Widget>[];
    for (var i = 0; i < count; i++) {
      final key = _targetKeys.putIfAbsent((kind, i), () => GlobalKey());
      items.add(DragTarget<_Drag>(
        onWillAcceptWithDetails: (d) => accepts(d.data),
        onMove: (d) {
          final box = key.currentContext?.findRenderObject() as RenderBox?;
          if (box == null) return;
          final x = box.globalToLocal(d.offset).dx;
          markInsert(x < box.size.width / 2 ? i : i + 1);
        },
        onLeave: (_) => clearMarkers(),
        onAcceptWithDetails: (d) {
          final at = itemInsert?.$2 ?? i;
          clearMarkers();
          dropItem(d.data, kind, at);
        },
        builder: (context, _, _) => Container(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: insertAt == i ? scheme.primary : Colors.transparent, width: 3),
              right: BorderSide(
                  color: insertAt == count && i == count - 1 ? scheme.primary : Colors.transparent, width: 3),
            ),
          ),
          child: _buildItem(context, s, kind, i, count > 1),
        ),
      ));
    }

    // Free space after the last item: drop there to add at the end.
    items.add(DragTarget<_Drag>(
      onWillAcceptWithDetails: (d) => accepts(d.data),
      onMove: (_) => markInsert(count),
      onLeave: (_) => clearMarkers(),
      onAcceptWithDetails: (d) {
        clearMarkers();
        dropItem(d.data, kind, count);
      },
      builder: (context, _, _) => const SizedBox(width: 48, height: bodyHeight),
    ));

    return ClipRect(
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        children: items,
      ),
    );
  }

  Widget _buildItem(BuildContext context, EditorSetup s, ToolbarItemKind kind, int index, bool removable) {
    final scheme = Theme.of(context).colorScheme;
    final key = _itemKeys.putIfAbsent((kind, index), () => GlobalKey());

    Widget visual() => switch (kind) {
          ToolbarItemKind.tool => SizedBox(width: 44, height: 44, child: ToolButton(toolIndex: index)),
          ToolbarItemKind.width => StrokeWidthDot(width: s.widths[index], size: 40),
          ToolbarItemKind.color => Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: s.colors[index],
                border: Border.all(color: scheme.onSurface.withValues(alpha: 0.3)),
              ),
            ),
        };

    final item = SizedBox(
      key: key,
      width: 52,
      height: bodyHeight,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          visual(),
          if (removable)
            Positioned(
              top: 4,
              right: 0,
              child: GestureDetector(
                onTap: () => change((s) => s.removeItem(kind, index)),
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(color: scheme.error, shape: BoxShape.circle),
                  child: Icon(Icons.close, size: 14, color: scheme.onError),
                ),
              ),
            ),
        ],
      ),
    );

    return LongPressDraggable<_Drag>(
      data: _ItemDrag(kind, index),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => startDrag(_ItemDrag(kind, index)),
      onDragEnd: (_) => endDrag(),
      feedback: Material(
        color: Colors.transparent,
        child: Transform.translate(
          offset: const Offset(-26, -40),
          child: Opacity(opacity: 0.85, child: SizedBox(width: 52, height: 52, child: Center(child: visual()))),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: item),
      child: GestureDetector(
        onTap: () => editItem(kind, index, key),
        child: item,
      ),
    );
  }

  // ---- palette ----

  /// The palette: one card per section with new items drawn like the real ones
  /// (plus a title), so it's clear which section each of them belongs to.
  Widget _buildPalette(BuildContext context, EditorSetup s, AppLocalizations l) {
    Widget toolVisual(Tool tool) => SizedBox(width: 44, height: 44, child: ToolButton.forTool(tool));

    final newColor = s.suggestedNewColor;
    final newWidth = s.suggestedNewWidth;
    final scheme = Theme.of(context).colorScheme;

    final tools = <(Widget, String, _Drag)>[
      (toolVisual(PenTool()), l.toolbar_pen, _NewItemDrag(ToolbarItemKind.tool, () => PenTool())),
      (toolVisual(EraserTool()), l.toolbar_eraser, _NewItemDrag(ToolbarItemKind.tool, () => EraserTool())),
      (toolVisual(SelectionTool()), l.toolbar_selection, _NewItemDrag(ToolbarItemKind.tool, () => SelectionTool())),
      (toolVisual(ShapeTool()), l.toolbar_shape, _NewItemDrag(ToolbarItemKind.tool, () => ShapeTool())),
      (toolVisual(LineTool()), l.toolbar_line, _NewItemDrag(ToolbarItemKind.tool, () => LineTool())),
      (toolVisual(TextTool()), l.toolbar_text, _NewItemDrag(ToolbarItemKind.tool, () => TextTool())),
      (toolVisual(LaserTool()), l.toolbar_laser, _NewItemDrag(ToolbarItemKind.tool, () => LaserTool())),
    ];
    final widths = <(Widget, String, _Drag)>[
      (StrokeWidthDot(width: newWidth, size: 40), l.toolbar_new_width, const _NewItemDrag(ToolbarItemKind.width)),
    ];
    final colors = <(Widget, String, _Drag)>[
      (
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: newColor,
            border: Border.all(color: scheme.onSurface.withValues(alpha: 0.3)),
          ),
        ),
        l.toolbar_new_color,
        const _NewItemDrag(ToolbarItemKind.color),
      ),
    ];
    final sections = <(Widget, String, _Drag)>[
      for (final type in s.hiddenSections)
        (
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.drag_indicator, size: 18, color: scheme.onSurface.withValues(alpha: 0.7)),
                const SizedBox(width: 4),
                Text(_sectionLabel(l, type), style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          _sectionLabel(l, type),
          _NewSectionDrag(type),
        ),
    ];

    return Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        _paletteCard(context, l.tools, tools),
        _paletteCard(context, l.widths, widths),
        _paletteCard(context, l.colors, colors),
        if (sections.isNotEmpty) _paletteCard(context, l.toolbar_hidden_sections, sections, showLabels: false),
      ],
    );
  }

  Widget _paletteCard(BuildContext context, String title, List<(Widget, String, _Drag)> entries,
      {bool showLabels = true}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.35), width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: scheme.primary.withValues(alpha: 0.12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (visual, label, data) in entries)
                    _paletteEntry(context, visual, showLabels ? label : null, data),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paletteEntry(BuildContext context, Widget visual, String? label, _Drag data) {
    final entry = InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => switch (data) {
        _NewItemDrag() => insertNew(data),
        _NewSectionDrag(type: final type) => change((s) => s.addSection(type)),
        _ => null,
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 44, child: Center(child: visual)),
            if (label != null) ...[
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 12)),
            ],
          ],
        ),
      ),
    );

    return Draggable<_Drag>(
      data: data,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => startDrag(data),
      onDragEnd: (_) => endDrag(),
      feedback: Material(
        color: Colors.transparent,
        child: Transform.translate(
          offset: const Offset(-26, -48),
          child: Opacity(opacity: 0.85, child: visual),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: entry),
      child: entry,
    );
  }

  Widget _feedbackChip(BuildContext context, IconData icon, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
      offset: const Offset(-24, -48),
      child: Material(
        elevation: 6,
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: scheme.onSurface),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(color: scheme.onSurface)),
            ],
          ),
        ),
      ),
    );
  }

  // ---- trash ----

  Widget _buildTrash(BuildContext context, AppLocalizations l) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<_Drag>(
      onWillAcceptWithDetails: (d) => canRemove(d.data),
      onMove: (_) => clearMarkers(),
      onAcceptWithDetails: (d) => remove(d.data),
      builder: (context, candidate, rejected) {
        final hot = candidate.isNotEmpty;
        final blocked = rejected.isNotEmpty;
        final color = hot ? scheme.error : scheme.onSurface.withValues(alpha: dragging ? 0.6 : 0.3);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 72,
          decoration: BoxDecoration(
            color: hot ? scheme.error.withValues(alpha: 0.12) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color, width: hot ? 2.5 : 1.5),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(blocked ? Icons.block : Icons.delete_outline, color: color),
              const SizedBox(width: 8),
              Text(l.toolbar_drop_remove, style: TextStyle(color: color)),
            ],
          ),
        );
      },
    );
  }
}
