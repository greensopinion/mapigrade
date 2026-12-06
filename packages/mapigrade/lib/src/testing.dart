/// The internal types and test hooks that the test harness uses. Not API: it
/// may change in any version, and the naming rule for exported names doesn't
/// apply to it.
library;

export 'camera_projection.dart' show ViewCamera;
export 'texture/map_texture_controller.dart'
    show
        CameraSettled,
        CameraTransitionEnded,
        FrameCamera,
        LoadingFailed,
        MapCamera,
        MapEvent,
        MapIdle,
        MapTextureController,
        MapTextureDisposedException,
        MapTextureException,
        MapTextureStats,
        OverlayFailed,
        RenderError,
        StyleLoaded;
export 'map/mapigrade_frame.dart' show MapigradeFrameInternals;
export 'map/mapigrade_map.dart' show MapigradeMapState;
export 'map/markers.dart' show RenderMapigradeMarkers;
export 'texture/map_texture_view.dart' show MapTextureView;
export 'texture/native_library.dart' show nativeLibraryAvailableOverride;
export 'texture/test_hooks.dart'
    show
        armBackgroundCensusForTesting,
        backgroundCensusBreakdownForTesting,
        backgroundCensusForTesting,
        HideForTesting,
        hideForTesting,
        memoryCensusForTesting,
        memoryFootprintForTesting,
        processThreadCount,
        processThreadNamesForTesting,
        reduceMemoryUseForTesting,
        releasedBuffersForTesting,
        resetReleasedBuffersForTesting,
        setAsleepForTesting,
        setRenderAheadForTesting,
        setRenderingPausedForTesting,
        setWakeFullFrameTimeoutForTesting,
        thermalStateForTesting,
        waitForReleasesForTesting;
