// The browser module of a page (design D453 of the add-web-map change): the
// backend, chosen when the first map is created, and the module of that
// backend, loaded once. Each map creates its own runtime from it, because a
// runtime has one set of header rules.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

import 'binding.dart';
import 'browser_modules.dart';

/// The browser modules of one backend, in `assets/web/<name>/`.
enum WebBackend {
  /// WebGPU.
  webgpu,

  /// WebGL2.
  webgl,
}

/// What the browser offers, for [webMapSupported] and the backend choice.
typedef WebCapabilities = ({bool gpu, bool webgl2});

/// For tests: when not null, [webCapabilities] returns this value.
WebCapabilities? webCapabilitiesOverride;

/// For tests: when not null, the user agent that [isWebKit] reads.
String? userAgentOverride;

/// For tests: when not null, whether the package has browser modules.
bool? browserModulesBundledOverride;

/// For tests: when not null, the URL of the directory of a backend's modules,
/// with a trailing slash, in place of the package's asset URL.
String Function(WebBackend backend)? moduleDirectoryOverride;

/// For tests: when not null, the backend that [chooseBackend] returns.
WebBackend? backendOverride;

/// For tests: when not null, the URL that `asset://<key>` resolves against,
/// with a trailing slash, in place of the web build's assets directory.
String? assetBaseOverride;

/// The URL of the web build's assets directory, with a trailing slash.
String get assetBase =>
    assetBaseOverride ??
    Uri.parse(web.document.baseURI)
        .resolve(ui_web.assetManager.getAssetUrl(''))
        .toString();

/// [url] with an `asset://<key>` at its start, or after `pmtiles://`, replaced
/// by the URL of the asset in the web build (design D455 of the add-web-map
/// change). The browser build of the library fails `asset://` URLs, and its
/// resource provider doesn't see them. The key stays as the URL spells it, so
/// that a template such as `{fontstack}` survives.
String resolveAssetUrl(String url) {
  const asset = 'asset://', pmtiles = 'pmtiles://';
  if (url.startsWith(asset)) return assetBase + url.substring(asset.length);
  if (url.startsWith('$pmtiles$asset')) {
    return pmtiles + resolveAssetUrl(url.substring(pmtiles.length));
  }
  return url;
}

/// [style], a decoded style, with every URL resolved by [resolveAssetUrl].
Object? resolveStyleAssets(Object? style) => switch (style) {
  final String s => resolveAssetUrl(s),
  final List<Object?> list => [for (final e in list) resolveStyleAssets(e)],
  final Map<String, Object?> map => {
    for (final MapEntry(:key, :value) in map.entries)
      key: resolveStyleAssets(value),
  },
  _ => style,
};

/// Whether the page has `navigator.gpu` and WebGL2.
WebCapabilities get webCapabilities =>
    webCapabilitiesOverride ??
    (
      gpu:
          web.window.navigator.has('gpu') &&
          web.window.navigator['gpu'] != null,
      webgl2: globalContext.has('WebGL2RenderingContext'),
    );

/// Whether a map can be created on this page: the package has browser modules,
/// and the browser has WebGPU or WebGL2.
bool get webMapSupported {
  if (!(browserModulesBundledOverride ?? browserModulesBundled)) return false;
  final capabilities = webCapabilities;
  return capabilities.gpu || capabilities.webgl2;
}

/// Whether the browser is Safari, or another browser on WebKit, as on iOS
/// and iPadOS, whose user agents name no Chrome.
bool isWebKit(String userAgent) =>
    userAgent.contains('AppleWebKit/') &&
    !userAgent.contains('Chrome/') &&
    !userAgent.contains('Chromium/');

/// The backend of this page: WebGPU when the browser gives an adapter and
/// isn't WebKit, whose WebGPU rendering has a defect of mln-rs, and WebGL2
/// otherwise.
Future<WebBackend> chooseBackend() async {
  final chosen = backendOverride;
  if (chosen != null) return chosen;
  final userAgent = userAgentOverride ?? web.window.navigator.userAgent;
  if (isWebKit(userAgent) || !webCapabilities.gpu) return WebBackend.webgl;
  try {
    final gpu = web.window.navigator['gpu']! as JSObject;
    final adapter = await gpu
        .callMethod<JSPromise<JSAny?>>('requestAdapter'.toJS)
        .toDart;
    return adapter == null ? WebBackend.webgl : WebBackend.webgpu;
  } on Object {
    return WebBackend.webgl;
  }
}

/// The URL of the directory of [backend]'s modules, with a trailing slash.
String moduleDirectory(WebBackend backend) {
  final override = moduleDirectoryOverride;
  if (override != null) return override(backend);
  final asset = ui_web.assetManager.getAssetUrl(
    'packages/mapigrade/assets/web/${backend.name}/',
  );
  return Uri.parse(web.document.baseURI).resolve(asset).toString();
}

/// The browser module that the page loaded.
class WebModule {
  WebModule._(this.backend, this.binding);

  /// The backend of every map of the page.
  final WebBackend backend;

  /// The bundled binding.
  final BindingModule binding;
}

Future<WebModule>? _loading;

/// For tests: the times [loadWebModule] has loaded a module.
int moduleLoadsForTesting = 0;

/// The page's browser module, loaded by the first call. A failed load is
/// thrown, and the next call loads again.
Future<WebModule> loadWebModule() =>
    _loading ??= _load().catchError((Object error) {
      _loading = null;
      throw error;
    });

/// For tests: forgets the loaded module, so that the next map loads one.
void resetWebModuleForTesting() => _loading = null;

Future<WebModule> _load() async {
  final backend = await chooseBackend();
  final directory = Uri.parse(moduleDirectory(backend));
  moduleLoadsForTesting++;
  final binding = await importBinding(
    directory.resolve('binding.js').toString(),
  );
  await binding
      .loadModule(directory.resolve('maplibre_native_ffi.js').toString())
      .toDart;
  return WebModule._(backend, binding);
}
