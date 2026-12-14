// Checks that the URL and checksum of the remote binary target in
// darwin/mapigrade/Package.swift equal MAPLIBRE_FFI_XCFRAMEWORK_URL and
// MAPLIBRE_FFI_XCFRAMEWORK_CHECKSUM in maplibre_ffi.lock (design D99 of the
// publish-readiness change). scripts/update_ffi_pins.sh writes them from the
// lock file. Also checks that the lock's pin can be published with the
// package's version and platforms (design D274 of the hosted-ffi-builds
// change; docs/releasing.md states the exception).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

/// The value of [key] in the lock file, without surrounding double quotes.
String lockValue(String lock, String key) {
  final match = RegExp('^$key=(.*)\$', multiLine: true).firstMatch(lock);
  if (match == null) throw StateError('maplibre_ffi.lock has no $key');
  final value = match[1]!.trim();
  return value.length >= 2 && value.startsWith('"') && value.endsWith('"')
      ? value.substring(1, value.length - 1)
      : value;
}

/// The string arguments named [label] in Package.swift.
List<String> packageValues(String package, String label) => [
  for (final match in RegExp(
    '^ *$label: "([^"]*)"',
    multiLine: true,
  ).allMatches(package))
    match[1]!,
];

const _hostedPrefix =
    'https://github.com/greensopinion/mapigrade/releases/download/';

/// The only stable versions that may have a hosted pin, and their hosted build.
final _stableHostedVersions = RegExp(r'^1\.0\.\d+$');
const _stableHostedTag = 'maplibre-native-ffi-6d1a5ed-2';

/// The npm packages that have the browser modules of an FFI release.
const _npmPackages = {
  '@maplibre/native-ffi',
  '@maplibre/native-ffi-runtime-webgl',
  '@maplibre/native-ffi-runtime-webgpu',
};

/// An entry of MAPLIBRE_FFI_NPM_INTEGRITY: a package and its SHA-512 hash, 64
/// bytes in base64.
final _npmIntegrity = RegExp(r'^([^:]+):sha512-[A-Za-z0-9+/]{86}==$');

/// Why [lock] and [pubspec] can't be published together.
///
/// A release pin names a release and no hosted build, and has one hash for each
/// of [_npmPackages]. A hosted pin has no npm hashes, and needs a
/// prerelease version, or a version that [_stableHostedVersions] matches with
/// the hosted build [_stableHostedTag], assets among the release assets of
/// greensopinion/mapigrade under its tag, one Android checksum for each
/// Android preset, and the android plugin platform if and only if it has
/// Android checksums.
List<String> releaseProblems(String lock, String pubspec) {
  final yaml = loadYaml(pubspec) as YamlMap;
  final version = '${yaml['version']}';
  final platforms =
      ((yaml['flutter'] as YamlMap)['plugin'] as YamlMap)['platforms']
          as YamlMap;
  final pin = lockValue(lock, 'MAPLIBRE_FFI_PIN');
  final release = lockValue(lock, 'MAPLIBRE_FFI_VERSION');
  final tag = lockValue(lock, 'MAPLIBRE_FFI_HOSTED_TAG');
  final checksums = lockValue(lock, 'MAPLIBRE_FFI_ANDROID_CHECKSUMS');
  final npm = [
    for (final entry in lockValue(
      lock,
      'MAPLIBRE_FFI_NPM_INTEGRITY',
    ).split(' '))
      if (entry.isNotEmpty) entry,
  ];
  switch (pin) {
    case 'release':
      return [
        if (release.isEmpty) 'the release pin names no release version',
        if (tag.isNotEmpty) 'the release pin names the hosted build $tag',
        if (checksums.isNotEmpty)
          'the release pin has Android checksums: $checksums',
        for (final entry in npm)
          if (!_npmPackages.contains(_npmIntegrity.firstMatch(entry)?[1]))
            'MAPLIBRE_FFI_NPM_INTEGRITY has the entry "$entry", which isn\'t a '
                'SHA-512 hash of an npm package with browser modules',
        for (final package in _npmPackages)
          if (npm
                  .where((e) => _npmIntegrity.firstMatch(e)?[1] == package)
                  .length
              case final count when count != 1)
            'MAPLIBRE_FFI_NPM_INTEGRITY has $count hashes for $package, not one',
      ];
    case 'hosted':
      final prefix = '$_hostedPrefix$tag/';
      final assetsUrl = lockValue(lock, 'MAPLIBRE_FFI_ASSETS_URL');
      final xcframeworkUrl = lockValue(lock, 'MAPLIBRE_FFI_XCFRAMEWORK_URL');
      final androidPresets = {
        for (final preset in lockValue(
          lock,
          'MAPLIBRE_FFI_PINNED_PRESETS',
        ).split(' '))
          if (preset.startsWith('android-')) preset,
      };
      final checked = {
        for (final entry in checksums.split(' '))
          if (entry.isNotEmpty) entry.split(':').first,
      };
      final hasAndroid = checksums.isNotEmpty;
      return [
        if (!RegExp(r'^\d+\.\d+\.\d+-').hasMatch(version) &&
            (!_stableHostedVersions.hasMatch(version) ||
                tag != _stableHostedTag))
          'the stable version $version needs a release pin, '
              'but maplibre_ffi.lock pins the hosted build $tag',
        if (tag.isEmpty) 'the hosted pin names no hosted build tag',
        if (release.isNotEmpty) 'the hosted pin names the release $release',
        if (npm.isNotEmpty) 'the hosted pin has npm hashes: ${npm.join(' ')}',
        if ('$assetsUrl/' != prefix)
          'MAPLIBRE_FFI_ASSETS_URL is "$assetsUrl", not $prefix',
        if (!xcframeworkUrl.startsWith(prefix))
          'MAPLIBRE_FFI_XCFRAMEWORK_URL is "$xcframeworkUrl", not under $prefix',
        if (hasAndroid)
          for (final preset in androidPresets.difference(checked))
            'MAPLIBRE_FFI_ANDROID_CHECKSUMS has no checksum for $preset',
        for (final preset in checked.difference(androidPresets))
          'MAPLIBRE_FFI_ANDROID_CHECKSUMS has a checksum for $preset, which '
              'MAPLIBRE_FFI_PINNED_PRESETS doesn\'t name as an Android preset',
        if (hasAndroid && !platforms.containsKey('android'))
          'the hosted pin has Android archives, but the pubspec doesn\'t '
              'declare the android plugin platform',
        if (!hasAndroid && platforms.containsKey('android'))
          'the hosted pin has no Android archives, but the pubspec declares '
              'the android plugin platform',
      ];
    default:
      return ['MAPLIBRE_FFI_PIN is "$pin", not release or hosted'];
  }
}

