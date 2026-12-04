#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#else
#import <Foundation/Foundation.h>
#endif
#import <CoreVideo/CoreVideo.h>

// The test instrumentation in MapTextureTesting.mm that the plugin calls.
void RecordReleased(CVPixelBufferRef buffer);
#if TARGET_OS_IOS
void MLTTakeArmedCensus();
#endif

#if TARGET_OS_OSX
// In MapigradePlugin.mm.
NSSet<NSWindow*>* MLTEngineWindows();
#endif
