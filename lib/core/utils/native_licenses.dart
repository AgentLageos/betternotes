import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Folder of the license texts of pdfium and the libraries built into it (from
/// `tool/fetch_pdfium.sh`). The app ships these binaries, so it shows their licenses.
const pdfiumLicenseFolder = 'assets/licenses/pdfium/';

/// FreeType's license (FTL, chosen over GPLv2) asks for this credit in the documentation.
const freeTypeCredit = 'Portions of this software are copyright © The FreeType Project (www.freetype.org). '
    'All rights reserved.';

/// The IJG license (libjpeg-turbo in pdfium, jpeg-encoder in the Rust library) asks binary
/// distributions to say this in their documentation.
const ijgCredit = 'This software is based in part on the work of the Independent JPEG Group.';

/// Names shown on the license page, by file name without extension.
const _names = {
  'abseil': 'Abseil',
  'agg23': 'Anti-Grain Geometry 2.3',
  'catapult': 'Catapult',
  'cpu_features': 'cpu_features',
  'dragonbox-Apache2-LLVM': 'Dragonbox',
  'dragonbox-Boost': 'Dragonbox',
  'fast_float': 'fast_float',
  'freetype': 'FreeType',
  'harfbuzz': 'HarfBuzz',
  'highway': 'Highway',
  'icu': 'ICU',
  'lcms': 'Little CMS',
  'libjpeg_turbo': 'libjpeg-turbo',
  'libopenjpeg': 'OpenJPEG',
  'libpng': 'libpng',
  'libunwind': 'libunwind (LLVM)',
  'llvm-libc': 'LLVM libc',
  'simdutf': 'simdutf',
  'zlib': 'zlib',
};

/// Adds the licenses of the native libraries the app ships (pdfium) to Flutter's license page.
void registerNativeLicenses() => LicenseRegistry.addLicense(() => nativeLicenses(rootBundle));

/// The license entries of the files in [pdfiumLicenseFolder] of [bundle].
Stream<LicenseEntry> nativeLicenses(AssetBundle bundle) async* {
  final manifest = await AssetManifest.loadFromAssetBundle(bundle);
  final files = manifest.listAssets().where((a) => a.startsWith(pdfiumLicenseFolder)).toList()..sort();
  for (final file in files) {
    final base = file.substring(pdfiumLicenseFolder.length).split('.').first;
    final name = switch (base) {
      'pdfium' => 'pdfium',
      'pdfium-binaries' => 'pdfium-binaries (build of pdfium)',
      _ => '${_names[base] ?? base} (in pdfium)',
    };
    var text = _decode((await bundle.load(file)).buffer.asUint8List());
    if (base == 'freetype') text = '$freeTypeCredit\n\n$text';
    if (file.endsWith('libjpeg_turbo.md')) text = '$ijgCredit\n\n$text';
    yield LicenseEntryWithLineBreaks([name], text);
  }
}

/// UTF-8, or Latin-1 for the texts that aren't (FreeType's).
String _decode(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}