void main() {
  test('the package can be released with its FFI pin', () {
    final problems = releaseProblems(
      File('maplibre_ffi.lock').readAsStringSync(),
      File('pubspec.yaml').readAsStringSync(),
    );
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  group('releaseProblems', () {
    const tag = 'maplibre-native-ffi-abc1234';
    final hash = 'sha512-${'A' * 86}==';
    final npmHashes = [for (final p in _npmPackages) '$p:$hash'];
    String releaseLock({List<String>? npm}) =>
        'MAPLIBRE_FFI_PIN=release\n'
        'MAPLIBRE_FFI_VERSION=0.202612.0\n'
        'MAPLIBRE_FFI_HOSTED_TAG=\n'
        'MAPLIBRE_FFI_ASSETS_URL=https://github.com/maplibre/maplibre-native-ffi/releases/download/v0.202612.0\n'
        'MAPLIBRE_FFI_XCFRAMEWORK_URL=https://github.com/maplibre/maplibre-native-ffi/releases/download/v0.202612.0/MaplibreNativeC.xcframework.zip\n'
        'MAPLIBRE_FFI_ANDROID_CHECKSUMS=""\n'
        'MAPLIBRE_FFI_NPM_INTEGRITY="${(npm ?? npmHashes).join(' ')}"\n'
        'MAPLIBRE_FFI_PINNED_PRESETS="ios-arm64 android-arm64 android-x64"\n';
    String hostedLock({
      String hostedTag = tag,
      String? tagInUrls,
      String checksums = 'android-arm64:aa android-x64:bb',
      String npm = '',
    }) =>
        'MAPLIBRE_FFI_PIN=hosted\n'
        'MAPLIBRE_FFI_VERSION=\n'
        'MAPLIBRE_FFI_HOSTED_TAG=$hostedTag\n'
        'MAPLIBRE_FFI_ASSETS_URL=$_hostedPrefix${tagInUrls ?? hostedTag}\n'
        'MAPLIBRE_FFI_XCFRAMEWORK_URL=$_hostedPrefix${tagInUrls ?? hostedTag}/MaplibreNativeC.xcframework.zip\n'
        'MAPLIBRE_FFI_ANDROID_CHECKSUMS="$checksums"\n'
        'MAPLIBRE_FFI_NPM_INTEGRITY="$npm"\n'
        'MAPLIBRE_FFI_PINNED_PRESETS="ios-arm64 android-arm64 android-x64"\n';
    String pubspec(String version, {bool android = true}) =>
        'version: $version\n'
        'flutter:\n'
        '  plugin:\n'
        '    platforms:\n'
        '${android ? '      android:\n        pluginClass: P\n' : ''}'
        '      ios:\n'
        '        pluginClass: P\n';

    test('a release pin passes', () {
      expect(releaseProblems(releaseLock(), pubspec('0.2.0')), isEmpty);
    });

    test('a release pin without the hash of a package fails', () {
      expect(
        releaseProblems(
          releaseLock(npm: npmHashes.sublist(1)),
          pubspec('1.1.0'),
        ),
        [contains('0 hashes for @maplibre/native-ffi,')],
      );
    });

    test('a release pin with a hash of an unknown package fails', () {
      expect(
        releaseProblems(
          releaseLock(npm: [...npmHashes, '@maplibre/other:$hash']),
          pubspec('1.1.0'),
        ),
        [contains('"@maplibre/other:$hash"')],
      );
    });

    test('a release pin with a hash that isn\'t SHA-512 fails', () {
      expect(
        releaseProblems(
          releaseLock(
            npm: ['@maplibre/native-ffi:sha1-AA==', ...npmHashes.sublist(1)],
          ),
          pubspec('1.1.0'),
        ),
        [
          contains('"@maplibre/native-ffi:sha1-AA=="'),
          contains('0 hashes for @maplibre/native-ffi,'),
        ],
      );
    });

    test('a hosted pin with npm hashes fails', () {
      expect(
        releaseProblems(
          hostedLock(npm: npmHashes.first),
          pubspec('0.2.0-beta.2'),
        ),
        [contains('the hosted pin has npm hashes')],
      );
    });

    test('a hosted pin with a stable version fails', () {
      expect(releaseProblems(hostedLock(), pubspec('0.2.0')), [
        contains('stable version 0.2.0'),
      ]);
    });

    for (final version in ['1.0.0', '1.0.1', '1.0.10']) {
      test('$version with its hosted build passes', () {
        expect(
          releaseProblems(
            hostedLock(hostedTag: 'maplibre-native-ffi-6d1a5ed-2'),
            pubspec(version),
          ),
          isEmpty,
        );
      });

      test('$version with another hosted build fails', () {
        expect(releaseProblems(hostedLock(), pubspec(version)), [
          contains('stable version $version'),
        ]);
      });
    }

    for (final version in ['1.1.0', '2.0.0']) {
      test('$version with the hosted build of 1.0.x fails', () {
        expect(
          releaseProblems(
            hostedLock(hostedTag: 'maplibre-native-ffi-6d1a5ed-2'),
            pubspec(version),
          ),
          [contains('stable version $version')],
        );
      });
    }

    test('1.0.0 with its hosted build and without android fails', () {
      expect(
        releaseProblems(
          hostedLock(hostedTag: 'maplibre-native-ffi-6d1a5ed-2'),
          pubspec('1.0.0', android: false),
        ),
        [contains('doesn\'t declare the android plugin platform')],
      );
    });

    test('a hosted pin with Android archives and without android fails', () {
      expect(
        releaseProblems(hostedLock(), pubspec('0.2.0-beta.2', android: false)),
        [contains('doesn\'t declare the android plugin platform')],
      );
    });

    test('a hosted pin without Android archives and with android fails', () {
      expect(
        releaseProblems(hostedLock(checksums: ''), pubspec('0.2.0-beta.2')),
        [contains('declares the android plugin platform')],
      );
    });

    test('a hosted pin whose URLs name another tag fails', () {
      expect(
        releaseProblems(
          hostedLock(tagInUrls: 'maplibre-native-ffi-other'),
          pubspec('0.2.0-beta.2'),
        ),
        [
          contains('MAPLIBRE_FFI_ASSETS_URL'),
          contains('MAPLIBRE_FFI_XCFRAMEWORK_URL'),
        ],
      );
    });

    test('a hosted pin without a checksum for a preset fails', () {
      expect(
        releaseProblems(
          hostedLock(checksums: 'android-arm64:aa'),
          pubspec('0.2.0-beta.2'),
        ),
        [contains('no checksum for android-x64')],
      );
    });

    test('a checksum for a preset that isn\'t pinned fails', () {
      expect(
        releaseProblems(
          hostedLock(
            checksums: 'android-arm64:aa android-x64:bb android-x86:cc',
          ),
          pubspec('0.2.0-beta.2'),
        ),
        [contains('checksum for android-x86')],
      );
    });

    test('a hosted prerelease with matching values passes', () {
      expect(releaseProblems(hostedLock(), pubspec('0.2.0-beta.2')), isEmpty);
      expect(
        releaseProblems(
          hostedLock(checksums: ''),
          pubspec('0.2.0-beta.2', android: false),
        ),
        isEmpty,
      );
    });
  });

  test(
    'Package.swift has the xcframework URL and checksum of the lock file',
    () {
      final lock = File('maplibre_ffi.lock').readAsStringSync();
      final package = File('darwin/mapigrade/Package.swift').readAsStringSync();
      final problems = <String>[];
      for (final (label, key) in [
        ('url', 'MAPLIBRE_FFI_XCFRAMEWORK_URL'),
        ('checksum', 'MAPLIBRE_FFI_XCFRAMEWORK_CHECKSUM'),
      ]) {
        final expected = lockValue(lock, key);
        final actual = packageValues(package, label);
        if (actual.length != 1 || actual.single != expected) {
          problems.add(
            'Package.swift $label is $actual, '
            'but $key in maplibre_ffi.lock is "$expected"',
          );
        }
      }
      expect(
        problems,
        isEmpty,
        reason: 'run scripts/update_ffi_pins.sh:\n${problems.join('\n')}',
      );
    },
  );
}
