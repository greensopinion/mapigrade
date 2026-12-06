// Checks that the notice files in notices/ equal the notices of the MapLibre
// Native FFI build that maplibre_ffi.lock pins, a release or a hosted build,
// and that every notice file has a source in that build (design D96 of the
// third-party-notices change, second item, D108 of the publish-readiness
// change, D217 of the update-ffi-0-202610-3 change, D227 and D248 of the
// port-ffi-gesture-recognizer change, and D270 of the hosted-ffi-builds
// change). An HTML notice's copy is compared with the text that
// scripts/html_notice_to_text.py writes of it. The test reads the tarballs of
// the presets in the lock file that scripts/fetch_ffi_release.sh downloads into
// third_party/maplibre-native-ffi-release/<version or hosted tag>/. It is
// skipped when none of them is there.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const repositoryRoot = '../..';

/// The value of [key] in `maplibre_ffi.lock`, without quotes.
String lockValue(String lock, String key) =>
    RegExp('^$key="?([^"\\n]*)"?\$', multiLine: true).firstMatch(lock)![1]!;

/// The presets of the pinned build whose libraries applications contain.
List<String> presets() {
  final lock = File('maplibre_ffi.lock').readAsStringSync();
  return lockValue(
    lock,
    'MAPLIBRE_FFI_PINNED_PRESETS',
  ).split(' ').where((preset) => preset.isNotEmpty).toList();
}

/// The fetched tarballs of the presets in the lock file, by preset.
Map<String, File> fetchedTarballs() {
  final lock = File('maplibre_ffi.lock').readAsStringSync();
  final build = lockValue(lock, 'MAPLIBRE_FFI_PIN') == 'hosted'
      ? lockValue(lock, 'MAPLIBRE_FFI_HOSTED_TAG')
      : lockValue(lock, 'MAPLIBRE_FFI_VERSION');
  if (build.isEmpty) return {};
  return {
    for (final preset in presets())
      preset: File(
        p.join(
          repositoryRoot,
          'third_party',
          'maplibre-native-ffi-release',
          build,
          'maplibre-native-c-$preset.tar.gz',
        ),
      ),
  }..removeWhere((_, tarball) => !tarball.existsSync());
}

/// The package's copy of a preset's notice file, or null if the package has
/// none. [file] is relative to `share/maplibre-native-c/`.
String? packageCopy(String preset, String file) {
  if (file == 'LICENSE') return 'notices/common/maplibre-native-ffi.txt';
  final name = p.extension(file) == '.html'
      ? '${p.basenameWithoutExtension(file)}.txt'
      : p.basename(file);
  final candidates = [
    'notices/common/$name',
    preset.startsWith('android-')
        ? 'notices/android/$name'
        : 'notices/darwin/$name',
  ];
  return candidates.where((path) => File(path).existsSync()).firstOrNull;
}

void main() {
  final tarballs = fetchedTarballs();
  final sources = tarballs.keys.toSet();

  test(
    'the notice files equal the notices of the FFI',
    () {
      final extracted = Directory.systemTemp.createTempSync('ffi-notices');
      addTearDown(() => extracted.deleteSync(recursive: true));
      final problems = <String>[];
      final copies = <String>{};
      // The versions of each notice file, by platform family and file, as
      // preset and path.
      final versions = <(String, String), List<(String, String)>>{};
      for (final preset in sources) {
        final tarball = tarballs[preset]!;
        final share = 'maplibre-native-c-$preset/share/maplibre-native-c';
        final result = Process.runSync('tar', [
          '-xzf',
          tarball.path,
          '-C',
          extracted.path,
          share,
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        final shareDirectory = p.join(extracted.path, share);
        final licenses = Directory(p.join(shareDirectory, 'licenses'));
        final files = [
          'LICENSE',
          if (licenses.existsSync())
            for (final file in licenses.listSync().whereType<File>())
              if (!_isAppleDouble(file))
                p.posix.join('licenses', p.basename(file.path)),
        ]..sort();
        final family = preset.startsWith('android-') ? 'android' : 'darwin';
        for (final file in files) {
          versions.putIfAbsent((family, file), () => []).add((
            preset,
            p.join(shareDirectory, file),
          ));
        }
      }
      for (final MapEntry(key: (_, file), value: presetVersions)
          in versions.entries) {
        final (preset, _) = presetVersions.first;
        final source = '$file of ${presetVersions.map((v) => v.$1).join(', ')}';
        final copy = packageCopy(preset, file);
        if (copy == null) {
          problems.add('$source has no copy in notices/');
          continue;
        }
        copies.add(copy);
        if (!_equalBytes(
          _expectedCopy(presetVersions),
          File(copy).readAsBytesSync(),
        )) {
          problems.add('$copy differs from $source');
        }
      }
      // Only when every preset's notices are there does a file without a
      // source mean that the FFI no longer has it.
      if (sources.length == presets().length) {
        for (final file in Directory('notices').listSync(recursive: true)) {
          final path = p.posix.joinAll(p.split(file.path));
          if (file is File && !copies.contains(path)) {
            problems.add('$path is in no preset of the FFI');
          }
        }
      }
      expect(problems, isEmpty, reason: 'Run scripts/copy_ffi_notices.sh');
    },
    skip: sources.isEmpty
        ? 'no tarball of the pinned MapLibre Native FFI build is there; run '
              'scripts/fetch_ffi_release.sh'
        : null,
  );
}

/// The bytes that the package's copy of a notice file has, given its
/// [versions] in one platform family as preset and path: the file's, the
/// merge of the versions when they differ (design D278 of the
/// hosted-ffi-builds change), or for an HTML notice, those of its text.
List<int> _expectedCopy(List<(String, String)> versions) {
  final path = versions.first.$2;
  final first = File(path).readAsBytesSync();
  final differ = versions.any(
    (version) => !_equalBytes(File(version.$2).readAsBytesSync(), first),
  );
  if (differ) {
    final result = Process.runSync('python3', [
      '-I',
      p.join(repositoryRoot, 'scripts', 'merge_notices.py'),
      for (final (preset, path) in versions) '$preset=$path',
    ], stdoutEncoding: null);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return result.stdout as List<int>;
  }
  if (p.extension(path) != '.html') return first;
  final result = Process.runSync('python3', [
    '-I',
    p.join(repositoryRoot, 'scripts', 'html_notice_to_text.py'),
    path,
  ], stdoutEncoding: null);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return result.stdout as List<int>;
}

/// Whether [file] is the AppleDouble file `._<name>` that macOS tar writes into
/// an archive for a file with extended attributes. Hosted builds contain them,
/// and only tar on macOS merges them into the file on extraction.
bool _isAppleDouble(File file) => p.basename(file.path).startsWith('._');

bool _equalBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
