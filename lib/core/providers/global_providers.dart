import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:frognotes/features/settings/providers/settings_notifier.dart';
import '../../features/editor/models/page/platform.dart';
import '../../features/settings/models/settings.dart';
import 'platform_notifier.dart';

// Per-document state (D2): documentProvider(docID), openDocumentsProvider. Tabs: tabsProvider.
export 'package:frognotes/features/editor/providers/document_notifier.dart' show documentProvider, DocumentNotifier;
export 'package:frognotes/features/editor/providers/open_documents_notifier.dart' show openDocumentsProvider;
export 'package:frognotes/features/tabs/tabs_notifier.dart' show tabsProvider, blockedByOpenTab;




final editorSetupProvider = NotifierProvider<EditorSetupNotifier, List<EditorSetup>>(EditorSetupNotifier.new);

final settingsProvider = NotifierProvider<SettingsNotifier, Settings>(SettingsNotifier.new);

final platformProvider = NotifierProvider<PlatformSettingsNotifier, PlatformSettings>(() => PlatformSettingsNotifier('', ''));


