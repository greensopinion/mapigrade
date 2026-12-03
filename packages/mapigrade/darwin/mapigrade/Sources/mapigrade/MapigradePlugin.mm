#import "MapigradePlugin.h"

#import "MapTextureRegistry.h"

#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif

#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <unordered_map>

#include "core/map_texture.h"

namespace {

// The texture registry of each engine that registered the plugin, by token.
// Dart's UI thread is the main thread only while Flutter merges the platform
// and UI threads, so a mutex guards the table. On macOS, which doesn't report
// that an engine detaches the plugin, the table holds the registry weakly, so
// that it doesn't keep a destroyed engine's registry alive. On iOS,
// `registrar.textures` doesn't keep the engine alive, and the token is removed
// when the engine detaches the plugin.
struct RegistryEntry {
#if TARGET_OS_OSX
  __weak NSObject<FlutterTextureRegistry>* registry;
#else
  NSObject<FlutterTextureRegistry>* registry;
#endif
};

std::mutex registries_mutex;
int64_t next_token = 1;

std::unordered_map<int64_t, RegistryEntry>& Registries() {
  static auto* registries = new std::unordered_map<int64_t, RegistryEntry>();
  return *registries;
}

int64_t AddRegistry(NSObject<FlutterTextureRegistry>* registry) {
  std::lock_guard lock(registries_mutex);
  int64_t token = next_token++;
  Registries()[token] = RegistryEntry{registry};
  return token;
}

#if TARGET_OS_IOS
void RemoveRegistry(int64_t token) {
  std::lock_guard lock(registries_mutex);
  Registries().erase(token);
}
#endif

}  // namespace

NSObject<FlutterTextureRegistry>* MLTTextureRegistryForEngine(int64_t engine) {
  std::lock_guard lock(registries_mutex);
  auto it = Registries().find(engine);
  return it == Registries().end() ? nil : it->second.registry;
}

#if TARGET_OS_IOS
// The census that map_texture_background_census_for_testing arms: its delay,
// or -1 when none is armed, and its result.
static std::mutex census_mutex;
static int64_t census_delay_ms = -1;
static bool census_taken = false;
static int64_t census_shared = 0;
static int64_t census_private = 0;
static std::string census_breakdown;

// Main thread, when the application enters the background: takes the armed
// census after its delay, in a background task that keeps the application
// from being suspended before.
static void MLTTakeArmedCensus() {
  int64_t delay_ms;
  {
    std::lock_guard lock(census_mutex);
    delay_ms = census_delay_ms;
    census_delay_ms = -1;
  }
  if (delay_ms < 0) return;
  UIApplication* app = [UIApplication sharedApplication];
  __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
  void (^end)(void) = ^{
    if (task == UIBackgroundTaskInvalid) return;
    [app endBackgroundTask:task];
    task = UIBackgroundTaskInvalid;
  };
  task = [app beginBackgroundTaskWithName:@"mapigrade memory census"
                        expirationHandler:end];
  dispatch_after(
      dispatch_time(DISPATCH_TIME_NOW, delay_ms * NSEC_PER_MSEC),
      dispatch_get_main_queue(), ^{
        int64_t shared = 0;
        int64_t private_bytes = 0;
        if (map_texture_memory_census_for_testing(&shared, &private_bytes) ==
            MAP_TEXTURE_OK) {
          std::lock_guard lock(census_mutex);
          census_taken = true;
          census_shared = shared;
          census_private = private_bytes;
          char* breakdown = map_texture_memory_census_breakdown_for_testing();
          census_breakdown = breakdown == nullptr ? "" : breakdown;
          free(breakdown);
        }
        end();
      });
}

// iOS doesn't allow GPU work in the background, and freezes a suspended app
// only while its shared memory is small, so the maps sleep when the app
// enters the background and wake before it enters the foreground, at the same
// points where Flutter's engine disables and enables its own GPU work (design
// D290 of the sleep-maps-when-hidden change). A memory warning asks the
// renderers to release cached resources. The notifications are posted on the
// main thread, and the observers run synchronously, so rendering has stopped
// before the app is suspended.
static void MLTSleep(NSNotification*) { map_texture::SetAllAsleep(true); }

static void MLTWake(NSNotification*) { map_texture::SetAllAsleep(false); }

static void MLTReduceMemoryUse(NSNotification*) {
  map_texture::ReduceAllMemoryUse();
}

static void MLTObserveApplicationLifecycle(void) {
  NSNotificationCenter* center = [NSNotificationCenter defaultCenter];
  [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                      object:nil
                       queue:nil
                  usingBlock:^(NSNotification* n) {
                    MLTSleep(n);
                    MLTTakeArmedCensus();
                  }];
  [center addObserverForName:UIApplicationWillEnterForegroundNotification
                      object:nil
                       queue:nil
                  usingBlock:^(NSNotification* n) { MLTWake(n); }];
  [center addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                      object:nil
                       queue:nil
                  usingBlock:^(NSNotification* n) { MLTReduceMemoryUse(n); }];
}
#endif

@implementation MapigradePlugin {
  int64_t _token;
#if TARGET_OS_OSX
  __weak NSObject<FlutterPluginRegistrar>* _registrar;
#endif
}

#if TARGET_OS_OSX
// The plugin instance of each engine, weakly.
static NSHashTable<MapigradePlugin*>* MLTPlugins() {
  static NSHashTable<MapigradePlugin*>* plugins =
      [NSHashTable weakObjectsHashTable];
  return plugins;
}

