// The C ABI that Dart binds with @Native.
//
// Every function takes the handle returned by map_texture_create(). Commands
// only queue work for the map thread and return without waiting for a frame.
// Calls with a disposed or unknown handle return MAP_TEXTURE_ERROR_DISPOSED.
#ifndef MAP_TEXTURE_API_H
#define MAP_TEXTURE_API_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MAP_TEXTURE_EXPORT __attribute__((visibility("default"), used))

enum {
  // map_texture_select_newest(): no finished frame that Dart hasn't chosen,
  // and no choice was recorded.
  MAP_TEXTURE_NOT_SELECTED = 1,
  MAP_TEXTURE_OK = 0,
  MAP_TEXTURE_ERROR_DISPOSED = -1,
  MAP_TEXTURE_ERROR_INVALID_ARGUMENT = -2,
  MAP_TEXTURE_ERROR_CREATE_FAILED = -3,
};

enum {
  MAP_TEXTURE_EVENT_STYLE_LOADED = 0,
  MAP_TEXTURE_EVENT_LOADING_FAILED = 1,
  MAP_TEXTURE_EVENT_RENDER_ERROR = 2,
  MAP_TEXTURE_EVENT_IDLE = 3,
  MAP_TEXTURE_EVENT_FRAME_DISPLAYED = 4,
  // A frame has finished rendering into a display slot, and Dart may choose
  // it with map_texture_select_newest().
  MAP_TEXTURE_EVENT_FRAME_READY = 5,
  // The result of map_texture_query_rendered_features().
  MAP_TEXTURE_EVENT_QUERY_RESULT = 6,
  // A camera command of map_texture_camera_command() or
  // map_texture_fit_bounds() ended: `request_id` is the command's, and
  // `status` its MAP_TEXTURE_OUTCOME_*.
  MAP_TEXTURE_EVENT_CAMERA_TRANSITION_ENDED = 7,
  // A map that owns its camera: no gesture, glide, snap or camera transition
  // moves the camera any more. A frame shows the camera at rest once its
  // `map_update_generation` is at least the event's.
  MAP_TEXTURE_EVENT_CAMERA_SETTLED = 8,
  // The result of map_texture_style_set() or map_texture_style_get().
  MAP_TEXTURE_EVENT_STYLE_RESULT = 9,
  // The attribution texts of the loaded style's sources changed. `message` is
  // a JSON array of the non-empty texts, in the order in which the map lists
  // its sources.
  MAP_TEXTURE_EVENT_ATTRIBUTION = 10,
  // An overlay doesn't fit the loaded style, or MapLibre rejected a source,
  // layer or image of it. `status` is a MAP_TEXTURE_OVERLAY_*, `id` the
  // source, layer, image or placement layer ID concerned, and `message`
  // describes the failure, with MapLibre's diagnostic for
  // MAP_TEXTURE_OVERLAY_REJECTED. Each failure other than a rejection is sent
  // once for each style load.
  MAP_TEXTURE_EVENT_OVERLAY_FAILED = 11,
  // A map that owns its camera: a gesture or its glide moved the camera to or
  // across a notch. `notch_axis` is the mln_camera_axis, `notch_kind` the
  // notch's kind and `notch_value` its value, in zoom levels or degrees.
  MAP_TEXTURE_EVENT_NOTCH = 12,
};

// Why an overlay failed.
enum {
  // The style has a source, layer or image with an ID of the overlay; the
  // map adds nothing of the overlay.
  MAP_TEXTURE_OVERLAY_ID_CONFLICT = 0,
  // A layer of the overlay names a source that neither the style nor an
  // overlay has; the map adds none of the overlay's layers.
  MAP_TEXTURE_OVERLAY_SOURCE_MISSING = 1,
  // The style has no layer with the ID of the overlay's placement; the map
  // adds the overlay's layers above all style layers.
  MAP_TEXTURE_OVERLAY_ANCHOR_MISSING = 2,
  // MapLibre rejected a source, layer or image of the overlay, or the data of
  // a GeoJSON source. Except for data, the map removes the overlay until it
  // changes or a style loads.
  MAP_TEXTURE_OVERLAY_REJECTED = 3,
};

// What map_texture_style_set() and map_texture_style_get() act on: a root
// property, a property of a style layer, or a global-state property of the
// loaded style.
enum {
  MAP_TEXTURE_STYLE_ROOT = 0,
  MAP_TEXTURE_STYLE_LAYER = 1,
  MAP_TEXTURE_STYLE_GLOBAL_STATE = 2,
};

// How a camera command ended; mln_camera_transition_outcome.
enum {
  MAP_TEXTURE_OUTCOME_COMPLETED = 0,
  MAP_TEXTURE_OUTCOME_CANCELLED = 1,
  MAP_TEXTURE_OUTCOME_CLOSED = 2,
  MAP_TEXTURE_OUTCOME_REPLACED = 3,
};

// What moved the camera last before a frame; mln_camera_change_source.
enum {
  MAP_TEXTURE_CAMERA_SOURCE_COMMAND = 0,
  MAP_TEXTURE_CAMERA_SOURCE_GESTURE = 1,
  MAP_TEXTURE_CAMERA_SOURCE_MOMENTUM = 2,
};

// The fields of a map_texture_camera that a command sets; the bits of
// mln_camera_option_field.
#define MAP_TEXTURE_CAMERA_CENTER 1
#define MAP_TEXTURE_CAMERA_ZOOM 2
#define MAP_TEXTURE_CAMERA_BEARING 4
#define MAP_TEXTURE_CAMERA_PITCH 8
#define MAP_TEXTURE_CAMERA_CENTER_ALTITUDE 16
#define MAP_TEXTURE_CAMERA_FOCUS 32
#define MAP_TEXTURE_CAMERA_ROLL 128
#define MAP_TEXTURE_CAMERA_FIELD_OF_VIEW 256

