// Included before everything else in the core's sources of map_texture_tests
// (design D187 of the adopt-ffi-core-executor change). It renames the FFI
// functions whose arguments or failures the tests check, so that the core's
// calls, and the FFI header's prototypes, refer to the wrappers in
// ffi_wrappers.mm. The wrappers record the calls and forward them to the real
// FFI, or return a failure that a test sets.
#pragma once

#define mln_runtime_create test_mln_runtime_create
#define mln_runtime_set_maximum_ambient_cache_size \
  test_mln_runtime_set_maximum_ambient_cache_size
#define mln_runtime_set_http_header_transform \
  test_mln_runtime_set_http_header_transform
#define mln_runtime_create_map test_mln_runtime_create_map
#define mln_map_set_style_url test_mln_map_set_style_url
#define mln_map_set_style_json test_mln_map_set_style_json
#define mln_runtime_set_event_handler test_mln_runtime_set_event_handler
#define mln_render_session_demand_frame test_mln_render_session_demand_frame
#define mln_render_session_detach test_mln_render_session_detach
#define mln_render_session_abandon test_mln_render_session_abandon
#define mln_render_session_dispose test_mln_render_session_dispose
#define mln_render_session_service_driver_work \
  test_mln_render_session_service_driver_work
#define mln_render_session_drain_frame_results \
  test_mln_render_session_drain_frame_results
#define mln_acquired_frame_get_producer_sync \
  test_mln_acquired_frame_get_producer_sync
#define mln_acquired_frame_release test_mln_acquired_frame_release
#define mln_map_add_geo_json_source test_mln_map_add_geo_json_source
#define mln_map_set_geo_json_source_data \
  test_mln_map_set_geo_json_source_data
#define mln_map_remove_style_source test_mln_map_remove_style_source
#define mln_map_add_style_layer_json test_mln_map_add_style_layer_json
#define mln_map_remove_style_layer test_mln_map_remove_style_layer
#define mln_map_move_style_layer test_mln_map_move_style_layer
#define mln_map_set_feature_state test_mln_map_set_feature_state
#define mln_map_update_camera test_mln_map_update_camera
#define mln_map_list_style_sources test_mln_map_list_style_sources