static bool app_hidden = false;

// The maps of an engine sleep while the application is hidden or the
// engine's window is minimized (design D290 of the sleep-maps-when-hidden
// change). Main thread.
static void MLTUpdateSleep() {
  for (MapigradePlugin* plugin in MLTPlugins().allObjects) {
    NSWindow* window = plugin->_registrar.view.window;
    bool asleep = app_hidden || (window != nil && window.isMiniaturized);
    map_texture::SetEngineAsleep(plugin->_token, asleep);
  }
}

// The window of every engine that registered the plugin. Main thread.
static NSSet<NSWindow*>* MLTEngineWindows() {
  NSMutableSet<NSWindow*>* windows = [NSMutableSet set];
  for (MapigradePlugin* plugin in MLTPlugins().allObjects) {
    NSWindow* window = plugin->_registrar.view.window;
    if (window != nil) [windows addObject:window];
  }
  return windows;
}

static void MLTObserveVisibility(void) {
  NSNotificationCenter* center = [NSNotificationCenter defaultCenter];
  for (NSNotificationName name in @[
         NSApplicationDidHideNotification, NSApplicationDidUnhideNotification
       ]) {
    [center addObserverForName:name
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification* n) {
                      app_hidden = [NSApp isHidden];
                      MLTUpdateSleep();
                    }];
  }
  for (NSNotificationName name in @[
         NSWindowDidMiniaturizeNotification,
         NSWindowDidDeminiaturizeNotification
       ]) {
    [center addObserverForName:name
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification*) { MLTUpdateSleep(); }];
  }
}
#endif

- (instancetype)initWithToken:(int64_t)token {
  self = [super init];
  if (self) _token = token;
  return self;
}

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
  MapigradePlugin* instance =
      [[MapigradePlugin alloc] initWithToken:AddRegistry(registrar.textures)];
  // The channel belongs to this engine, so Dart in this engine receives this
  // engine's token.
  FlutterMethodChannel* channel =
      [FlutterMethodChannel methodChannelWithName:@"mapigrade"
                                  binaryMessenger:registrar.messenger];
  [registrar addMethodCallDelegate:instance channel:channel];
#if TARGET_OS_IOS
  // Published, so that Flutter calls detachFromEngineForRegistrar: when it
  // deallocates the engine.
  [registrar publish:instance];
  // The lifecycle observers apply to every map in the process, so they are
  // registered once, whichever engine registers the plugin first.
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    MLTObserveApplicationLifecycle();
    // An app launched in the background, for example while the device is
    // locked, receives no did-enter-background notification, so its maps
    // start asleep here. The will-enter-foreground notification wakes them.
    if ([UIApplication sharedApplication].applicationState ==
        UIApplicationStateBackground) {
      MLTSleep(nil);
    }
  });
#else
  instance->_registrar = registrar;
  [MLTPlugins() addObject:instance];
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    MLTObserveVisibility();
  });
  // The engine's view may not be in a window yet; a window minimized later
  // reports it.
  if ([NSApp isHidden]) {
    app_hidden = true;
    MLTUpdateSleep();
  }
#endif
}

- (void)handleMethodCall:(FlutterMethodCall*)call result:(FlutterResult)result {
  if ([call.method isEqualToString:@"engineToken"]) {
    result(@(_token));
  } else {
    result(FlutterMethodNotImplemented);
  }
}

#if TARGET_OS_IOS
// Releases the maps that Dart in this engine created and didn't dispose.
// Maps of other engines are unaffected.
- (void)detachFromEngineForRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
  RemoveRegistry(_token);
  map_texture::DisposeEngineMaps(_token);
}
#endif

@end

#if TARGET_OS_OSX
extern "C" void map_texture_hide_for_testing(int32_t how) {
  NSSet<NSWindow*>* windows = MLTEngineWindows();
  if (how == 1) {
    for (NSWindow* window in windows) [window miniaturize:nil];
  } else if (how == 2) {
    [NSApp hide:nil];
  } else {
    [NSApp unhide:nil];
    for (NSWindow* window in windows) [window deminiaturize:nil];
  }
}
#else
extern "C" void map_texture_hide_for_testing(int32_t) {}
#endif

#if TARGET_OS_IOS
extern "C" void map_texture_background_census_for_testing(int64_t delay_ms) {
  std::lock_guard lock(census_mutex);
  census_delay_ms = delay_ms < 0 ? 0 : delay_ms;
  census_taken = false;
}

extern "C" int32_t map_texture_background_census_result_for_testing(
    int64_t* out_shared, int64_t* out_private) {
  if (out_shared == nullptr || out_private == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  std::lock_guard lock(census_mutex);
  if (!census_taken) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  *out_shared = census_shared;
  *out_private = census_private;
  return MAP_TEXTURE_OK;
}

extern "C" char* map_texture_background_census_breakdown_for_testing(void) {
  std::lock_guard lock(census_mutex);
  if (!census_taken) return nullptr;
  return strdup(census_breakdown.c_str());
}
#else
extern "C" void map_texture_background_census_for_testing(int64_t) {}

extern "C" int32_t map_texture_background_census_result_for_testing(
    int64_t*, int64_t*) {
  return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
}

extern "C" char* map_texture_background_census_breakdown_for_testing(void) {
  return nullptr;
}
#endif