// A camera with the fields of mln_camera, in its conventions. The focus is
// mln_focus: each fraction is between 0 and 1.
typedef struct map_texture_camera {
  int32_t fields;
  double latitude;
  double longitude;
  double center_altitude;
  double focus_x;
  double focus_y;
  double zoom;
  double bearing;
  double pitch;
  double roll;
  double field_of_view;
} map_texture_camera;

// The limits of a map that owns its camera, as in mln_map_options. With
// `has_bounds` zero the center isn't limited.
typedef struct map_texture_limits {
  double min_zoom;
  double max_zoom;
  double min_pitch;
  double max_pitch;
  int32_t has_bounds;
  double south;
  double west;
  double north;
  double east;
} map_texture_limits;

// The fields of a map_texture_fit that a fit sets. They aren't the bits of
// mln_camera_fit_option_field, which the core translates them to.
#define MAP_TEXTURE_FIT_PADDING 1
#define MAP_TEXTURE_FIT_BEARING 2
#define MAP_TEXTURE_FIT_PITCH 4

// The area and options of map_texture_fit_bounds(). `fields` has the
// MAP_TEXTURE_FIT_* bits of the fields it sets. The area fits inside the map
// less the padding, in logical pixels, centered in what remains. The camera's
// focus after the fit is the middle of what remains.
typedef struct map_texture_fit {
  double south;
  double west;
  double north;
  double east;
  int32_t fields;
  double padding_top;
  double padding_left;
  double padding_bottom;
  double padding_right;
  double bearing;
  double pitch;
} map_texture_fit;

// The camera fields that a frame was rendered with besides the center, zoom
// and bearing, the matrix it drew the map with, and what moved its camera.
typedef struct map_texture_frame_view {
  double pitch;
  double center_altitude;
  double focus_x;
  double focus_y;
  double roll;
  double field_of_view;
  // mln_frame_transform.matrix, column-major: the 16 doubles of columns x, y,
  // z and w in order. All zero for a frame that rendered nothing.
  double matrix[16];
  // An mln_clip_depth_range.
  int32_t clip_depth_range;
  // A MAP_TEXTURE_CAMERA_SOURCE_*: the source of the last camera change that
  // the runtime reported before the frame finished.
  int32_t camera_source;
  // mln_render_frame_result.map_update_generation.
  int64_t map_update_generation;
  // mln_frame_transform.globe: 1 if the frame drew the map as a globe, alone
  // or blending into Mercator, in which case `matrix` is the Mercator one and
  // doesn't place points on the globe; else 0.
  int32_t globe;
} map_texture_frame_view;

// An event for Dart. The receiver frees it with map_texture_event_free().
typedef struct map_texture_event {
  int64_t handle;
  int32_t type;
  // Set for MAP_TEXTURE_EVENT_FRAME_DISPLAYED and MAP_TEXTURE_EVENT_FRAME_READY:
  // the frame and the camera and size it was rendered with.
  int64_t frame_id;
  double latitude;
  double longitude;
  double zoom;
  double bearing;
  int32_t physical_width;
  int32_t physical_height;
  double scale_factor;
  // Set for MAP_TEXTURE_EVENT_FRAME_DISPLAYED. On macOS and iOS: the time at
  // which Flutter took the frame for display, in microseconds on the clock of
  // Flutter's FrameTiming. On Android, the event is sent when Dart first
  // chooses the frame, and this is -1 (no display time).
  int64_t display_time_us;
  // Set for MAP_TEXTURE_EVENT_FRAME_DISPLAYED and MAP_TEXTURE_EVENT_FRAME_READY:
  // the display slot that holds the frame, and the sequence number of the
  // camera update the frame was rendered with (the `seq` of
  // map_texture_set_camera(), or 0 before the first).
  int32_t slot;
  int64_t seq;
  // Set for MAP_TEXTURE_EVENT_LOADING_FAILED, MAP_TEXTURE_EVENT_RENDER_ERROR,
  // MAP_TEXTURE_EVENT_QUERY_RESULT and MAP_TEXTURE_EVENT_ATTRIBUTION, and for MAP_TEXTURE_EVENT_STYLE_RESULT
  // as map_texture_style_get() describes; otherwise null. UTF-8,
  // null-terminated.
  char* message;
  // Set for MAP_TEXTURE_EVENT_QUERY_RESULT: the query's `request_id`, and its
  // status. With status 0, `message` is a JSON array with one object per
  // feature: {"feature": <GeoJSON Feature>, "source": <source ID>,
  // "sourceLayer": <source-layer ID or null>, "state": <feature state>}.
  // Otherwise status is the failing mln_status, and `message` describes the
  // failure. Set for MAP_TEXTURE_EVENT_STYLE_RESULT as
  // map_texture_style_set() describes.
  int64_t request_id;
  int32_t status;
  // Set for MAP_TEXTURE_EVENT_FRAME_DISPLAYED and MAP_TEXTURE_EVENT_FRAME_READY.
  // For MAP_TEXTURE_EVENT_CAMERA_SETTLED, only `view.map_update_generation`.
  map_texture_frame_view view;
  // Set for MAP_TEXTURE_EVENT_OVERLAY_FAILED; otherwise null. UTF-8,
  // null-terminated.
  char* id;
  // Set for MAP_TEXTURE_EVENT_NOTCH.
  int32_t notch_axis;
  int32_t notch_kind;
  double notch_value;
} map_texture_event;

