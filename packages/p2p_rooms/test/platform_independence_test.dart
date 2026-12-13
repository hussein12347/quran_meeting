@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the web build: the shared library must not reach `dart:io` (or
/// other native-only libraries) except through conditional imports.
void main() {
  final root = Directory('lib');

  const nativeOnly = <String>[
    'dart:io',
    'dart:isolate',
    'dart:ffi',
    'dart:mirrors',
  ];

  /// Files that are only compiled when `dart.library.io` is available.
  bool isNativeOnlyFile(String path) {
    final normalized = path.replaceAll(r'\', '/');
    return normalized.contains('/signaling/io/') ||
        normalized.endsWith('ws/ws_connect_io.dart') ||
        normalized.endsWith('ui/network_snapshot_io.dart');
  }

  List<File> dartFiles() => root
      .listSync(recursive: true)
      .whereType<File>()
      .where((File f) => f.path.endsWith('.dart'))
      .toList();

  test('shared library code imports no native-only library', () {
    final offenders = <String>[];
    for (final file in dartFiles()) {
      if (isNativeOnlyFile(file.path)) continue;
      final text = file.readAsStringSync();
      for (final library in nativeOnly) {
        if (RegExp("import\\s+'$library'").hasMatch(text)) {
          offenders.add('${file.path} imports $library');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('native-only files are reached only through conditional exports', () {
    final directive = RegExp(r"^(?:import|export)\s+'([^']+)'", multiLine: true);
    final nativePath = RegExp(r'(^|/)io/|_io\.dart$');
    final offenders = <String>[];
    for (final file in dartFiles()) {
      if (isNativeOnlyFile(file.path)) continue;
      final text = file.readAsStringSync();
      for (final match in directive.allMatches(text)) {
        final target = match.group(1)!;
        if (nativePath.hasMatch(target)) offenders.add('${file.path}: $target');
      }
    }
    expect(offenders, isEmpty,
        reason: 'native files may only appear in `if (dart.library.io)` branches');
  });

  test('the package does not contain forbidden placeholders', () {
    final markers = <String>[];
    for (final file in dartFiles()) {
      final text = file.readAsStringSync();
      if (RegExp(r'\b(TODO|FIXME|UnimplementedError)\b').hasMatch(text)) {
        markers.add(file.path);
      }
    }
    expect(markers, isEmpty);
  });
}
