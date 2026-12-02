import 'package:frognotes/features/file_manager/components/pdf_import_banner.dart';
import 'package:frognotes/features/file_manager/providers/pdf_import_notifier.dart';
import 'package:frognotes/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Import state set by the test (the import itself: pdf_import_test.dart).
class _FakeImport extends PdfImportNotifier {
  @override
  PdfImportState? build() => null;

  void set(PdfImportState? value) => state = value;

  String? password;

  @override
  void retry(String password) => this.password = password;
}

void main() {
  late _FakeImport fake;
  late bool blocked;

  Future<void> pumpBanner(WidgetTester tester) async {
    fake = _FakeImport();
    await tester.pumpWidget(ProviderScope(
      overrides: [pdfImportProvider.overrideWith(() => fake)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Consumer(builder: (context, ref, _) => Column(children: [
            const PdfImportBanner(),
            TextButton(onPressed: () => blocked = blockedByPdfImport(context, ref), child: const Text('open')),
          ])),
        ),
      ),
    ));
  }

  testWidgets('banner shows the progress of a running import and blocks actions', (tester) async {
    await pumpBanner(tester);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    fake.set(const PdfImportState(name: 'book.pdf', path: '/x/book.pdf'));
    await tester.pump();
    expect(find.textContaining('Importing book.pdf'), findsOneWidget);
    expect(find.textContaining('Keep the app open'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(find.text('open'));
    await tester.pump();
    expect(blocked, isTrue);
    expect(find.text('Please wait until the PDF import is finished.'), findsOneWidget);
  });

  testWidgets('the old import (pages as images) shows page progress', (tester) async {
    await pumpBanner(tester);
    fake.set(const PdfImportState(name: 'book.pdf', path: '/x/book.pdf', done: 30, total: 300));
    await tester.pump();
    expect(find.textContaining('book.pdf as images: 30 / 300 pages'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.1);
  });

  testWidgets('a finished import shows a message that can be closed and blocks nothing', (tester) async {
    await pumpBanner(tester);
    fake.set(const PdfImportState(name: 'book.pdf', path: '/x/book.pdf', finished: true, notePath: 'x'));
    await tester.pump();
    expect(find.text('Imported book.pdf'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await tester.tap(find.text('open'));
    expect(blocked, isFalse);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.text('Imported book.pdf'), findsNothing);
  });

  testWidgets('a failed import shows the error', (tester) async {
    await pumpBanner(tester);
    fake.set(PdfImportState(name: 'book.pdf', path: '/x/book.pdf', error: StateError('broken')));
    await tester.pump();
    expect(find.textContaining('broken'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
  });

  testWidgets('a protected PDF asks for its password and continues with it', (tester) async {
    await pumpBanner(tester);
    fake.set(const PdfImportState(name: 'book.pdf', path: '/x/book.pdf', needsPassword: true));
    await tester.pump();
    expect(find.text('book.pdf is password-protected.'), findsOneWidget);
    await tester.tap(find.text('open'));
    expect(blocked, isFalse, reason: 'nothing runs while waiting for the password');

    await tester.tap(find.text('Enter password'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'secret');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(fake.password, 'secret');

    fake.set(const PdfImportState(name: 'book.pdf', path: '/x/book.pdf', needsPassword: true, wrongPassword: true));
    await tester.pump();
    expect(find.text('Wrong password for book.pdf.'), findsOneWidget);
  });
}