// The members of Dart_CObject (dart_native_api.h in the Dart SDK) that the
// core posts. `reserved` gives the union the size of Dart_CObject's on 64-bit
// targets.
enum {
  MAP_TEXTURE_DART_COBJECT_NULL = 0,   // Dart_CObject_kNull
  MAP_TEXTURE_DART_COBJECT_INT64 = 3,  // Dart_CObject_kInt64
};

typedef struct map_texture_dart_cobject {
  int32_t type;
  union {
    int64_t as_int64;
    void* reserved[5];
  } value;
} map_texture_dart_cobject;

// Dart_PostCObject, which Dart passes as NativeApi.postCObject. Returns
// non-zero if the message was posted.
typedef int8_t (*map_texture_post_cobject)(int64_t port,
                                           map_texture_dart_cobject* message);

// A frame that map_texture_select_newest() chose: the frame, the display slot
// that holds it, the camera and size it was rendered with, and the sequence
// number of the camera update it was rendered with.
typedef struct map_texture_frame {
  int64_t frame_id;
  int32_t slot;
  int64_t seq;
  double latitude;
  double longitude;
  double zoom;
  double bearing;
  int32_t physical_width;
  int32_t physical_height;
  double scale_factor;
  map_texture_frame_view view;
  // 1 if choosing the frame displays it, as on Android, where the map sends
  // no event for the choice and Dart reports the frame as displayed (design
  // D580 of the post-events-without-isolate-entry change); else 0.
  int32_t displayed;
} map_texture_frame;

typedef struct map_texture_stats {
  int64_t rendered_frames;
  // Renders deferred because no display slot was free.
  int64_t skipped_renders;
  // Renders deferred because Dart hadn't chosen the latest finished frame yet
  // (macOS and iOS).
  int64_t waits_for_display;
  int64_t render_update_count;
  int64_t render_update_total_ns;
  int64_t render_update_max_ns;
  // GPU copies of the render texture into a buffer, including the wait for
  // completion. Always 0 for a copy-free map.
  int64_t copy_count;
  int64_t copy_total_ns;
  int64_t copy_max_ns;
  // Frames given to Flutter for display. On macOS and iOS: frames that
  // Flutter took for display. On Android: frames that Dart chose.
  int64_t presented_frames;
  // MLN_RUNTIME_EVENT_MAP_RENDER_UPDATE_AVAILABLE events received.
  int64_t render_update_available_events;
  // Rendered frames after which the renderer reported needs_repaint.
  int64_t needs_repaint_frames;
  // Renders deferred because rendering was paused, for example while an iOS
  // app is in the background.
  int64_t paused_renders;
  // Calls to mln_map_reduce_memory_use() that succeeded.
  int64_t memory_reductions;
  // Time from one render_update start to the next, counted when the two are
  // less than 100 ms apart (continuous rendering).
  int64_t frame_cycle_count;
  int64_t frame_cycle_total_ns;
  // Time from publishing a frame until Flutter takes it (Present), or on
  // Android until Dart chooses it.
  int64_t pickup_wait_count;
  int64_t pickup_wait_total_ns;
  // Time from Dart choosing the latest frame until the next render_update
  // starts, counted when that render waited for Dart to choose it.
  int64_t present_to_render_count;
  int64_t present_to_render_total_ns;
  // Renders started before Dart had chosen the latest frame.
  int64_t render_ahead_frames;
  // Renders deferred until one display refresh interval after the start of
  // the previous render (Android).
  int64_t interval_waits;
  // The most display slots in use (rendering, queued, ready or held) at
  // once.
  int64_t max_slots_in_use;
  // Time from map_texture_set_camera() until the frame-ready event of the
  // first frame rendered with that camera, counted once per camera. A camera
  // that a later one replaced before the map thread applied it isn't counted.
  int64_t camera_latency_count;
  int64_t camera_latency_total_ns;
  int64_t camera_latency_max_ns;
  // Sleeps that the map thread applied, and render sessions it attached
  // (design D294 of the sleep-maps-when-hidden change).
  int64_t sleeps;
  int64_t session_attachments;
  // Partial frames that the map thread didn't publish after wakes, and wakes
  // whose hold of partial frames ended at its deadline (design D306 of the
  // full-frame-after-wake change).
  int64_t wake_partial_frames_held;
  int64_t wake_timeouts;
} map_texture_stats;

// Creates a map that renders at `pixel_ratio` and starts its map thread. The
// map registers its Flutter textures with the engine of the token `engine`,
// which the plugin gave to Dart over the channel `mapigrade`.
// With `copy_free` non-zero (what the Dart API passes by default), MapLibre
// renders each frame directly into a free display buffer; otherwise it renders
// into one render texture, and each frame is copied on the GPU into a free
// display buffer. On Android every map renders directly into the display
// buffers, and `copy_free` has no effect. The map sends each event from any
// thread with `post_cobject` to the native port `event_port`, as a
// MAP_TEXTURE_DART_COBJECT_INT64 message with the address of a
// map_texture_event, which the receiver frees with map_texture_event_free().
// Posting enters no isolate, so it doesn't wait for Dart (design D578 of the
// post-events-without-isolate-entry change). map_texture_dispose() posts a
// MAP_TEXTURE_DART_COBJECT_NULL message after the map's last event (D579).
//
// `header_strings` holds, for each of `rule_count` HTTP header rules, its URL
// glob and `header_counts[i]` name and value pairs.
//
// With `initial_camera` null, Dart owns the camera and sets it with
// map_texture_set_camera(). Otherwise the map owns its camera (design D235):
// it starts at the fields of `initial_camera` that its `fields` sets, within
// `limits` (which must then be non-null), and only camera commands and the
// gesture recognizer move it; map_texture_set_camera() is then refused.
//
// With a non-empty `user_agent`, the map sends it as the User-Agent header of
// each HTTP request whose header rule sets none; with null or an empty
// string, it sends MapLibre's default.
//
// With `terrain_drape_memory_limit` of 0 or more, the map limits the GPU
// memory of its terrain's drapes to that many bytes; with a negative value it
// has no limit.
//
// Returns a handle (> 0) or a negative MAP_TEXTURE_ERROR_* value. On failure
// `*out_error`, if non-null, is a message to free with
// map_texture_string_free().
MAP_TEXTURE_EXPORT int64_t map_texture_create(
    int64_t engine, double pixel_ratio, int32_t copy_free, int64_t event_port,
    map_texture_post_cobject post_cobject,
    const char* const* header_strings, const int32_t* header_counts,
    int32_t rule_count, const char* user_agent,
    const map_texture_camera* initial_camera,
    const map_texture_limits* limits, int64_t terrain_drape_memory_limit,
    char** out_error);

