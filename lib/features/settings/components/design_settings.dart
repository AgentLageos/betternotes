import 'package:frognotes/core/components/color_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/global_providers.dart';
import '../models/theme_presets.dart';

import '../../../l10n/app_localizations.dart';
import 'package:frognotes/core/utils/color_channels.dart';



class DesignSettings extends ConsumerStatefulWidget {
  const DesignSettings({super.key});

  @override
  ConsumerState<DesignSettings> createState() => _DesignSettingsState();
}

class _DesignSettingsState extends ConsumerState<DesignSettings> {
  bool showThemes = false;
  bool showAdvanced = false;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final activePreset = ref.read(settingsProvider.notifier).activePreset;

    final language = AppLocalizations.of(context)!;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(language.design, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),),
        const SizedBox(height: 20),
        SwitchListTile(
          title: Text(language.dark_mode),
          value: settings.darkMode,
          onChanged: (value) async {
            await ref.read(settingsProvider.notifier).setDarkMode(value);

            },
        ),

        SizedBox(height: 16),

        // 2️⃣ Akzentfarbe

        buildColorTile(
          context: context,
          label: language.accent_color,
          color: settings.primary,
          onColorPicked: (color) async {
            await ref.read(settingsProvider.notifier).setAccentColor(color);
            },
        ),

        const SizedBox(height: 16),

        ExpansionTile(
          title: Text(language.color_themes),
          initiallyExpanded: showThemes,
          onExpansionChanged: (expanded) {
            setState(() {
              showThemes = expanded;
            });
          },
          childrenPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          children: [
            for (final preset in themePresets)
              _ThemePresetTile(
                preset: preset,
                label: preset.label(language),
                selected: identical(preset, activePreset),
                onTap: () async {
                  await ref.read(settingsProvider.notifier).applyPreset(preset);
                },
              ),
          ],
        ),

        const SizedBox(height: 16),

        ExpansionTile(
          title: Text(language.advanced_color_settings),
          initiallyExpanded: showAdvanced,
          onExpansionChanged: (expanded) {
            setState(() {
              showAdvanced = expanded;
            });
          },
          children: [
            buildColorTile(
              context: context,
              label: language.primary_color,
              color: settings.primary,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setPrimaryColor(color);
              },
            ),
            buildColorTile(
              context: context,
              label: language.on_primary_color,
              color: settings.onPrimary,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setOnPrimaryColor(color);
              },
            ),
            buildColorTile(
              context: context,
              label: language.secondary_color,
              color: settings.secondary,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setSecondaryColor(color);
              },
            ),
            buildColorTile(
              context: context,
              label: language.on_secondary_color,
              color: settings.onSecondary,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setOnSecondaryColor(color);
              },
            ),
            buildColorTile(
              context: context,
              label: language.surface_color,
              color: settings.surface,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setSurfaceColor(color);
              },
            ),
            buildColorTile(
              context: context,
              label: language.on_surface_color,
              color: settings.onSurface,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setOnSurfaceColor(color);
              },
            ),
            buildColorTile(
              context: context,
              label: language.error_color,
              color: settings.error,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setErrorColor(color);
              },
            ),
            buildColorTile(
              context: context,
              label: language.on_error_color,
              color: settings.onError,
              onColorPicked: (color) async {
                await ref.read(settingsProvider.notifier).setOnErrorColor(color);
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget buildColorTile({
    required BuildContext context,
    required String label,
    required Color color,
    required ValueChanged<Color> onColorPicked,
  }) {
    return ListTile(
      title: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurface),),
      trailing: CircleAvatar(
        backgroundColor: color,
        radius: 16,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.grey.shade500, width: 2),
          ),
        ),
      ),
      onTap: () async {
        final picked = await pickColor(context, color);
        if (picked != null) onColorPicked(picked);
      },
    );
  }

  Future<Color?> pickRGBColor(BuildContext context, Color current) async {
    int r = current.red8;
    int g = current.green8;
    int b = current.blue8;
    int a = current.alpha8;

    return showDialog<Color>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(AppLocalizations.of(context)!.select_color),
          content: StatefulBuilder(
            builder: (context, setStateDialog) {
              Color preview = Color.fromARGB(a, r, g, b);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: preview,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.grey.shade500, width: 2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // R Slider
                  buildSlider("R", r, Colors.red, (val) => setStateDialog(() => r = val.toInt())),
                  // G Slider
                  buildSlider("G", g, Colors.green, (val) => setStateDialog(() => g = val.toInt())),
                  // B Slider
                  buildSlider("B", b, Colors.blue, (val) => setStateDialog(() => b = val.toInt())),
                  // Alpha Slider
                  buildSlider("A", a, Colors.grey, (val) => setStateDialog(() => a = val.toInt())),
                ],
              );
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(AppLocalizations.of(context)!.cancel)),
            TextButton(onPressed: () => Navigator.of(context).pop(Color.fromARGB(a, r, g, b)), child: Text(AppLocalizations.of(context)!.ok)),
          ],
        );
      },
    );
  }

  Widget buildSlider(String label, int value, Color activeColor, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(width: 20, child: Text(label)),
        Expanded(
          child: Slider(
            min: 0,
            max: 255,
            value: value.toDouble(),
            activeColor: activeColor,
            onChanged: onChanged,
          ),
        ),
        SizedBox(width: 35, child: Text(value.toString())),
      ],
    );
  }
}

