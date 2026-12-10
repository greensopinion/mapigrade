// The web entry of the plugin in pubspec.yaml makes the generated web plugin
// registrant call registerWith(), so applications need no code for the notices
// to appear in showLicensePage.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'third_party_notices.dart';

/// Registers the notices of the browser modules that the web build contains.
abstract final class MapigradeWebNotices {
  /// Called by the generated web plugin registrant before `main`.
  static void registerWith(Registrar registrar) =>
      registerWebNotices(rootBundle);
}

/// Adds one license entry per notice file of the browser modules in [bundle].
void registerWebNotices(
  AssetBundle bundle, {
  Future<List<String>> Function(AssetBundle bundle) keys = webNoticeKeys,
}) {
  LicenseRegistry.addLicense(() => thirdPartyNotices(bundle, keys: keys));
}