// Frees a string returned by map_texture_create().
MAP_TEXTURE_EXPORT void map_texture_string_free(char* string);

// Sets the maximum size in bytes of the tile cache for maps created after the
// call. Maps that already exist keep their maximum size. Without a call, maps
// use MapLibre's default of 50 MiB. Returns 0, or
// MAP_TEXTURE_ERROR_INVALID_ARGUMENT for a negative size.
MAP_TEXTURE_EXPORT int32_t map_texture_set_maximum_cache_size(int64_t bytes);

// Writes the Flutter texture id of each display slot, at most `capacity`, to
// `out_ids` and returns the number of slots (4 on macOS and iOS; 6 on
// Android, which share one texture id), or a negative error.
MAP_TEXTURE_EXPORT int32_t map_texture_texture_ids(int64_t handle,
                                                   int64_t* out_ids,
                                                   int32_t capacity);

// Platform thread. Dart chooses, for the Flutter frame it builds, the newest
// finished frame that it hasn't chosen. Marks the frame's texture available,
// or on Android gives the frame's image to the texture, before the Flutter
// frame is rasterized, writes the frame to `out` and returns MAP_TEXTURE_OK;
// Dart then displays the slot's texture. Returns MAP_TEXTURE_NOT_SELECTED and
// records nothing if no such frame is finished; Dart then keeps displaying the
// frame it chose before.
MAP_TEXTURE_EXPORT int32_t map_texture_select_newest(int64_t handle,
                                                     map_texture_frame* out);

MAP_TEXTURE_EXPORT int32_t map_texture_load_style_url(int64_t handle,
                                                      const char* url);
MAP_TEXTURE_EXPORT int32_t map_texture_load_style_json(int64_t handle,
                                                       const char* json);
// Sets the camera of a map whose camera Dart owns. `seq` identifies the
// update; frames rendered with it report it. Returns
// MAP_TEXTURE_ERROR_INVALID_ARGUMENT for a map that owns its camera.
MAP_TEXTURE_EXPORT int32_t map_texture_set_camera(int64_t handle,
                                                  double latitude,
                                                  double longitude,
                                                  double zoom, double bearing,
                                                  int64_t seq);

// Camera commands of a map that owns its camera (design D236), ordered with
// the other commands. Each returns MAP_TEXTURE_ERROR_INVALID_ARGUMENT for a
// map whose camera Dart owns, or for invalid arguments.
//
// Moves the camera to the fields of `camera` that its `fields` sets: `mode`
// 0 jumps, 1 eases and 2 flies, over `duration_ms`, or MapLibre's duration
// when it is negative. The command's end is reported as one
// MAP_TEXTURE_EVENT_CAMERA_TRANSITION_ENDED with `request_id`.
MAP_TEXTURE_EXPORT int32_t map_texture_camera_command(
    int64_t handle, int64_t request_id, int32_t mode,
    const map_texture_camera* camera, double duration_ms);
// Moves the camera to fit `fit`'s area, as map_texture_camera_command() does.
// Padding that leaves no room for the area ends the command as cancelled.
MAP_TEXTURE_EXPORT int32_t map_texture_fit_bounds(int64_t handle,
                                                  int64_t request_id,
                                                  int32_t mode,
                                                  const map_texture_fit* fit,
                                                  double duration_ms);
// Stops every running camera transition; each ends as cancelled.
MAP_TEXTURE_EXPORT int32_t map_texture_cancel_transitions(int64_t handle);
// Replaces the camera limits; a camera outside them moves inside.
MAP_TEXTURE_EXPORT int32_t map_texture_set_limits(
    int64_t handle, const map_texture_limits* limits);

// The gesture recognizer of a map that owns its camera (designs D237 and
// D240), which moves the camera with camera commands of its own. Any thread
// may call these, and none waits for the map thread. A map has at most one
// recognizer, from map_texture_gesture_create() until the map is disposed.

// The options of the recognizer. A part that isn't enabled doesn't move the
// camera. With `glides` on, a positive `half_life_ms` replaces the half-life
// of each part that the FFI glides by friction, and 0 keeps the FFI's
// momentum (designs D561 and D562 of the adopt-ffi-0-202612-5 change). A zoom
// of 0 for `double_tap_zoom` or `two_finger_tap_zoom` leaves those taps to
// Dart.
typedef struct map_texture_gesture_options {
  int32_t pan;
  int32_t zoom;
  int32_t rotate;
  int32_t pitch;
  int32_t glides;
  int32_t snap_to_north;
  double double_tap_zoom;
  double two_finger_tap_zoom;
  double half_life_ms;
} map_texture_gesture_options;

