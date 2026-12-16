// The API test of the package-api spec (design D70 of the public-api change,
// D229 and D230 of the split-mapigrade-package change): what the main library
// exports, the naming rule for exported names, the class modifiers of
// exported classes, and which libraries of mapigrade lib/ imports. Adding API
// requires editing `expectedNames`.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const mainLibrary = 'package:flutter_mapigrade/flutter_mapigrade.dart';
const experimentalLibrary = 'package:flutter_mapigrade/experimental.dart';

const expectedExperimentalNames = {'ExperimentalMapOptions'};

/// The names that flutter_mapigrade declares; the others are mapigrade's.
const ownNames = {'MapigradeLayer', 'LayerAlignment'};

const expectedNames = {
  'MapigradeLayer',
  'LayerAlignment',
  'MapigradeException',
  'MapigradeLoadException',
  'MapigradeRenderException',
  'MapigradeCreateException',
  'MapigradeQueryException',
  'MapigradeStyle',
  'MapigradeStyleException',
  'MapigradeStyleFailure',
  'HttpHeaderRule',
  'MapigradeMetrics',
  'MapigradeMetricsSnapshot',
  'MapigradeController',
  'MapigradeAttribution',
  'QueriedFeature',
  'MapigradePolyline',
  'MapigradePolylineLayer',
  'OverlayPlacement',
  'MapigradeStyleOverlay',
  'OverlaySource',
  'OverlayStyleImage',
  'MapigradeOverlayException',
  'MapigradeOverlayFailure',
  'StyleSource',
};

/// Names that `flutter_map` uses for its own types. Exported names must not
/// start with them, except names that start with `Mapigrade`.
const reservedPrefixes = [
  'Map',
  'Camera',
  'Tile',
  'Marker',
  'Polyline',
  'Polygon',
];
const allowedPrefix = 'Mapigrade';

/// Libraries whose exported names the main library doesn't export.
const otherLibraries = [
  'package:flutter_map/flutter_map.dart',
  'package:latlong2/latlong.dart',
  'package:flutter/widgets.dart',
  'package:flutter/material.dart',
];

/// Abstract final, so that applications can't extend it and a new subclass is
/// a compatible change (design D68); every other exported class is final.
const abstractFinalClasses = {'MapigradeException'};

/// The Dart SDK of the Flutter SDK that runs the test. The analyzer's default
/// is the SDK of the running executable, which under `flutter test` is
/// `flutter_tester`, not a Dart SDK.
String dartSdkPath() {
  if (Platform.environment['FLUTTER_ROOT'] case final root?) {
    return p.join(root, 'bin', 'cache', 'dart-sdk');
  }
  for (
    var dir = p.dirname(Platform.resolvedExecutable);
    dir != p.dirname(dir);
    dir = p.dirname(dir)
  ) {
    if (p.basename(dir) == 'cache' &&
        Directory(p.join(dir, 'dart-sdk')).existsSync()) {
      return p.join(dir, 'dart-sdk');
    }
  }
  throw StateError('no Dart SDK found above ${Platform.resolvedExecutable}');
}

