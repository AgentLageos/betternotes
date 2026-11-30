import 'package:flutter/material.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/color_selector_bar.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/width_selector_bar.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/tool_selector_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import '../../models/page/editor_setup.dart';


final buttonColor = Colors.greenAccent;



class EditorTopBarPanel extends ConsumerWidget implements PreferredSizeWidget {



  const EditorTopBarPanel({super.key, this.docID});

  /// The document shown in the editor; null for the preview in the settings.
  final int? docID;

  final height3 = 30.0;      //height of the lower container

  final editorIndex = 0;




  @override
  Widget build(BuildContext context, WidgetRef ref) {


    final double spacing = (MediaQuery.of(context).size.width)/80;

    final editorSetup = ref.watch(
      editorSetupProvider.select((list) => list[editorIndex]),
    );
    return Container(
            height: height3,
            color: Theme.of(context).colorScheme.surface,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                SizedBox(width: spacing),

                ...List.generate(editorSetup.selectorPools.length * 2 - 1, (index) {
                  if (index.isOdd) {
                    // separator  between spaces
                    return Text('  |  ', style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 20), );
                  }

                  final poolIndex = index ~/ 2;
                  final poolType = editorSetup.selectorPools[poolIndex];

                  return Expanded(
                    flex: _flexForPool(poolType, editorSetup),
                    child: _EdgeFade(
                      child: buildSelectorPool(
                        poolType: poolType,
                        setup: editorSetup,
                        height: height3,
                        backgroundColor: Theme.of(context).colorScheme.surface,
                        ref: ref,
                      ),
                    ),
                  );
                }),

                SizedBox(width: spacing),
              ],
            ),
          );
  }



  int _flexForPool(int poolType, EditorSetup setup) {

    switch (poolType) {
      case 0: return (setup.spaces[0]*1000).toInt();
      case 1: return (setup.spaces[1]*1000).toInt();
      case 2: return (setup.spaces[2]*1000).toInt();
      case 3: return (setup.spaces[3]*1000).toInt();
      default: return 1;
    }
  }

  Widget buildSelectorPool({
    required int poolType,
    required EditorSetup setup,
    required double height,
    required Color backgroundColor,
    required WidgetRef ref,
  }) {
    switch (poolType) {
      case 0: // tools
        return ToolSelectorBar(
          height: height,
          backgroundColor: backgroundColor,
        );
      case 1: // widths
        return StrokeWidthSelectorBar(
          height: height,
          onStrokeWidthSelected: (width) {
          },
        );
      case 2: // colors
        return ColorSelectorBar(
          height: height,
          backgroundColor: backgroundColor,
          onColorSelected: (color) {
          },
        );
      case 3: // undo/redo
        return ListView(

          scrollDirection: Axis.horizontal,
          children: [
            UndoButton(
              onPressed: () {if (docID != null) ref.read(documentProvider(docID!).notifier).undo();},
          ),
          const SizedBox(width: 5),
          RedoButton(
            onPressed: () {
              if (docID != null) ref.read(documentProvider(docID!).notifier).redo();
            },
          ),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }


  @override
  Size get preferredSize => Size.fromHeight(height3);



}



































class ColoredCircleButton extends StatelessWidget {   //widget for displaying colored button for color picker
  final Color color;
  final VoidCallback? onPressed;
  final String snackBarText;

  const ColoredCircleButton({
    super.key,
    required this.color,
    this.onPressed,
    this.snackBarText = '',
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed ??
              () {
            if (snackBarText.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(snackBarText)),
              );
            }
          },
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 20),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const CircleBorder(),
      ),
      child: Icon(
        Icons.circle,
        color: color,
      ),
    );
  }





}

class PenButton extends StatelessWidget {   //widget for displaying colored button for color picker

  final VoidCallback? onPressed;
  final String snackBarText;

  const PenButton({
    super.key,
    this.onPressed,
    this.snackBarText = '',
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed ??
              () {
            if (snackBarText.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(snackBarText)),
              );
            }
          },
      style: ElevatedButton.styleFrom(
        backgroundColor: buttonColor,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 20),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const CircleBorder(),
      ),
      child: Icon(
        Icons.edit,
        color: Colors.black,
      ),
    );
  }
}

class UndoButton extends StatelessWidget {   //widget for displaying colored button for color picker
  final VoidCallback? onPressed;
  final String snackBarText;



  const UndoButton({
    super.key,
    this.onPressed,
    this.snackBarText = '',
  });

  @override
  Widget build(BuildContext context) {

    return ElevatedButton(
      onPressed: onPressed ??
              () {
            if (snackBarText.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(snackBarText)),
              );
            }
          },
      style: ElevatedButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 20),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const CircleBorder(),
      ),
      child: Icon(
        Icons.undo,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

class RedoButton extends StatelessWidget {   //widget for displaying colored button for color picker
  final VoidCallback? onPressed;
  final String snackBarText;

  const RedoButton({
    super.key,
    this.onPressed,
    this.snackBarText = '',
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed ??
              () {
            if (snackBarText.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(snackBarText)),
              );
            }
          },
      style: ElevatedButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 20),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const CircleBorder(),
      ),
      child: Icon(
        Icons.redo,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}


/// Fades out the edges of a horizontally scrolling section where more content
/// is hidden (right edge while it can scroll further, left edge once scrolled),
/// instead of cutting the buttons off hard.
class _EdgeFade extends StatefulWidget {
  const _EdgeFade({required this.child});

  final Widget child;

  @override
  State<_EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<_EdgeFade> {
  static const double fadeWidth = 28;

  bool fadeStart = false;
  bool fadeEnd = false;

  bool _update(ScrollMetrics m) {
    if (m.axis != Axis.horizontal) return false;
    final start = m.pixels > m.minScrollExtent + 0.5;
    final end = m.pixels < m.maxScrollExtent - 0.5;
    if (start != fadeStart || end != fadeEnd) {
      setState(() {
        fadeStart = start;
        fadeEnd = end;
      });
    }
    return false;     // let the notification keep bubbling
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _update(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _update(n.metrics),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final w = bounds.width;
            final f = w <= 0 ? 0.0 : (fadeWidth / w).clamp(0.0, 0.5);
            return LinearGradient(
              colors: [
                fadeStart ? Colors.transparent : Colors.black,
                Colors.black,
                Colors.black,
                fadeEnd ? Colors.transparent : Colors.black,
              ],
              stops: [0, f, 1 - f, 1],
            ).createShader(bounds);
          },
          child: widget.child,
        ),
      ),
    );
  }
}
