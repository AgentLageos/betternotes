import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en')
  ];

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @apply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// No description provided for @title.
  ///
  /// In en, this message translates to:
  /// **'File Manager'**
  String get title;

  /// No description provided for @hello.
  ///
  /// In en, this message translates to:
  /// **'Hello'**
  String get hello;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @general.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get general;

  /// No description provided for @design.
  ///
  /// In en, this message translates to:
  /// **'Design'**
  String get design;

  /// No description provided for @danger_zone.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get danger_zone;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @dark_mode.
  ///
  /// In en, this message translates to:
  /// **'Dark Mode'**
  String get dark_mode;

  /// No description provided for @accent_color.
  ///
  /// In en, this message translates to:
  /// **'Accent Color'**
  String get accent_color;

  /// No description provided for @advanced_color_settings.
  ///
  /// In en, this message translates to:
  /// **'Advanced Color Settings'**
  String get advanced_color_settings;

  /// No description provided for @primary_color.
  ///
  /// In en, this message translates to:
  /// **'Primary Color'**
  String get primary_color;

  /// No description provided for @on_primary_color.
  ///
  /// In en, this message translates to:
  /// **'On Top Primary Color'**
  String get on_primary_color;

  /// No description provided for @primary_color_containers.
  ///
  /// In en, this message translates to:
  /// **'Primary Color Containers'**
  String get primary_color_containers;

  /// No description provided for @on_primary_color_containers.
  ///
  /// In en, this message translates to:
  /// **'On Top Primary Color Containers'**
  String get on_primary_color_containers;

  /// No description provided for @secondary_color.
  ///
  /// In en, this message translates to:
  /// **'Secondary Color'**
  String get secondary_color;

  /// No description provided for @on_secondary_color.
  ///
  /// In en, this message translates to:
  /// **'On Top Secondary Color'**
  String get on_secondary_color;

  /// No description provided for @surface_color.
  ///
  /// In en, this message translates to:
  /// **'Surface Color'**
  String get surface_color;

  /// No description provided for @on_surface_color.
  ///
  /// In en, this message translates to:
  /// **'On Top Surface Color'**
  String get on_surface_color;

  /// No description provided for @error_color.
  ///
  /// In en, this message translates to:
  /// **'Error Color'**
  String get error_color;

  /// No description provided for @on_error_color.
  ///
  /// In en, this message translates to:
  /// **'on_error_color'**
  String get on_error_color;

  /// No description provided for @changing_accent_color.
  ///
  /// In en, this message translates to:
  /// **'Changing the Accent Color will overwrite Advanced Color Settings'**
  String get changing_accent_color;

  /// No description provided for @color_themes.
  ///
  /// In en, this message translates to:
  /// **'Color Themes'**
  String get color_themes;

  /// No description provided for @enter_matrix.
  ///
  /// In en, this message translates to:
  /// **'Enter Matrix'**
  String get enter_matrix;

  /// No description provided for @relaxing_blue.
  ///
  /// In en, this message translates to:
  /// **'Relaxing Blue'**
  String get relaxing_blue;

  /// No description provided for @retrowave.
  ///
  /// In en, this message translates to:
  /// **'Retrowave'**
  String get retrowave;

  /// No description provided for @theme_classic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get theme_classic;

  /// No description provided for @theme_frog_green.
  ///
  /// In en, this message translates to:
  /// **'Frog Green'**
  String get theme_frog_green;

  /// No description provided for @theme_paper.
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get theme_paper;

  /// No description provided for @theme_lavender.
  ///
  /// In en, this message translates to:
  /// **'Lavender'**
  String get theme_lavender;

  /// No description provided for @theme_solarized_light.
  ///
  /// In en, this message translates to:
  /// **'Solarized Light'**
  String get theme_solarized_light;

  /// No description provided for @theme_nord.
  ///
  /// In en, this message translates to:
  /// **'Nord'**
  String get theme_nord;

  /// No description provided for @theme_solarized_dark.
  ///
  /// In en, this message translates to:
  /// **'Solarized Dark'**
  String get theme_solarized_dark;

  /// No description provided for @theme_midnight.
  ///
  /// In en, this message translates to:
  /// **'Midnight'**
  String get theme_midnight;

  /// No description provided for @theme_dracula.
  ///
  /// In en, this message translates to:
  /// **'Dracula'**
  String get theme_dracula;

  /// No description provided for @theme_high_contrast.
  ///
  /// In en, this message translates to:
  /// **'High Contrast'**
  String get theme_high_contrast;

  /// No description provided for @excellence.
  ///
  /// In en, this message translates to:
  /// **'Excellence'**
  String get excellence;

  /// No description provided for @kernel.
  ///
  /// In en, this message translates to:
  /// **'Kernel'**
  String get kernel;

  /// No description provided for @editor.
  ///
  /// In en, this message translates to:
  /// **'Editor'**
  String get editor;

  /// No description provided for @customize_tools.
  ///
  /// In en, this message translates to:
  /// **'Customize Tools'**
  String get customize_tools;

  /// No description provided for @number_of_widths.
  ///
  /// In en, this message translates to:
  /// **'Number of Penwidths'**
  String get number_of_widths;

  /// No description provided for @number_of_colors.
  ///
  /// In en, this message translates to:
  /// **'Number of Colors'**
  String get number_of_colors;

  /// No description provided for @tools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get tools;

  /// No description provided for @widths.
  ///
  /// In en, this message translates to:
  /// **'Widths'**
  String get widths;

  /// No description provided for @colors.
  ///
  /// In en, this message translates to:
  /// **'Colors'**
  String get colors;

  /// No description provided for @undo_redo.
  ///
  /// In en, this message translates to:
  /// **'Undo/Redo'**
  String get undo_redo;

  /// No description provided for @toolbar_customize.
  ///
  /// In en, this message translates to:
  /// **'Customize toolbar'**
  String get toolbar_customize;

  /// No description provided for @toolbar_hint.
  ///
  /// In en, this message translates to:
  /// **'Drag a section by its handle to move it, drag the bar between two sections to resize them. Long-press an item to move it, tap it to edit it.'**
  String get toolbar_hint;

  /// No description provided for @toolbar_add_hint.
  ///
  /// In en, this message translates to:
  /// **'Add: drag into the toolbar, or tap to add at the end'**
  String get toolbar_add_hint;

  /// No description provided for @toolbar_drop_remove.
  ///
  /// In en, this message translates to:
  /// **'Drop here to remove'**
  String get toolbar_drop_remove;

  /// No description provided for @toolbar_reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get toolbar_reset;

  /// No description provided for @toolbar_reset_confirm.
  ///
  /// In en, this message translates to:
  /// **'Reset the toolbar to its default layout? Tools, widths and colors are reset too.'**
  String get toolbar_reset_confirm;

  /// No description provided for @toolbar_pen.
  ///
  /// In en, this message translates to:
  /// **'Pen'**
  String get toolbar_pen;

  /// No description provided for @toolbar_eraser.
  ///
  /// In en, this message translates to:
  /// **'Eraser'**
  String get toolbar_eraser;

  /// No description provided for @toolbar_selection.
  ///
  /// In en, this message translates to:
  /// **'Selection'**
  String get toolbar_selection;

  /// No description provided for @toolbar_shape.
  ///
  /// In en, this message translates to:
  /// **'Shape'**
  String get toolbar_shape;

  /// No description provided for @toolbar_line.
  ///
  /// In en, this message translates to:
  /// **'Line'**
  String get toolbar_line;

  /// No description provided for @toolbar_laser.
  ///
  /// In en, this message translates to:
  /// **'Laser'**
  String get toolbar_laser;

  /// No description provided for @toolbar_text.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get toolbar_text;

  /// No description provided for @toolbar_new_width.
  ///
  /// In en, this message translates to:
  /// **'Width'**
  String get toolbar_new_width;

  /// No description provided for @toolbar_new_color.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get toolbar_new_color;

  /// No description provided for @toolbar_hidden_sections.
  ///
  /// In en, this message translates to:
  /// **'Hidden sections'**
  String get toolbar_hidden_sections;

  /// No description provided for @document.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get document;

  /// No description provided for @default_page_setup.
  ///
  /// In en, this message translates to:
  /// **'Default Page Setup'**
  String get default_page_setup;

  /// No description provided for @page_height.
  ///
  /// In en, this message translates to:
  /// **'Page Height'**
  String get page_height;

  /// No description provided for @page_width.
  ///
  /// In en, this message translates to:
  /// **'Page Width'**
  String get page_width;

  /// No description provided for @page_size_presets.
  ///
  /// In en, this message translates to:
  /// **'Page Size Presets'**
  String get page_size_presets;

  /// No description provided for @portrait.
  ///
  /// In en, this message translates to:
  /// **'Portrait'**
  String get portrait;

  /// No description provided for @landscape.
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get landscape;

  /// No description provided for @page_color.
  ///
  /// In en, this message translates to:
  /// **'Page Color'**
  String get page_color;

  /// No description provided for @vertical_space.
  ///
  /// In en, this message translates to:
  /// **'Vertical Spaces'**
  String get vertical_space;

  /// No description provided for @horizontal_space.
  ///
  /// In en, this message translates to:
  /// **'Horizontal Spaces'**
  String get horizontal_space;

  /// No description provided for @background_lines_width.
  ///
  /// In en, this message translates to:
  /// **'Background Lines Width'**
  String get background_lines_width;

  /// No description provided for @background_lines_color.
  ///
  /// In en, this message translates to:
  /// **'Background Lines Color'**
  String get background_lines_color;

  /// No description provided for @debug_mode.
  ///
  /// In en, this message translates to:
  /// **'Debug Mode'**
  String get debug_mode;

  /// No description provided for @renderer.
  ///
  /// In en, this message translates to:
  /// **'Renderer'**
  String get renderer;

  /// No description provided for @renderer_mesh.
  ///
  /// In en, this message translates to:
  /// **'Mesh'**
  String get renderer_mesh;

  /// No description provided for @renderer_classic.
  ///
  /// In en, this message translates to:
  /// **'Classic (fallback)'**
  String get renderer_classic;

  /// No description provided for @renderer_hint.
  ///
  /// In en, this message translates to:
  /// **'Applies to documents opened afterwards. Classic is the older renderer, kept in case the mesh renderer misbehaves on a device.'**
  String get renderer_hint;

  /// No description provided for @coarse_overview.
  ///
  /// In en, this message translates to:
  /// **'Coarser overview levels'**
  String get coarse_overview;

  /// No description provided for @coarse_overview_hint.
  ///
  /// In en, this message translates to:
  /// **'Mesh renderer: fewer vertices when zoomed far out; small loops look angular'**
  String get coarse_overview_hint;

  /// No description provided for @manage_app_permissions.
  ///
  /// In en, this message translates to:
  /// **'Manage App Permissions'**
  String get manage_app_permissions;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @app_version.
  ///
  /// In en, this message translates to:
  /// **'App Version'**
  String get app_version;

  /// No description provided for @build_number.
  ///
  /// In en, this message translates to:
  /// **'Build Number'**
  String get build_number;

  /// No description provided for @developed_by.
  ///
  /// In en, this message translates to:
  /// **'Developed by'**
  String get developed_by;

  /// No description provided for @open_source_licenses.
  ///
  /// In en, this message translates to:
  /// **'Open Source Licenses'**
  String get open_source_licenses;

  /// No description provided for @view_licenses_of_used_libraries.
  ///
  /// In en, this message translates to:
  /// **'View licenses of used libraries'**
  String get view_licenses_of_used_libraries;

  /// No description provided for @new_directory.
  ///
  /// In en, this message translates to:
  /// **'New Directory'**
  String get new_directory;

  /// No description provided for @create_new_directory.
  ///
  /// In en, this message translates to:
  /// **'Create New Directory'**
  String get create_new_directory;

  /// No description provided for @directory_name.
  ///
  /// In en, this message translates to:
  /// **'Directory Name'**
  String get directory_name;

  /// No description provided for @new_document.
  ///
  /// In en, this message translates to:
  /// **'New Document'**
  String get new_document;

  /// No description provided for @create_new_document.
  ///
  /// In en, this message translates to:
  /// **'Create New Document'**
  String get create_new_document;

  /// No description provided for @document_name.
  ///
  /// In en, this message translates to:
  /// **'Document Name'**
  String get document_name;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @name_cannot_be_empty.
  ///
  /// In en, this message translates to:
  /// **'Name cannot be empty.'**
  String get name_cannot_be_empty;

  /// No description provided for @already_exists.
  ///
  /// In en, this message translates to:
  /// **'already exists.'**
  String get already_exists;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @import_image.
  ///
  /// In en, this message translates to:
  /// **'Import Image'**
  String get import_image;

  /// No description provided for @adjust_eraser_width.
  ///
  /// In en, this message translates to:
  /// **'Adjust Eraser Width:'**
  String get adjust_eraser_width;

  /// No description provided for @current.
  ///
  /// In en, this message translates to:
  /// **'Current: '**
  String get current;

  /// No description provided for @erase_with_finger.
  ///
  /// In en, this message translates to:
  /// **'Erase with Finger'**
  String get erase_with_finger;

  /// No description provided for @selection_shape.
  ///
  /// In en, this message translates to:
  /// **'Selection Shape'**
  String get selection_shape;

  /// No description provided for @lasso.
  ///
  /// In en, this message translates to:
  /// **'Lasso'**
  String get lasso;

  /// No description provided for @rectangle.
  ///
  /// In en, this message translates to:
  /// **'Rectangle'**
  String get rectangle;

  /// No description provided for @selection_rule.
  ///
  /// In en, this message translates to:
  /// **'Selection Rule'**
  String get selection_rule;

  /// No description provided for @select_on_touch.
  ///
  /// In en, this message translates to:
  /// **'Select on touch'**
  String get select_on_touch;

  /// No description provided for @will_select_touching.
  ///
  /// In en, this message translates to:
  /// **'When activated selects everything that touches the selected area.'**
  String get will_select_touching;

  /// No description provided for @select_with_finger.
  ///
  /// In en, this message translates to:
  /// **'Select with Finger'**
  String get select_with_finger;

  /// No description provided for @pen_type.
  ///
  /// In en, this message translates to:
  /// **'Pen Type'**
  String get pen_type;

  /// No description provided for @normal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get normal;

  /// No description provided for @fountain_pen.
  ///
  /// In en, this message translates to:
  /// **'Fountain Pen'**
  String get fountain_pen;

  /// No description provided for @pencil.
  ///
  /// In en, this message translates to:
  /// **'Pencil'**
  String get pencil;

  /// No description provided for @marker.
  ///
  /// In en, this message translates to:
  /// **'Marker'**
  String get marker;

  /// No description provided for @draw_straight_lines.
  ///
  /// In en, this message translates to:
  /// **'Draw Straight Lines'**
  String get draw_straight_lines;

  /// No description provided for @disabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get disabled;

  /// No description provided for @auto_detect.
  ///
  /// In en, this message translates to:
  /// **'Auto-Detect'**
  String get auto_detect;

  /// No description provided for @hold_for_line.
  ///
  /// In en, this message translates to:
  /// **'Hold for Line'**
  String get hold_for_line;

  /// No description provided for @align_xy.
  ///
  /// In en, this message translates to:
  /// **'Align XY'**
  String get align_xy;

  /// No description provided for @lines_will_tend_to.
  ///
  /// In en, this message translates to:
  /// **'Lines will tend to run parallel to XY'**
  String get lines_will_tend_to;

  /// No description provided for @shape_recognition.
  ///
  /// In en, this message translates to:
  /// **'Shape Recognition'**
  String get shape_recognition;

  /// No description provided for @shape_recognition_hint.
  ///
  /// In en, this message translates to:
  /// **'Hold the pen still at the end of a stroke to turn lines, rectangles, triangles and circles into clean shapes'**
  String get shape_recognition_hint;

  /// No description provided for @scratch_to_erase.
  ///
  /// In en, this message translates to:
  /// **'Scratch to Erase'**
  String get scratch_to_erase;

  /// No description provided for @scratch_to_erase_hint.
  ///
  /// In en, this message translates to:
  /// **'Scribble back and forth over strokes to erase them'**
  String get scratch_to_erase_hint;

  /// No description provided for @return_to_previous_tool.
  ///
  /// In en, this message translates to:
  /// **'Back to Previous Tool'**
  String get return_to_previous_tool;

  /// No description provided for @return_after_erasing_hint.
  ///
  /// In en, this message translates to:
  /// **'After erasing, the tool used before is selected again'**
  String get return_after_erasing_hint;

  /// No description provided for @return_after_selection_hint.
  ///
  /// In en, this message translates to:
  /// **'When the selection ends, the tool used before is selected again'**
  String get return_after_selection_hint;

  /// No description provided for @input.
  ///
  /// In en, this message translates to:
  /// **'Input'**
  String get input;

  /// No description provided for @draw_with_finger.
  ///
  /// In en, this message translates to:
  /// **'Draw with Finger'**
  String get draw_with_finger;

  /// No description provided for @shape.
  ///
  /// In en, this message translates to:
  /// **'Shape'**
  String get shape;

  /// No description provided for @line.
  ///
  /// In en, this message translates to:
  /// **'Line'**
  String get line;

  /// No description provided for @arrow.
  ///
  /// In en, this message translates to:
  /// **'Arrow'**
  String get arrow;

  /// No description provided for @sine.
  ///
  /// In en, this message translates to:
  /// **'Sine wave'**
  String get sine;

  /// No description provided for @zigzag.
  ///
  /// In en, this message translates to:
  /// **'Zigzag'**
  String get zigzag;

  /// No description provided for @grid_size.
  ///
  /// In en, this message translates to:
  /// **'Grid size'**
  String get grid_size;

  /// No description provided for @line_style.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get line_style;

  /// No description provided for @solid.
  ///
  /// In en, this message translates to:
  /// **'Solid'**
  String get solid;

  /// No description provided for @dashed.
  ///
  /// In en, this message translates to:
  /// **'Dashed'**
  String get dashed;

  /// No description provided for @dotted.
  ///
  /// In en, this message translates to:
  /// **'Dotted'**
  String get dotted;

  /// No description provided for @rect.
  ///
  /// In en, this message translates to:
  /// **'Rectangle'**
  String get rect;

  /// No description provided for @circle.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get circle;

  /// No description provided for @triangle.
  ///
  /// In en, this message translates to:
  /// **'Triangle'**
  String get triangle;

  /// No description provided for @pentagon.
  ///
  /// In en, this message translates to:
  /// **'Pentagon'**
  String get pentagon;

  /// No description provided for @hexagon.
  ///
  /// In en, this message translates to:
  /// **'Hexagon'**
  String get hexagon;

  /// No description provided for @octagon.
  ///
  /// In en, this message translates to:
  /// **'Octagon'**
  String get octagon;

  /// No description provided for @shape_origin.
  ///
  /// In en, this message translates to:
  /// **'Shape Origin'**
  String get shape_origin;

  /// No description provided for @corner.
  ///
  /// In en, this message translates to:
  /// **'Corner'**
  String get corner;

  /// No description provided for @center.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get center;

  /// No description provided for @snap_to_grid.
  ///
  /// In en, this message translates to:
  /// **'Snap to Grid'**
  String get snap_to_grid;

  /// No description provided for @text_font_size.
  ///
  /// In en, this message translates to:
  /// **'Font size'**
  String get text_font_size;

  /// No description provided for @laser_width.
  ///
  /// In en, this message translates to:
  /// **'Laser Width'**
  String get laser_width;

  /// No description provided for @leave_trail.
  ///
  /// In en, this message translates to:
  /// **'Leave Trail'**
  String get leave_trail;

  /// No description provided for @fade_out_duration.
  ///
  /// In en, this message translates to:
  /// **'Fade Out Duration'**
  String get fade_out_duration;

  /// No description provided for @fade_out.
  ///
  /// In en, this message translates to:
  /// **'Fade Out'**
  String get fade_out;

  /// No description provided for @laser_color.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get laser_color;

  /// No description provided for @laser_end.
  ///
  /// In en, this message translates to:
  /// **'After drawing'**
  String get laser_end;

  /// No description provided for @laser_end_fade.
  ///
  /// In en, this message translates to:
  /// **'Fade out'**
  String get laser_end_fade;

  /// No description provided for @laser_end_trail.
  ///
  /// In en, this message translates to:
  /// **'Trail'**
  String get laser_end_trail;

  /// No description provided for @laser_end_instant.
  ///
  /// In en, this message translates to:
  /// **'Disappear'**
  String get laser_end_instant;

  /// No description provided for @laser_trail_duration.
  ///
  /// In en, this message translates to:
  /// **'Trail Duration'**
  String get laser_trail_duration;

  /// No description provided for @eraser_mode.
  ///
  /// In en, this message translates to:
  /// **'Erase'**
  String get eraser_mode;

  /// No description provided for @eraser_whole_stroke.
  ///
  /// In en, this message translates to:
  /// **'Whole stroke'**
  String get eraser_whole_stroke;

  /// No description provided for @eraser_partial.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get eraser_partial;

  /// No description provided for @selection_highlight.
  ///
  /// In en, this message translates to:
  /// **'Highlight selected strokes'**
  String get selection_highlight;

  /// No description provided for @selection_highlight_hint.
  ///
  /// In en, this message translates to:
  /// **'Draws a border in the selection colour around each selected stroke'**
  String get selection_highlight_hint;

  /// No description provided for @selection_area_color.
  ///
  /// In en, this message translates to:
  /// **'Area color'**
  String get selection_area_color;

  /// No description provided for @selection_control_color.
  ///
  /// In en, this message translates to:
  /// **'Controls color'**
  String get selection_control_color;

  /// No description provided for @adjust_stroke_width.
  ///
  /// In en, this message translates to:
  /// **'Adjust Stroke Width'**
  String get adjust_stroke_width;

  /// No description provided for @stroke_width.
  ///
  /// In en, this message translates to:
  /// **'Stroke Width'**
  String get stroke_width;

  /// No description provided for @select_color.
  ///
  /// In en, this message translates to:
  /// **'Select Color'**
  String get select_color;

  /// No description provided for @gallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get gallery;

  /// No description provided for @camera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get camera;

  /// No description provided for @page_setup.
  ///
  /// In en, this message translates to:
  /// **'Page Setup'**
  String get page_setup;

  /// No description provided for @page_size.
  ///
  /// In en, this message translates to:
  /// **'Page Size'**
  String get page_size;

  /// No description provided for @height.
  ///
  /// In en, this message translates to:
  /// **'Height'**
  String get height;

  /// No description provided for @width.
  ///
  /// In en, this message translates to:
  /// **'Width'**
  String get width;

  /// No description provided for @background.
  ///
  /// In en, this message translates to:
  /// **'Background'**
  String get background;

  /// No description provided for @background_color.
  ///
  /// In en, this message translates to:
  /// **'Background Color'**
  String get background_color;

  /// No description provided for @set_new_color.
  ///
  /// In en, this message translates to:
  /// **'Set New Color'**
  String get set_new_color;

  /// No description provided for @apply_to_all_pages.
  ///
  /// In en, this message translates to:
  /// **'Apply to all Pages'**
  String get apply_to_all_pages;

  /// No description provided for @old.
  ///
  /// In en, this message translates to:
  /// **'Old'**
  String get old;

  /// No description provided for @new_.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get new_;

  /// No description provided for @palette.
  ///
  /// In en, this message translates to:
  /// **'Palette'**
  String get palette;

  /// No description provided for @rgba.
  ///
  /// In en, this message translates to:
  /// **'RGBA'**
  String get rgba;

  /// No description provided for @wheel.
  ///
  /// In en, this message translates to:
  /// **'Wheel'**
  String get wheel;

  /// No description provided for @hex_code.
  ///
  /// In en, this message translates to:
  /// **'Hex Code'**
  String get hex_code;

  /// No description provided for @selected.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get selected;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @move.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get move;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @new_name.
  ///
  /// In en, this message translates to:
  /// **'New Name'**
  String get new_name;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @elements.
  ///
  /// In en, this message translates to:
  /// **'Elements'**
  String get elements;

  /// No description provided for @coming_soon.
  ///
  /// In en, this message translates to:
  /// **'COMING SOON'**
  String get coming_soon;

  /// No description provided for @import_pdf_title.
  ///
  /// In en, this message translates to:
  /// **'Import PDF?'**
  String get import_pdf_title;

  /// No description provided for @import_pdf_question.
  ///
  /// In en, this message translates to:
  /// **'Do you want to import this PDF file?'**
  String get import_pdf_question;

  /// No description provided for @import_action.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get import_action;

  /// No description provided for @import_failed.
  ///
  /// In en, this message translates to:
  /// **'Import failed'**
  String get import_failed;

  /// No description provided for @import_pdf_failed.
  ///
  /// In en, this message translates to:
  /// **'The PDF could not be imported.\n\n{error}'**
  String import_pdf_failed(String error);

  /// No description provided for @pdf_importing.
  ///
  /// In en, this message translates to:
  /// **'Importing {name}… Keep the app open.'**
  String pdf_importing(String name);

  /// No description provided for @pdf_password_needed.
  ///
  /// In en, this message translates to:
  /// **'{name} is password-protected.'**
  String pdf_password_needed(String name);

  /// No description provided for @pdf_password_wrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong password for {name}.'**
  String pdf_password_wrong(String name);

  /// No description provided for @pdf_password_enter.
  ///
  /// In en, this message translates to:
  /// **'Enter password'**
  String get pdf_password_enter;

  /// No description provided for @pdf_password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get pdf_password;

  /// No description provided for @pdf_unsupported.
  ///
  /// In en, this message translates to:
  /// **'PDF import is not available on this platform yet.'**
  String get pdf_unsupported;

  /// No description provided for @pdf_import_as_images.
  ///
  /// In en, this message translates to:
  /// **'Import PDFs as images (old import)'**
  String get pdf_import_as_images;

  /// No description provided for @pdf_import_as_images_hint.
  ///
  /// In en, this message translates to:
  /// **'Renders every page once into a picture, like before pdfium. Slow, fixed resolution, no PDF stored in the note. For comparison only.'**
  String get pdf_import_as_images_hint;

  /// No description provided for @pdf_resolution.
  ///
  /// In en, this message translates to:
  /// **'Resolution of PDFs imported as images'**
  String get pdf_resolution;

  /// No description provided for @pdf_resolution_hint.
  ///
  /// In en, this message translates to:
  /// **'Pixels per PDF point. Higher is sharper but uses more memory and storage and imports slower.'**
  String get pdf_resolution_hint;

  /// No description provided for @pdf_importing_pages.
  ///
  /// In en, this message translates to:
  /// **'Importing {name} as images: {done} / {total} pages. Keep the app open.'**
  String pdf_importing_pages(String name, int done, int total);

  /// No description provided for @pdf_import_done.
  ///
  /// In en, this message translates to:
  /// **'Imported {name}'**
  String pdf_import_done(String name);

  /// No description provided for @pdf_import_wait.
  ///
  /// In en, this message translates to:
  /// **'Please wait until the PDF import is finished.'**
  String get pdf_import_wait;

  /// No description provided for @invalid_input.
  ///
  /// In en, this message translates to:
  /// **'Invalid input'**
  String get invalid_input;

  /// No description provided for @advanced_settings.
  ///
  /// In en, this message translates to:
  /// **'Advanced Settings'**
  String get advanced_settings;

  /// No description provided for @more_settings_here.
  ///
  /// In en, this message translates to:
  /// **'More settings will appear here'**
  String get more_settings_here;

  /// No description provided for @saved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get saved;

  /// No description provided for @access_denied.
  ///
  /// In en, this message translates to:
  /// **'Access denied: {path}'**
  String access_denied(String path);

  /// No description provided for @choose_destination.
  ///
  /// In en, this message translates to:
  /// **'Choose Destination'**
  String get choose_destination;

  /// No description provided for @files_exported_to.
  ///
  /// In en, this message translates to:
  /// **'All files exported to: {path}'**
  String files_exported_to(String path);

  /// No description provided for @export_error.
  ///
  /// In en, this message translates to:
  /// **'Error while exporting: {error}'**
  String export_error(String error);

  /// No description provided for @import_starting.
  ///
  /// In en, this message translates to:
  /// **'Starting import...'**
  String get import_starting;

  /// No description provided for @importing_progress.
  ///
  /// In en, this message translates to:
  /// **'Importing {done} of {total}'**
  String importing_progress(int done, int total);

  /// No description provided for @import_finished.
  ///
  /// In en, this message translates to:
  /// **'Import finished.'**
  String get import_finished;

  /// No description provided for @files_imported.
  ///
  /// In en, this message translates to:
  /// **'Files imported successfully.'**
  String get files_imported;

  /// No description provided for @import_error.
  ///
  /// In en, this message translates to:
  /// **'Error while importing: {error}'**
  String import_error(String error);

  /// No description provided for @open_failed.
  ///
  /// In en, this message translates to:
  /// **'Could not open note'**
  String get open_failed;

  /// No description provided for @open_failed_message.
  ///
  /// In en, this message translates to:
  /// **'The note could not be opened. It may be damaged or saved by an older version of FrogNotes.\n\n{error}'**
  String open_failed_message(String error);

  /// No description provided for @storage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get storage;

  /// No description provided for @backup.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get backup;

  /// No description provided for @backup_explanation.
  ///
  /// In en, this message translates to:
  /// **'Notes are stored inside the app. Uninstalling the app or clearing its data deletes them. A backup folder keeps a copy that is updated every time you save. Pick a folder on the device or in a cloud app; FrogNotes creates a \"FrogNotes backup\" folder in it.'**
  String get backup_explanation;

  /// No description provided for @backup_folder.
  ///
  /// In en, this message translates to:
  /// **'Backup folder'**
  String get backup_folder;

  /// No description provided for @backup_no_folder.
  ///
  /// In en, this message translates to:
  /// **'No backup folder. Your notes are not backed up.'**
  String get backup_no_folder;

  /// No description provided for @backup_pick_folder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get backup_pick_folder;

  /// No description provided for @backup_change_folder.
  ///
  /// In en, this message translates to:
  /// **'Change folder'**
  String get backup_change_folder;

  /// No description provided for @backup_remove_folder.
  ///
  /// In en, this message translates to:
  /// **'Stop backing up'**
  String get backup_remove_folder;

  /// No description provided for @backup_remove_confirm.
  ///
  /// In en, this message translates to:
  /// **'Stop backing up? The backup folder and its files are kept.'**
  String get backup_remove_confirm;

  /// No description provided for @backup_now.
  ///
  /// In en, this message translates to:
  /// **'Back up now'**
  String get backup_now;

  /// No description provided for @backup_running.
  ///
  /// In en, this message translates to:
  /// **'Backing up…'**
  String get backup_running;

  /// No description provided for @backup_last.
  ///
  /// In en, this message translates to:
  /// **'Last backup: {time}'**
  String backup_last(String time);

  /// No description provided for @backup_never.
  ///
  /// In en, this message translates to:
  /// **'Not backed up yet'**
  String get backup_never;

  /// No description provided for @backup_failed.
  ///
  /// In en, this message translates to:
  /// **'Backup failed: {error}'**
  String backup_failed(String error);

  /// No description provided for @backup_done.
  ///
  /// In en, this message translates to:
  /// **'Backup finished'**
  String get backup_done;

  /// No description provided for @backup_restore.
  ///
  /// In en, this message translates to:
  /// **'Restore from backup'**
  String get backup_restore;

  /// No description provided for @backup_restore_confirm.
  ///
  /// In en, this message translates to:
  /// **'Copy the notes from the backup folder into the app? Notes in the app are never overwritten: if a note differs from its backup, the backup comes back as \"name (1)\".'**
  String get backup_restore_confirm;

  /// No description provided for @backup_restore_done.
  ///
  /// In en, this message translates to:
  /// **'Notes restored from the backup'**
  String get backup_restore_done;

  /// No description provided for @backup_restore_failed.
  ///
  /// In en, this message translates to:
  /// **'Restore failed: {error}'**
  String backup_restore_failed(String error);

  /// No description provided for @backup_existing_title.
  ///
  /// In en, this message translates to:
  /// **'This folder already contains a backup'**
  String get backup_existing_title;

  /// No description provided for @backup_existing_message.
  ///
  /// In en, this message translates to:
  /// **'Restore it first (notes in the app are kept, nothing is overwritten), or replace the backup with the notes on this device? Replacing deletes notes in the backup that are not in the app.'**
  String get backup_existing_message;

  /// No description provided for @backup_existing_restore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get backup_existing_restore;

  /// No description provided for @backup_existing_replace.
  ///
  /// In en, this message translates to:
  /// **'Replace backup'**
  String get backup_existing_replace;

  /// No description provided for @advanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get advanced;

  /// No description provided for @apply_to_this_page.
  ///
  /// In en, this message translates to:
  /// **'Apply to this page'**
  String get apply_to_this_page;

  /// No description provided for @page_lines.
  ///
  /// In en, this message translates to:
  /// **'Lines'**
  String get page_lines;

  /// No description provided for @page_lines_none.
  ///
  /// In en, this message translates to:
  /// **'Blank'**
  String get page_lines_none;

  /// No description provided for @page_lines_ruled.
  ///
  /// In en, this message translates to:
  /// **'Ruled'**
  String get page_lines_ruled;

  /// No description provided for @page_lines_squared.
  ///
  /// In en, this message translates to:
  /// **'Squared'**
  String get page_lines_squared;

  /// No description provided for @preset_blank.
  ///
  /// In en, this message translates to:
  /// **'Blank'**
  String get preset_blank;

  /// No description provided for @preset_ruled.
  ///
  /// In en, this message translates to:
  /// **'Ruled'**
  String get preset_ruled;

  /// No description provided for @preset_ruled_narrow.
  ///
  /// In en, this message translates to:
  /// **'Ruled narrow'**
  String get preset_ruled_narrow;

  /// No description provided for @preset_squared.
  ///
  /// In en, this message translates to:
  /// **'Squared'**
  String get preset_squared;

  /// No description provided for @preset_squared_cream.
  ///
  /// In en, this message translates to:
  /// **'Squared cream'**
  String get preset_squared_cream;

  /// No description provided for @preset_blank_cream.
  ///
  /// In en, this message translates to:
  /// **'Blank cream'**
  String get preset_blank_cream;

  /// No description provided for @preset_squared_landscape.
  ///
  /// In en, this message translates to:
  /// **'Squared landscape'**
  String get preset_squared_landscape;

  /// No description provided for @preset_notebook.
  ///
  /// In en, this message translates to:
  /// **'Notebook'**
  String get preset_notebook;

  /// No description provided for @preset_letter_ruled.
  ///
  /// In en, this message translates to:
  /// **'Letter ruled'**
  String get preset_letter_ruled;

  /// No description provided for @preset_default_name.
  ///
  /// In en, this message translates to:
  /// **'My preset'**
  String get preset_default_name;

  /// No description provided for @preset_name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get preset_name;

  /// No description provided for @preset_size_custom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get preset_size_custom;

  /// No description provided for @preset_line_spacing.
  ///
  /// In en, this message translates to:
  /// **'Line spacing'**
  String get preset_line_spacing;

  /// No description provided for @preset_line_width.
  ///
  /// In en, this message translates to:
  /// **'Line width'**
  String get preset_line_width;

  /// No description provided for @preset_edit_title.
  ///
  /// In en, this message translates to:
  /// **'Page preset'**
  String get preset_edit_title;

  /// No description provided for @preset_copy.
  ///
  /// In en, this message translates to:
  /// **'copy'**
  String get preset_copy;

  /// No description provided for @preset_edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get preset_edit;

  /// No description provided for @preset_duplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get preset_duplicate;

  /// No description provided for @preset_delete_confirm.
  ///
  /// In en, this message translates to:
  /// **'Delete the preset \"{name}\"?'**
  String preset_delete_confirm(String name);

  /// No description provided for @preset_custom_title.
  ///
  /// In en, this message translates to:
  /// **'Custom page presets'**
  String get preset_custom_title;

  /// No description provided for @preset_custom_hint.
  ///
  /// In en, this message translates to:
  /// **'Your own page sizes, lines and colors'**
  String get preset_custom_hint;

  /// No description provided for @preset_new.
  ///
  /// In en, this message translates to:
  /// **'New preset'**
  String get preset_new;

  /// No description provided for @preset_none_yet.
  ///
  /// In en, this message translates to:
  /// **'No custom presets yet. Create one, or start from a built-in preset below.'**
  String get preset_none_yet;

  /// No description provided for @preset_start_from_builtin.
  ///
  /// In en, this message translates to:
  /// **'Start from a built-in preset'**
  String get preset_start_from_builtin;

  /// No description provided for @preset_new_documents.
  ///
  /// In en, this message translates to:
  /// **'Page for new documents'**
  String get preset_new_documents;

  /// No description provided for @preset_new_documents_hint.
  ///
  /// In en, this message translates to:
  /// **'Tap a preset to use it for new documents. Long-press for more options.'**
  String get preset_new_documents_hint;

  /// No description provided for @preset_current_custom.
  ///
  /// In en, this message translates to:
  /// **'The current page for new documents doesn\'t match any preset (it was set up by hand).'**
  String get preset_current_custom;

  /// No description provided for @preset_custom_in_use.
  ///
  /// In en, this message translates to:
  /// **'In use: the values below'**
  String get preset_custom_in_use;

  /// No description provided for @page_numbers.
  ///
  /// In en, this message translates to:
  /// **'Page numbers'**
  String get page_numbers;

  /// No description provided for @show_page_numbers.
  ///
  /// In en, this message translates to:
  /// **'Show page numbers'**
  String get show_page_numbers;

  /// No description provided for @page_number_color.
  ///
  /// In en, this message translates to:
  /// **'Page number color'**
  String get page_number_color;

  /// No description provided for @new_tab.
  ///
  /// In en, this message translates to:
  /// **'New tab'**
  String get new_tab;

  /// No description provided for @close_tab.
  ///
  /// In en, this message translates to:
  /// **'Close tab'**
  String get close_tab;

  /// No description provided for @file_open_in_tab.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" is open in a tab. Close it first.'**
  String file_open_in_tab(String name);

  /// No description provided for @loaded_document_tabs.
  ///
  /// In en, this message translates to:
  /// **'Loaded document tabs'**
  String get loaded_document_tabs;

  /// No description provided for @loaded_document_tabs_hint.
  ///
  /// In en, this message translates to:
  /// **'Documents kept in memory. Beyond that, the tab used longest ago is saved and reloads when you open it again.'**
  String get loaded_document_tabs_hint;

  /// No description provided for @file_gone.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" was moved or deleted.'**
  String file_gone(String name);

  /// No description provided for @grid_view.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get grid_view;

  /// No description provided for @list_view.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get list_view;

  /// No description provided for @thumbnail_page.
  ///
  /// In en, this message translates to:
  /// **'Note thumbnails'**
  String get thumbnail_page;

  /// No description provided for @thumbnail_page_hint.
  ///
  /// In en, this message translates to:
  /// **'The page the file manager shows for each note'**
  String get thumbnail_page_hint;

  /// No description provided for @thumbnail_first_page.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get thumbnail_first_page;

  /// No description provided for @thumbnail_last_page.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get thumbnail_last_page;

  /// No description provided for @loaded_pages.
  ///
  /// In en, this message translates to:
  /// **'Loaded pages'**
  String get loaded_pages;

  /// No description provided for @loaded_pages_hint.
  ///
  /// In en, this message translates to:
  /// **'Pages kept in memory around the current page. More pages: smoother scrolling, more memory.'**
  String get loaded_pages_hint;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['de', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {


  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de': return AppLocalizationsDe();
    case 'en': return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.'
  );
}