void main() {
  final packageRoot = p.normalize(Directory.current.absolute.path);
  late AnalysisContext context;
  late LibraryElement library;
  late LibraryElement experimental;

  setUpAll(() async {
    context = AnalysisContextCollection(
      includedPaths: [packageRoot],
      sdkPath: dartSdkPath(),
    ).contextFor(packageRoot);
    Future<LibraryElement> load(String uri) async =>
        (await context.currentSession.getLibraryByUri(
          uri,
        ) as LibraryElementResult).element;
    library = await load(mainLibrary);
    experimental = await load(experimentalLibrary);
  });

  Map<String, Element> exportsOf(LibraryElement library) => {
    for (final MapEntry(:key, :value)
        in library.exportNamespace.definedNames2.entries)
      // A setter is listed as `name=`.
      key.endsWith('=') ? key.substring(0, key.length - 1) : key: value,
  };

  /// The exports of the main and the experimental library.
  Map<String, Element> allExports() => {
    ...exportsOf(library),
    ...exportsOf(experimental),
  };

  test('the experimental library re-exports exactly the declaration of '
      'mapigrade\'s experimental library', () async {
    final exports = exportsOf(experimental);
    expect(exports.keys.toSet(), expectedExperimentalNames);
    final result = await context.currentSession.getLibraryByUri(
      'package:mapigrade/experimental.dart',
    );
    final mapigrade = exportsOf((result as LibraryElementResult).element);
    for (final name in expectedExperimentalNames) {
      expect(identical(mapigrade[name], exports[name]), isTrue, reason: name);
    }
  });

  test('the main library exports exactly the names of the spec', () {
    final names = exportsOf(library).keys.toSet();
    expect(
      names.difference(expectedNames),
      isEmpty,
      reason:
          'exported but not in the spec (add to expectedNames only with '
          'a decision to add API)',
    );
    expect(
      expectedNames.difference(names),
      isEmpty,
      reason: 'in the spec but not exported',
    );
  });

  test(
    'the shared names are the declarations that mapigrade exports',
    () async {
      final result = await context.currentSession.getLibraryByUri(
        'package:mapigrade/mapigrade.dart',
      );
      final mapigrade = exportsOf((result as LibraryElementResult).element);
      final violations = <String>[];
      for (final MapEntry(key: name, :value) in exportsOf(library).entries) {
        if (ownNames.contains(name)) continue;
        if (!identical(mapigrade[name], value)) {
          violations.add('$name is not the declaration that mapigrade exports');
        }
      }
      expect(violations, isEmpty);
    },
  );

  test('no class of lib/ extends, implements or mixes in a type of '
      'mapigrade', () async {
    final violations = <String>[];
    for (final file
        in Directory(p.join(packageRoot, 'lib'))
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final result = await context.currentSession.getResolvedLibrary(file.path);
      if (result is! ResolvedLibraryResult) continue;
      for (final element in result.element.classes) {
        for (final supertype in element.allSupertypes) {
          final uri = supertype.element.library.uri.toString();
          if (uri.startsWith('package:mapigrade/')) {
            violations.add(
              '${element.name} has the supertype ${supertype.element.name} of $uri',
            );
          }
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('lib/ imports mapigrade only through its main library, its '
      'experimental library and src/integration.dart', () {
    const allowed = {
      'package:mapigrade/mapigrade.dart',
      'package:mapigrade/experimental.dart',
      'package:mapigrade/src/integration.dart',
    };
    final violations = <String>[];
    for (final file
        in Directory(p.join(packageRoot, 'lib'))
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final unit = (context.currentSession.getParsedUnit(
        file.path,
      ) as ParsedUnitResult).unit;
      for (final directive in unit.directives.whereType<NamespaceDirective>()) {
        final uri = directive.uri.stringValue ?? '';
        if (uri.startsWith('package:mapigrade/') && !allowed.contains(uri)) {
          violations.add(
            '${p.relative(file.path, from: packageRoot)} imports $uri',
          );
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('every export directive of both libraries has a show list', () {
    final withoutShow = [
      for (final file in ['flutter_mapigrade.dart', 'experimental.dart'])
        for (final directive in (context.currentSession.getParsedUnit(
          p.join(packageRoot, 'lib', file),
        ) as ParsedUnitResult).unit.directives.whereType<ExportDirective>())
          if (!directive.combinators.any((c) => c is ShowCombinator))
            '$file: ${directive.uri.stringValue}',
    ];
    expect(
      withoutShow,
      isEmpty,
      reason: 'each export directive must list the names it exports',
    );
  });

  test('exported names follow the naming rule', () async {
    final violations = <String>[];
    for (final name in allExports().keys) {
      for (final prefix in reservedPrefixes) {
        if (name.startsWith(prefix) && !name.startsWith(allowedPrefix)) {
          violations.add(
            '$name starts with $prefix, which flutter_map uses for its own '
            'types',
          );
        }
      }
    }
    for (final uri in otherLibraries) {
      final result = await context.currentSession.getLibraryByUri(uri);
      final other = exportsOf((result as LibraryElementResult).element);
      for (final name in allExports().keys) {
        if (other.containsKey(name)) {
          violations.add('$name is also exported by $uri');
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('exported widgets start with $allowedPrefix', () {
    final violations = [
      for (final MapEntry(key: name, :value) in allExports().entries)
        if (value is ClassElement &&
            value.allSupertypes.any(
              (t) =>
                  t.element.name == 'Widget' &&
                  t.element.library.uri.toString() ==
                      'package:flutter/src/widgets/framework.dart',
            ) &&
            !name.startsWith(allowedPrefix))
          '$name is a widget whose name doesn\'t start with $allowedPrefix',
    ];
    expect(violations, isEmpty);
  });

  test('exported classes are closed to applications', () {
    final violations = <String>[];
    for (final MapEntry(key: name, :value) in allExports().entries) {
      // Applications can't extend or implement an enum.
      if (value is EnumElement) continue;
      if (value is! ClassElement) {
        violations.add('$name is not a class');
        continue;
      }
      final abstractFinal = abstractFinalClasses.contains(name);
      if (!value.isFinal || value.isAbstract != abstractFinal) {
        violations.add(
          '$name must be ${abstractFinal ? 'abstract final' : 'final'}',
        );
      }
    }
    expect(violations, isEmpty);
  });

  test('lib/ has no library outside lib/src/ other than the main and the '
      'experimental library', () {
    final files = [
      for (final file
          in Directory(p.join(packageRoot, 'lib'))
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart')))
        p.relative(file.path, from: packageRoot),
    ];
    expect(
      files.where((f) => !p.isWithin('lib/src', f)),
      unorderedEquals(['lib/flutter_mapigrade.dart', 'lib/experimental.dart']),
    );
  });
}
