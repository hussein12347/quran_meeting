// Copies the 604 mushaf page files into YOUR app so it works fully offline.
//
//   dart run qcf_quran_plus:fetch_pages
//
// Run it from your app's folder. It downloads the files into
// `assets/pages/` (change it with --out) and prints the one line to add to
// your pubspec.yaml. Without this step the package still works: pages 1 and 2
// are inside the package and every other page is downloaded the first time
// it is opened (or all at once with `PageInkStore.instance.downloadAll()`).
//
// Options: --out=DIR, --base=URL, --from=N, --to=N, --parallel=N
import 'dart:async';
import 'dart:io';

const String _defaultBase = 'https://cdn.quran.ws/qvp/v0.7.0/';

Future<void> main(List<String> args) async {
  String opt(String name, String fallback) {
    for (final a in args) {
      if (a.startsWith('--$name=')) return a.substring(name.length + 3);
    }
    return fallback;
  }

  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln('dart run qcf_quran_plus:fetch_pages '
        '[--out=assets/pages] [--from=1] [--to=604] [--parallel=6] [--base=URL]');
    return;
  }
  final out = Directory(opt('out', 'assets/pages'));
  var base = opt('base', _defaultBase);
  if (!base.endsWith('/')) base = '$base/';
  final from = int.parse(opt('from', '1')).clamp(1, 604);
  final to = int.parse(opt('to', '604')).clamp(1, 604);
  final parallel = int.parse(opt('parallel', '6')).clamp(1, 16);
  await out.create(recursive: true);

  final todo = <int>[
    for (var p = from; p <= to; p++)
      if (!File('${out.path}/${_name(p)}').existsSync()) p
  ];
  stdout.writeln('${to - from + 1 - todo.length} pages already in '
      '${out.path}, downloading ${todo.length}...');
  var done = 0;
  var failed = 0;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);

  Future<void> worker() async {
    while (todo.isNotEmpty) {
      final p = todo.removeAt(0);
      var ok = false;
      for (var attempt = 0; attempt < 3 && !ok; attempt++) {
        try {
          final req = await client.getUrl(Uri.parse('$base${_name(p)}'));
          final res = await req.close();
          if (res.statusCode != 200) {
            await res.drain<void>();
            throw HttpException('HTTP ${res.statusCode}');
          }
          final bytes = <int>[];
          await for (final c in res) {
            bytes.addAll(c);
          }
          // QVP1 magic check, so an error page is never saved as a page.
          if (bytes.length < 16 ||
              String.fromCharCodes(bytes.take(4)) != 'QVP1') {
            throw const FormatException('not a QVP1 file');
          }
          final tmp = File('${out.path}/${_name(p)}.part');
          await tmp.writeAsBytes(bytes, flush: true);
          await tmp.rename('${out.path}/${_name(p)}');
          ok = true;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
      }
      if (ok) {
        // The letter layer (tajweed letter division): best effort, a page
        // works without it.
        final layerName = _name(p).replaceFirst('.qvp', '.qvl');
        if (!File('${out.path}/$layerName').existsSync()) {
          try {
            final req = await client.getUrl(Uri.parse('$base$layerName'));
            final res = await req.close();
            if (res.statusCode == 200) {
              final bytes = <int>[];
              await for (final c in res) {
                bytes.addAll(c);
              }
              if (bytes.length > 8 &&
                  String.fromCharCodes(bytes.take(4)) == 'QVL1') {
                await File('${out.path}/$layerName').writeAsBytes(bytes);
              }
            } else {
              await res.drain<void>();
            }
          } catch (_) {}
        }
        done++;
      } else {
        failed++;
        stderr.writeln('failed: page $p');
      }
      if ((done + failed) % 50 == 0) {
        stdout.writeln('  ${done + failed} / ${done + failed + todo.length}');
      }
    }
  }

  await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
  client.close(force: true);
  stdout.writeln('Done: $done downloaded, $failed failed.');
  if (failed > 0) {
    stdout.writeln('Run the command again to retry the failed pages.');
    exitCode = 1;
    return;
  }
  stdout.writeln('\nNow add this to your pubspec.yaml (once):\n\n'
      '  flutter:\n    assets:\n      - ${out.path.replaceAll('\\\\', '/')}/\n');
}

String _name(int p) => '${p.toString().padLeft(3, '0')}.qvp';