// One mln_gesture_input, flattened. `type` is an mln_gesture_input_type.
// POINTER_DOWN uses `pointer_id`, `pointer_kind`, `x`, `y`, `drag_action` (an
// mln_gesture_drag_action) and `flags` (mln_gesture_pointer_flag bits);
// POINTER_MOVE, POINTER_UP and POINTER_CANCEL `pointer_id`, `x` and `y`; MODES
// `modes`; DELTA `has_anchor`, `x`, `y` (its anchor), `discrete`, `pan_x`,
// `pan_y`, `zoom`, `bearing` and `pitch`; DELTA_END (without a fling) and
// DELTA_CANCEL nothing. Positions are logical pixels from the map's top-left
// corner.
typedef struct map_texture_gesture_input {
  int32_t type;
  int32_t pointer_id;
  int32_t pointer_kind;
  int32_t drag_action;
  int32_t flags;
  int32_t modes;
  int32_t has_anchor;
  double x;
  double y;
  int32_t discrete;
  double pan_x;
  double pan_y;
  double zoom;
  double bearing;
  double pitch;
} map_texture_gesture_input;

// One mln_gesture_event, flattened. `type` is an mln_gesture_event_type. Taps
// and long presses set `pointer_id`, `x` and `y`.
typedef struct map_texture_gesture_event {
  int32_t type;
  int32_t pointer_id;
  double x;
  double y;
} map_texture_gesture_event;

// An mln_gesture_result, flattened.
typedef struct map_texture_gesture_result {
  int32_t handled;
  // An mln_gesture_next_tick.
  int32_t next_tick;
  double next_tick_ms;
  int32_t box_zoom_active;
  double box_min_x;
  double box_min_y;
  double box_max_x;
  double box_max_y;
  int32_t event_count;
  map_texture_gesture_event events[4];
} map_texture_gesture_result;

// Creates the map's recognizer with `options`. Returns
// MAP_TEXTURE_ERROR_INVALID_ARGUMENT for a map whose camera Dart owns, for a
// map that has one already, or for options that the FFI refuses.
MAP_TEXTURE_EXPORT int32_t map_texture_gesture_create(
    int64_t handle, const map_texture_gesture_options* options);
// Changes the recognizer's options from the next input on.
MAP_TEXTURE_EXPORT int32_t map_texture_gesture_set_options(
    int64_t handle, const map_texture_gesture_options* options);
// Passes one input at `time_ms`, on a clock that only goes forward, to the
// recognizer and writes its result.
MAP_TEXTURE_EXPORT int32_t map_texture_gesture_handle(
    int64_t handle, const map_texture_gesture_input* input, double time_ms,
    map_texture_gesture_result* out_result);
// Ticks the recognizer at `time_ms`, when the last result asked for it.
MAP_TEXTURE_EXPORT int32_t map_texture_gesture_tick(
    int64_t handle, double time_ms, map_texture_gesture_result* out_result);
// Sets the widget's logical size and device pixel ratio.
MAP_TEXTURE_EXPORT int32_t map_texture_resize(int64_t handle,
                                              double logical_width,
                                              double logical_height,
                                              double pixel_ratio);
// The platform thread. Sets whether the map is hidden in its application, for
// example under an opaque route. While it is hidden and its application is
// shown, the map sleeps and keeps the frame Dart displays; when it is shown
// again, it wakes.
MAP_TEXTURE_EXPORT int32_t map_texture_set_hidden(int64_t handle,
                                                  int32_t hidden);
// Sets the refresh rate in Hz of the display that shows the map.
MAP_TEXTURE_EXPORT int32_t map_texture_set_display_refresh_rate(int64_t handle,
                                                                double hz);
// Queries the features that the map renders in the quadrilateral with the
// corners `world_corners`: four points, each an x and a y in normalized Web
// Mercator coordinates (the world is [0, 1) in both directions, y increasing
// southwards). The map thread converts the corners with the camera of the last
// frame it rendered, and queries the smallest screen-aligned box that contains
// them. With `layer_ids` null, the query covers every style layer; otherwise
// only the `layer_id_count` layers it lists. `filter_json`, if non-null, is a
// MapLibre style-spec filter expression. The result is delivered as one
// MAP_TEXTURE_EVENT_QUERY_RESULT event with `request_id`; the results of a
// map's queries arrive in the order of the calls. Before the map has rendered
// a frame, the result is an empty array.
MAP_TEXTURE_EXPORT int32_t map_texture_query_rendered_features(
    int64_t handle, int64_t request_id, const double* world_corners,
    const char* const* layer_ids, int32_t layer_id_count,
    const char* filter_json);
// Sets the keys of the JSON object `state_json` in the feature state of the
// feature `feature_id` of the source `source_id`, and of its source layer
// `source_layer_id` if non-null. A numeric feature ID is given as its decimal
// text. The map reports a failure as MAP_TEXTURE_EVENT_RENDER_ERROR.
MAP_TEXTURE_EXPORT int32_t map_texture_set_feature_state(
    int64_t handle, const char* source_id, const char* source_layer_id,
    const char* feature_id, const char* state_json);
// Removes feature state of the source `source_id`, and of its source layer
// `source_layer_id` if non-null: the key `key` of the feature `feature_id`,
// every key of that feature with `key` null, or the state of every feature
// with both null. A key without a feature ID is invalid.
MAP_TEXTURE_EXPORT int32_t map_texture_remove_feature_state(
    int64_t handle, const char* source_id, const char* source_layer_id,
    const char* feature_id, const char* key);