Future<Color?> pickRGBColor(BuildContext context, Color current, String message) async {
  int r = current.red8;
  int g = current.green8;
  int b = current.blue8;
  int a = current.alpha8;

  return showDialog<Color>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: Text(AppLocalizations.of(context)!.select_color),
        content: StatefulBuilder(
          builder: (context, setDialogState) {
            Color preview = Color.fromARGB(a, r, g, b);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Live Vorschau
                CircleAvatar(
                  backgroundColor: preview,
                  radius: 30,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.grey.shade500, width: 2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // R Slider
                Row(
                  children: [
                    const Text("R"),
                    Expanded(
                      child: Slider(
                        min: 0,
                        max: 255,
                        value: r.toDouble(),
                        activeColor: Colors.red,
                        onChanged: (val) {
                          setDialogState(() => r = val.toInt());
                        },
                      ),
                    ),
                    Text(r.toString()),
                  ],
                ),
                // G Slider
                Row(
                  children: [
                    const Text("G"),
                    Expanded(
                      child: Slider(
                        min: 0,
                        max: 255,
                        value: g.toDouble(),
                        activeColor: Colors.green,
                        onChanged: (val) {
                          setDialogState(() => g = val.toInt());
                        },
                      ),
                    ),
                    Text(g.toString()),
                  ],
                ),
                // B Slider
                Row(
                  children: [
                    const Text("B"),
                    Expanded(
                      child: Slider(
                        min: 0,
                        max: 255,
                        value: b.toDouble(),
                        activeColor: Colors.blue,
                        onChanged: (val) {
                          setDialogState(() => b = val.toInt());
                        },
                      ),
                    ),
                    Text(b.toString()),
                  ],
                ),
                // Optional: Alpha Slider
                Row(
                  children: [
                    const Text("A"),
                    Expanded(
                      child: Slider(
                        min: 0,
                        max: 255,
                        value: a.toDouble(),
                        onChanged: (val) {
                          setDialogState(() => a = val.toInt());
                        },
                      ),
                    ),
                    Text(a.toString()),
                  ],
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(null),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(Color.fromARGB(a, r, g, b)),
            child: Text(AppLocalizations.of(context)!.ok),
          ),
        ],
      );
    },
  );
}


/// One row in the theme list, painted in the theme's own colors.
class _ThemePresetTile extends StatelessWidget {
  const _ThemePresetTile({
    required this.preset,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final ThemePreset preset;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final outline = preset.onSurface.withValues(alpha: 0.25);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: preset.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? preset.primary : outline,
            width: selected ? 2.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              // Primary-colored strip, like the app's top bar.
              Container(width: 10, height: 52, color: preset.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: preset.onSurface,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
              _dot(preset.primary, outline),
              const SizedBox(width: 6),
              _dot(preset.secondary, outline),
              const SizedBox(width: 12),
              SizedBox(
                width: 28,
                child: selected
                    ? Icon(Icons.check_circle, color: preset.primary, size: 22)
                    : null,
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color, Color outline) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: outline, width: 1),
        ),
      );
}
