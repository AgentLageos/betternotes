import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/utils/native_licenses.dart';

/// The licenses of the shipped pdfium binary reach the license page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every pdfium license text is an entry; FreeType carries its credit', () async {
    final entries = await nativeLicenses(rootBundle).toList();
    final names = {for (final e in entries) ...e.packages};
    expect(names, containsAll(['pdfium', 'FreeType (in pdfium)', 'zlib (in pdfium)', 'ICU (in pdfium)', 'pdfium-binaries (build of pdfium)']));
    expect(entries.length, 22);

    String text(String name) => entries.firstWhere((e) => e.packages.contains(name)).paragraphs.map((p) => p.text).join('\n');
    expect(text('FreeType (in pdfium)'), startsWith(freeTypeCredit));
    expect(text('FreeType (in pdfium)'), contains('The FreeType Project LICENSE'), reason: 'Latin-1 file decoded');
    expect(text('pdfium'), contains('The PDFium Authors'));
    expect(entries.where((e) => e.paragraphs.any((p) => p.text == ijgCredit)), hasLength(1), reason: 'IJG credit once');
  });
}