// Sets a property of the loaded style, on the map thread, in the order of the
// other commands. `target` is a MAP_TEXTURE_STYLE_*: for
// MAP_TEXTURE_STYLE_ROOT, `name` is a root property; for
// MAP_TEXTURE_STYLE_LAYER, a property of the style layer `layer_id`; for
// MAP_TEXTURE_STYLE_GLOBAL_STATE, a global-state property. `value_json` is the
// value as JSON; for a root or layer property, `null` resets it to its
// default. The result is delivered as one MAP_TEXTURE_EVENT_STYLE_RESULT event
// with `request_id`, whose `status` is the call's mln_status, and whose
// `message` is null on success and otherwise describes the failure. Returns
// MAP_TEXTURE_ERROR_INVALID_ARGUMENT, without an event, for an unknown target
// or a null argument that the target needs.
MAP_TEXTURE_EXPORT int32_t map_texture_style_set(int64_t handle,
                                                 int64_t request_id,
                                                 int32_t target,
                                                 const char* layer_id,
                                                 const char* name,
                                                 const char* value_json);
// Reads a property of the loaded style, as map_texture_style_set() sets it.
// For MAP_TEXTURE_STYLE_GLOBAL_STATE, `name` is ignored, and the value is a
// JSON object with every global-state property. On success, the event's
// `message` is the value as JSON, or null when the property has no value.
MAP_TEXTURE_EXPORT int32_t map_texture_style_get(int64_t handle,
                                                 int64_t request_id,
                                                 int32_t target,
                                                 const char* layer_id,
                                                 const char* name);

// Overlays: sources, style layers and style images that the map adds to the
// loaded style and to every style loaded later. Dart chooses the overlay's ID
// and the IDs of its sources, layers and images, which the map uses unchanged
// in the style, and keeps the IDs of different overlays distinct. The map
// adds an overlay's images, then its sources, then its layers. It adds the
// layers once every source they name is a source of the overlay, of another
// overlay, or of the style. It adds nothing of an overlay while the style has
// a source, layer or image with one of the overlay's IDs. Failures are
// reported as MAP_TEXTURE_EVENT_OVERLAY_FAILED, and a tile of an overlay's
// source that fails to load as MAP_TEXTURE_EVENT_LOADING_FAILED.
//
// The kinds of a source. MAP_TEXTURE_SOURCE_JSON: `source_json` is a source
// object of any type, and the source is removed and added again, with the
// layers that name it, when the JSON changes. MAP_TEXTURE_SOURCE_GEOJSON:
// `source_json` is a `geojson` source object whose `data` is an empty feature
// collection, and the source's data is `geojson`; new data is set without
// removing the source.
#define MAP_TEXTURE_SOURCE_JSON 0
#define MAP_TEXTURE_SOURCE_GEOJSON 1
// Sets the overlay's source `source_id`. For MAP_TEXTURE_SOURCE_GEOJSON, the
// call copies the UTF-8 GeoJSON `geojson` of `length` bytes, which MapLibre
// prepares in the background; a null `geojson` keeps the data that the source
// has. Returns MAP_TEXTURE_ERROR_INVALID_ARGUMENT for an empty ID or JSON, an
// unknown kind, empty GeoJSON, or GeoJSON for MAP_TEXTURE_SOURCE_JSON; then
// `*out_error`, if non-null, is the message, to free with
// map_texture_string_free().
MAP_TEXTURE_EXPORT int32_t map_texture_overlay_set_source(
    int64_t handle, int64_t overlay_id, const char* source_id, int32_t kind,
    const char* source_json, const uint8_t* geojson, int64_t length,
    char** out_error);
// Removes the overlay's source `source_id`. Nothing happens when the overlay
// has no such source.
MAP_TEXTURE_EXPORT int32_t map_texture_overlay_remove_source(
    int64_t handle, int64_t overlay_id, const char* source_id);
// Sets the overlay's style layers, placement and order key. `layers_json` is
// a JSON array of style layer objects, in draw order, each with an `id`
// member; an array with a layer without one, or with two layers of the same
// ID, is rejected. The map adds the layers whose JSON changed and moves the
// others. `placement_kind` is 0 for below the labels, 1 for below the style
// layer `below_layer_id`, 2 for the top. Overlays at the same place are drawn
// in increasing (`order_child`, `order_seq`).
MAP_TEXTURE_EXPORT int32_t map_texture_overlay_set_layers(
    int64_t handle, int64_t overlay_id, const char* layers_json,
    int32_t placement_kind, const char* below_layer_id, int64_t order_child,
    int64_t order_seq);
// Changes properties of the overlay's layer `layer_id` without removing it.
// `layer_json` is the layer's new JSON object, which the map adds in later
// styles, and `properties_json` a JSON object of the changed properties, as
// the names of mln_map_set_style_layer_property() with their new values, or
// null to reset one. Nothing happens when the overlay has no such layer.
MAP_TEXTURE_EXPORT int32_t map_texture_overlay_set_layer_properties(
    int64_t handle, int64_t overlay_id, const char* layer_id,
    const char* layer_json, const char* properties_json);
// Sets the overlay's style image `image_id`, and copies `pixels`:
// premultiplied RGBA8 rows of `width` * 4 bytes from the top row down,
// `length` bytes in all. `pixel_ratio` is the number of image pixels per
// logical pixel, and a non-zero `sdf` makes the image a signed distance
// field.
MAP_TEXTURE_EXPORT int32_t map_texture_overlay_set_image(
    int64_t handle, int64_t overlay_id, const char* image_id,
    const uint8_t* pixels, int64_t length, int32_t width, int32_t height,
    double pixel_ratio, int32_t sdf);
