// ignore_for_file: public_member_api_docs
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'archives.dart';
import 'sha256.dart';

const _preset = 'android-arm64';

/// The parts of an FFI package for `arm64-v8a` that the command reads.
final class FfiPackage {
  /// Reads the `.tar.gz` file [bytes]. [build] names its FFI build.
  ///
  /// Throws a [FormatException] for a file without the library or the static
  /// archive.
  factory FfiPackage.read(Uint8List bytes, String name, {String? build}) {
    final List<int> tar;
    try {
      tar = gzip.decode(bytes);
    } on FormatException {
      throw FormatException('$name is not a gzip file, or is damaged');
    }
    final files = readTar(Uint8List.fromList(tar), name);
    Uint8List? file(String path) => files.entries
        .where((entry) => entry.key.endsWith('/$path'))
        .firstOrNull
        ?.value;
    final library = file('lib/libmaplibre-native-c.so');
    if (library == null) {
      throw FormatException('$name has no lib/libmaplibre-native-c.so');
    }
    final staticArchive = file('lib/libmaplibre-native-c.a');
    if (staticArchive == null) {
      throw FormatException(
        '$name has no static archive lib/libmaplibre-native-c.a',
      );
    }
    return FfiPackage._(
      library: library,
      staticArchive: staticArchive,
      build: build ?? _describedBuild(file('artifact.json')) ?? name,
    );
  }

  FfiPackage._({
    required this.library,
    required this.staticArchive,
    required this.build,
  });

  final Uint8List library;
  final Uint8List staticArchive;

  /// The package's FFI build in messages.
  final String build;

  static String? _describedBuild(Uint8List? artifact) {
    if (artifact == null) return null;
    return switch (jsonDecode(utf8.decode(artifact))) {
      {'commit': final String commit} => 'commit $commit',
      _ => null,
    };
  }
}

/// The FFI build that `maplibre_ffi.lock` pins.
final class PinnedBuild {
  /// Reads the contents of `maplibre_ffi.lock`.
  factory PinnedBuild.read(String lock) {
    String value(String key) {
      final match = RegExp(
        '^$key="?(.*?)"?\\s*\$',
        multiLine: true,
      ).firstMatch(lock);
      if (match == null) {
        throw FormatException('maplibre_ffi.lock has no $key');
      }
      return match[1]!;
    }

    final isHosted = value('MAPLIBRE_FFI_PIN') == 'hosted';
    final checksum = value('MAPLIBRE_FFI_ANDROID_CHECKSUMS')
        .split(' ')
        .where((entry) => entry.startsWith('$_preset:'))
        .firstOrNull
        ?.substring(_preset.length + 1);
    if (isHosted && checksum == null) {
      throw const FormatException(
        'maplibre_ffi.lock has no checksum for $_preset',
      );
    }
    return PinnedBuild._(
      name: isHosted
          ? value('MAPLIBRE_FFI_HOSTED_TAG')
          : 'v${value('MAPLIBRE_FFI_VERSION')}',
      url: Uri.parse(
        '${value('MAPLIBRE_FFI_ASSETS_URL')}/'
        'maplibre-native-c-$_preset.tar.gz',
      ),
      checksum: checksum,
    );
  }

  PinnedBuild._({
    required this.name,
    required this.url,
    required this.checksum,
  });

  final String name;

  /// The URL of the build's package for `arm64-v8a`.
  final Uri url;

  /// The package's SHA-256, or null for a release pin, for which the lock has
  /// none.
  final String? checksum;

  /// Downloads the package and checks it.
  ///
  /// Throws an [HttpException] when the download fails, and a
  /// [FormatException] for a package that isn't the pinned build's.
  Future<FfiPackage> download() async {
    final bytes = await _get(url);
    if (checksum case final expected?) {
      final actual = sha256Hex(bytes);
      if (actual != expected) {
        throw FormatException(
          '$url has the SHA-256 $actual, '
          'but maplibre_ffi.lock expects $expected',
        );
      }
    }
    return FfiPackage.read(bytes, '$url', build: name);
  }
}

Future<Uint8List> _get(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP status ${response.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await response.forEach(bytes.add);
    return bytes.takeBytes();
  } on IOException catch (error) {
    throw HttpException("Can't download $url: $error");
  } finally {
    client.close(force: true);
  }
}
