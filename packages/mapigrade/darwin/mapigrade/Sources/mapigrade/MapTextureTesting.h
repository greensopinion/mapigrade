#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#else
#import <Foundation/Foundation.h>
#endif
#import <CoreVideo/CoreVideo.h>

// The test instrumentation in MapTextureTesting.mm that the plugin calls.
void RecordReleased(CVPixelBufferRef buffer);
// Waits for the time that map_texture_set_texture_read_delay_for_testing set.
void DelayTextureRead();
#if TARGET_OS_OSX
// Adds `change` to the number of texture registrations.
void RecordRegistrations(int change);
#endif
#if TARGET_OS_IOS
void MLTTakeArmedCensus();
#endif

#if TARGET_OS_OSX
// In MapigradePlugin.mm.
NSSet<NSWindow*>* MLTEngineWindows();
#endif