// Removes the overlay's style image `image_id`. Nothing happens when the
// overlay has no such image.
MAP_TEXTURE_EXPORT int32_t map_texture_overlay_remove_image(
    int64_t handle, int64_t overlay_id, const char* image_id);
// Removes the overlay's style layers, sources and images from the map.
MAP_TEXTURE_EXPORT int32_t map_texture_overlay_remove(int64_t handle,
                                                      int64_t overlay_id);
MAP_TEXTURE_EXPORT int32_t map_texture_get_stats(int64_t handle,
                                                 map_texture_stats* out_stats);
// Releases the map and its resources, and unregisters the textures. Returns
// without waiting for the map thread to stop; the release finishes later. No
// events are delivered after this returns.
MAP_TEXTURE_EXPORT int32_t map_texture_dispose(int64_t handle);

MAP_TEXTURE_EXPORT void map_texture_event_free(map_texture_event* event);

// The number of threads in this process, for the lifecycle test.
MAP_TEXTURE_EXPORT int32_t map_texture_process_thread_count(void);
// For tests, on macOS and iOS: the name of each thread of this process, one per
// line, with an empty line for a thread without a name, or null on failure. A
// worker thread of Grand Central Dispatch has the name "(dispatch worker)".
// Free the result with map_texture_string_free(). Not defined on Android.
MAP_TEXTURE_EXPORT char* map_texture_process_thread_names_for_testing(void);

// The device's thermal state, for measurements: 0 nominal, 1 fair, 2 serious,
// 3 critical (NSProcessInfoThermalState), or -1 if unknown.
MAP_TEXTURE_EXPORT int32_t map_texture_thermal_state(void);

// The process's memory use in bytes, for measurements, or -1 if unknown: on
// macOS and iOS the physical memory footprint (the value Xcode's memory gauge
// shows), on Android the proportional set size (PSS).
MAP_TEXTURE_EXPORT int64_t map_texture_memory_footprint(void);

// For measurements, on macOS and iOS: the process's dirty memory in bytes as
// iOS's freezer counts it, shared in `out_shared` and private in
// `out_private`. Returns MAP_TEXTURE_OK, or MAP_TEXTURE_ERROR_INVALID_ARGUMENT
// on Android.
MAP_TEXTURE_EXPORT int32_t map_texture_memory_census_for_testing(
    int64_t* out_shared, int64_t* out_private);
// For measurements, on iOS: the next time the application enters the
// background, takes the census of map_texture_memory_census_for_testing
// `delay_ms` later, keeping the application awake until then. Does nothing on
// macOS and Android.
MAP_TEXTURE_EXPORT void map_texture_background_census_for_testing(
    int64_t delay_ms);
// For measurements: the result of the census that
// map_texture_background_census_for_testing took, in `out_shared` and
// `out_private`. Returns MAP_TEXTURE_OK, or MAP_TEXTURE_ERROR_INVALID_ARGUMENT
// before one was taken.
MAP_TEXTURE_EXPORT int32_t map_texture_background_census_result_for_testing(
    int64_t* out_shared, int64_t* out_private);
// For measurements, on macOS and iOS: the census of
// map_texture_memory_census_for_testing by VM region tag, one line per tag,
// "<tag> <shared bytes> <private bytes>", by decreasing shared bytes; to free
// with map_texture_string_free(). Null on Android.
MAP_TEXTURE_EXPORT char* map_texture_memory_census_breakdown_for_testing(void);
// For measurements, on iOS: the breakdown, as
// map_texture_memory_census_breakdown_for_testing returns it, of the census
// that map_texture_background_census_for_testing took; to free with
// map_texture_string_free(). Null before one was taken, and on macOS and
// Android.
MAP_TEXTURE_EXPORT char* map_texture_background_census_breakdown_for_testing(
    void);

// For tests: how many display buffers released since the last reset are still
// alive (kept alive by something other than the plugin), and their size in
// bytes in `out_bytes` (may be null).
MAP_TEXTURE_EXPORT int32_t map_texture_released_buffers_alive_for_testing(
    int64_t* out_bytes);
// For tests: the number of display buffers released since the last reset;
// resets the count when `reset` is non-zero.
MAP_TEXTURE_EXPORT int32_t map_texture_released_buffers_for_testing(
    int32_t reset);
// For tests and measurements: 0 renders ahead while a frame takes longer than
// a display refresh interval (the default), -1 never renders ahead, 1 always
// renders without waiting until Flutter has taken the latest frame.
MAP_TEXTURE_EXPORT void map_texture_set_render_ahead_for_testing(int32_t mode);
// For tests: how long after a wake a map keeps frames that MapLibre reports as
// partial unpublished at most, in milliseconds, or with a negative value the
// default of 2 s.
MAP_TEXTURE_EXPORT void map_texture_set_wake_full_frame_timeout_for_testing(
    int64_t timeout_ms);

// For tests, on the platform thread: waits until the release of every disposed
// map has finished. Returns 1, or 0 if that takes longer than `timeout_ms`.
MAP_TEXTURE_EXPORT int32_t map_texture_wait_for_releases_for_testing(
    int64_t timeout_ms);
// For tests: pauses (non-zero) or resumes (zero) rendering of every map.
// Unlike a sleep, a pause keeps the render session and the display buffers.
MAP_TEXTURE_EXPORT void map_texture_set_paused_for_testing(int32_t paused);
// For tests, on the platform thread: puts every map to sleep (non-zero) or
// wakes it (zero), as the platform does when the application is hidden or
// shown again.
MAP_TEXTURE_EXPORT void map_texture_set_asleep_for_testing(int32_t asleep);
// For tests, on macOS, on the platform thread: with `how` 1 minimizes the
// window of every engine that registered the plugin, with 2 hides the
// application, and with 0 restores the windows and shows the application.
// Does nothing on iOS and Android.
MAP_TEXTURE_EXPORT void map_texture_hide_for_testing(int32_t how);
// For tests, on Android: the number of times since the last reset that a map
// thread used the window of a closed image reader; resets the count when
// `reset` is non-zero. Map threads count only after the first reset. Returns 0
// on macOS and iOS.
MAP_TEXTURE_EXPORT int32_t map_texture_closed_windows_for_testing(
    int32_t reset);
