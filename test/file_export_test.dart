import 'dart:io';

import 'package:betternotes/core/utils/file_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// Export on desktop (file URIs); the Android path (Storage Access Framework) is Kotlin and checked
// on the device (P6-03).
void main() {
  late Directory source;
  late Directory target;

  setUp(() async {
    source = await Directory.systemTemp.createTemp('export_source');
    target = await Directory.systemTemp.createTemp('export_target');
  });
  tearDown(() async {
    await source.delete(recursive: true);
    await target.delete(recursive: true);
  });

  File write(String dir, String name, String content) =>
      File(p.join(dir, name))..createSync(recursive: true)..writeAsStringSync(content);

  String read(String relative) => File(p.join(target.path, relative)).readAsStringSync();

  test('files and folders are copied with their structure', () async {
    final a = write(source.path, 'a.bnf', 'A');
    write(source.path, 'folder/b.bnf', 'B');
    write(source.path, 'folder/sub/c.pdf', 'C');

    final shown = await exportEntities([a, Directory(p.join(source.path, 'folder'))],
        Uri.directory(target.path));

    expect(shown, target.path);
    expect(read('a.bnf'), 'A');
    expect(read('folder/b.bnf'), 'B');
    expect(read('folder/sub/c.pdf'), 'C');
  });

  test('existing files and folders in the target are never overwritten', () async {
    write(target.path, 'a.bnf', 'old');
    write(target.path, 'a (1).bnf', 'old 1');
    write(target.path, 'folder/b.bnf', 'old B');
    final a = write(source.path, 'a.bnf', 'new');
    write(source.path, 'folder/b.bnf', 'new B');

    await copyEntitiesToDirectory([a, Directory(p.join(source.path, 'folder'))], target.path);

    expect(read('a.bnf'), 'old');
    expect(read('a (1).bnf'), 'old 1');
    expect(read('a (2).bnf'), 'new');
    expect(read('folder/b.bnf'), 'old B');
    expect(read('folder (1)/b.bnf'), 'new B');
  });
}