// For tests, on Android: how long a map thread waits before it makes the render
// session use a new window, in milliseconds. The default is 0. Does nothing on
// macOS and iOS.
MAP_TEXTURE_EXPORT void map_texture_set_window_delay_for_testing(
    int64_t delay_ms);
// For tests: the number of open image readers of all maps on Android, 0 on
// macOS and iOS.
MAP_TEXTURE_EXPORT int32_t map_texture_open_readers_for_testing(void);
// For tests, on Android: the number of windows since the last reset that a map
// thread made a render session present through; resets the count when `reset`
// is non-zero. Returns 0 on macOS and iOS.
MAP_TEXTURE_EXPORT int32_t map_texture_installed_windows_for_testing(
    int32_t reset);
// For tests, on Android: the number of times since the last reset that a map
// thread replaced the target of a render session; resets the count when
// `reset` is non-zero. Returns 0 on macOS and iOS.
MAP_TEXTURE_EXPORT int32_t map_texture_target_replacements_for_testing(
    int32_t reset);
// For tests, on macOS and iOS: how long each read of a texture by Flutter
// takes at least, in milliseconds. The default is 0. Does nothing on Android.
MAP_TEXTURE_EXPORT void map_texture_set_texture_read_delay_for_testing(
    int64_t delay_ms);
// For tests, on macOS: the number of texture registrations of all maps that
// haven't been released. Returns 0 on iOS and Android.
MAP_TEXTURE_EXPORT int32_t map_texture_texture_registrations_for_testing(void);
// For tests: asks every map to release cached renderer resources, as the
// platform does after a memory warning.
MAP_TEXTURE_EXPORT void map_texture_reduce_memory_use_for_testing(void);
// Replaces the coordinates of marker list `list`, `count` latitude and
// longitude pairs, which the map thread converts to positions on the ground of
// each frame it renders afterwards; a `count` of 0 removes the list. Returns
// the list's new version, which is positive, or a MAP_TEXTURE_ERROR_* value.
MAP_TEXTURE_EXPORT int64_t map_texture_set_markers(int64_t handle,
                                                   int64_t list,
                                                   const double* lat_lngs,
                                                   int32_t count);
// Writes the positions of marker list `list` in frame `frame_id` to `out`, 3
// doubles per marker: the logical x and y, and the drawn ground's elevation in
// meters (0 without terrain), and writes the number of markers and the list
// version they belong to. Returns MAP_TEXTURE_ERROR_INVALID_ARGUMENT if the
// frame isn't kept, has no positions for the list, or has more than `capacity`
// markers.
MAP_TEXTURE_EXPORT int32_t map_texture_marker_positions(
    int64_t handle, int64_t frame_id, int64_t list, double* out,
    int32_t capacity, int32_t* out_count, int64_t* out_version);
// Writes the logical position at which frame `frame_id` draws the coordinate
// on its ground, terrain included, and the drawn ground's elevation in meters
// there. Returns MAP_TEXTURE_ERROR_INVALID_ARGUMENT if the frame isn't kept or
// the projection fails.
MAP_TEXTURE_EXPORT int32_t map_texture_frame_project(int64_t handle,
                                                     int64_t frame_id,
                                                     double latitude,
                                                     double longitude,
                                                     double* out_x,
                                                     double* out_y,
                                                     double* out_elevation);
// Writes the coordinate on frame `frame_id`'s ground, terrain included, at a
// logical position. Returns MAP_TEXTURE_ERROR_INVALID_ARGUMENT if the frame
// isn't kept or the projection finds no coordinate.
MAP_TEXTURE_EXPORT int32_t map_texture_frame_unproject(int64_t handle,
                                                       int64_t frame_id,
                                                       double x, double y,
                                                       double* out_latitude,
                                                       double* out_longitude);
// For tests: writes to `out_x` and `out_y` the logical position at which
// MapLibre's projection of the view of the last frame the map rendered places
// the coordinate. Returns MAP_TEXTURE_ERROR_INVALID_ARGUMENT before the first
// frame or when the projection fails.
MAP_TEXTURE_EXPORT int32_t map_texture_project_for_testing(int64_t handle,
                                                           double latitude,
                                                           double longitude,
                                                           double* out_x,
                                                           double* out_y);
// For tests: 1 if the map is at rest, so that it renders no other frame
// without new input, as the map thread reports at the end of its next loop
// iteration; 0 if not, and MAP_TEXTURE_ERROR_DISPOSED for a disposed map.
MAP_TEXTURE_EXPORT int32_t map_texture_at_rest_for_testing(int64_t handle);
// For tests: starts recording the last events of all maps, or stops it.
MAP_TEXTURE_EXPORT void map_texture_set_trace_for_testing(int32_t enabled);
// For tests: adds `event` to the recorded events.
MAP_TEXTURE_EXPORT void map_texture_add_trace_for_testing(const char* event);
// For tests: the recorded events, one per line, to free with
// map_texture_string_free.
MAP_TEXTURE_EXPORT char* map_texture_trace_for_testing(void);

#ifdef __cplusplus
}
#endif

#endif  // MAP_TEXTURE_API_H
