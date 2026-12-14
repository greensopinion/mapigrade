// Tests of abi_conversion.h.
#include <cmath>
#include <cstdint>
#include <limits>
#include <string>
#include <utility>
#include <vector>

#include "abi_conversion.h"
#include "check.h"

using map_texture::CameraCommand;
using map_texture::HttpHeaderRule;
using map_texture::PlacementKind;
using namespace map_texture::abi;

namespace {

constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();
constexpr double kInfinity = std::numeric_limits<double>::infinity();

// The result of ReadHeaderRules, or the error.
struct Rules {
  bool ok = false;
  std::vector<HttpHeaderRule> rules;
  std::string error;
};

Rules Read(const std::vector<const char*>& strings,
           const std::vector<int32_t>& counts, int32_t rule_count) {
  Rules out;
  out.ok = ReadHeaderRules(strings.empty() ? nullptr : strings.data(),
                           counts.empty() ? nullptr : counts.data(),
                           rule_count, &out.rules, &out.error);
  return out;
}

TEST(HeaderRulesAreCopied) {
  Rules none = Read({}, {}, 0);
  CHECK(none.ok && none.rules.empty());
  Rules two = Read({"https://a/**", "X-A", "1", "X-B", "2", "https://b/**"},
                   {2, 0}, 2);
  CHECK(two.ok && two.rules.size() == 2);
  if (two.rules.size() != 2) return;
  CHECK(two.rules[0].url == "https://a/**");
  using Headers = std::vector<std::pair<std::string, std::string>>;
  CHECK((two.rules[0].headers == Headers{{"X-A", "1"}, {"X-B", "2"}}));
  CHECK(two.rules[1].url == "https://b/**" && two.rules[1].headers.empty());
}

TEST(HeaderRulesAreRejectedWithTheReason) {
  CHECK(Read({}, {}, -1).error == "rule_count is negative");
  CHECK(Read({}, {0}, 1).error == "header rules are null");
  CHECK(Read({"https://a/**"}, {}, 1).error == "header rules are null");
  CHECK(Read({"https://a/**"}, {-1}, 1).error == "a header count is negative");
  CHECK(Read({nullptr}, {0}, 1).error == "a rule URL is null");
  CHECK(Read({"https://a/**", nullptr, "1"}, {1}, 1).error ==
        "a header name or value is null");
  Rules no_value = Read({"https://a/**", "X-A", nullptr}, {1}, 1);
  CHECK(!no_value.ok && no_value.error == "a header name or value is null");
}

map_texture_camera AllCameraFields() {
  map_texture_camera camera{};
  camera.fields = MAP_TEXTURE_CAMERA_CENTER | MAP_TEXTURE_CAMERA_ZOOM |
                  MAP_TEXTURE_CAMERA_BEARING | MAP_TEXTURE_CAMERA_PITCH |
                  MAP_TEXTURE_CAMERA_CENTER_ALTITUDE |
                  MAP_TEXTURE_CAMERA_PADDING | MAP_TEXTURE_CAMERA_ROLL |
                  MAP_TEXTURE_CAMERA_FIELD_OF_VIEW;
  camera.latitude = 1;
  camera.longitude = 2;
  camera.center_altitude = 3;
  camera.padding_top = 4;
  camera.padding_left = 5;
  camera.padding_bottom = 6;
  camera.padding_right = 7;
  camera.zoom = 8;
  camera.bearing = 9;
  camera.pitch = 10;
  camera.roll = 11;
  camera.field_of_view = 12;
  return camera;
}

TEST(CameraOfCopiesEveryField) {
  auto camera = CameraOf(AllCameraFields());
  CHECK(camera.has_value());
  if (!camera) return;
  CHECK((*camera == map_texture::Camera{1, 2, 8, 9, 10, 3, {4, 5, 6, 7}, 11, 12}));
}

TEST(CameraOfRejectsUnknownFieldsAndValuesThatAreNotFinite) {
  map_texture_camera unknown = AllCameraFields();
  unknown.fields |= 64;
  CHECK(!CameraOf(unknown));
  map_texture_camera nan = AllCameraFields();
  nan.field_of_view = kNaN;
  CHECK(!CameraOf(nan));
  map_texture_camera infinite = AllCameraFields();
  infinite.latitude = kInfinity;
  CHECK(!CameraOf(infinite));
}

map_texture_limits Limits() { return {1, 20, 0, 60, 1, -10, -20, 10, 20}; }

TEST(LimitsOfCopiesEveryField) {
  auto limits = LimitsOf(Limits());
  CHECK(limits.has_value());
  if (!limits) return;
  CHECK(limits->min_zoom == 1 && limits->max_zoom == 20 &&
        limits->min_pitch == 0 && limits->max_pitch == 60 &&
        limits->has_bounds && limits->south == -10 && limits->west == -20 &&
        limits->north == 10 && limits->east == 20);
}

TEST(LimitsOfRejectsValuesThatAreNotFiniteAndEmptyRanges) {
  map_texture_limits nan = Limits();
  nan.east = kNaN;
  CHECK(!LimitsOf(nan));
  map_texture_limits zoom = Limits();
  zoom.min_zoom = 21;
  CHECK(!LimitsOf(zoom));
  map_texture_limits pitch = Limits();
  pitch.min_pitch = 61;
  CHECK(!LimitsOf(pitch));
  map_texture_limits bounds = Limits();
  bounds.south = 11;
  CHECK(!LimitsOf(bounds));
  // Without bounds, the bounds aren't checked.
  bounds.has_bounds = 0;
  auto unbounded = LimitsOf(bounds);
  CHECK(unbounded && !unbounded->has_bounds);
}

TEST(ModesAndDurationsAreChecked) {
  CHECK(!ValidMode(-1));
  CHECK(ValidMode(MLN_CAMERA_UPDATE_MODE_JUMP));
  CHECK(ValidMode(MLN_CAMERA_UPDATE_MODE_FLY));
  CHECK(!ValidMode(3));
  CHECK(ValidDuration(-1));
  CHECK(!ValidDuration(kNaN));
  CHECK(!ValidDuration(kInfinity));
}

map_texture_gesture_options GestureOptions() {
  map_texture_gesture_options options{};
  options.pan = 1;
  options.zoom = 0;
  options.rotate = 1;
  options.pitch = 1;
  options.glides = 1;
  options.snap_to_north = 1;
  options.double_tap_zoom = 1;
  options.two_finger_tap_zoom = 0;
  options.momentum_model = MLN_MOMENTUM_DECAY_MODEL_FRICTION;
  options.half_life_ms = 250;
  return options;
}

TEST(GestureOptionsAreTranslated) {
  mln_gesture_options out = GestureOptionsOf(GestureOptions());
  CHECK(out.size == sizeof(out));
  const mln_gesture_axes& axes = out.axes;
  CHECK(axes.pan.enabled && axes.pan.glides);
  CHECK(axes.pan.momentum.model == MLN_MOMENTUM_DECAY_MODEL_FRICTION);
  CHECK(axes.pan.momentum.fields ==
        (MLN_MOMENTUM_DECAY_MODEL | MLN_MOMENTUM_DECAY_HALF_LIFE_MS));
  CHECK(axes.pan.momentum.half_life_ms == 250);
  CHECK(!axes.zoom.enabled && axes.zoom.glides);
  CHECK(axes.bearing.enabled && axes.bearing.snaps);
  CHECK((axes.bearing.fields & MLN_GESTURE_AXIS_OPTION_SNAPS) != 0);
  CHECK((axes.zoom.fields & MLN_GESTURE_AXIS_OPTION_SNAPS) == 0);
  CHECK(axes.bearing.detents);
  CHECK((axes.bearing.fields & MLN_GESTURE_AXIS_OPTION_DETENTS) != 0);
  CHECK((axes.zoom.fields & MLN_GESTURE_AXIS_OPTION_DETENTS) == 0);
  CHECK(axes.pitch.enabled);
  CHECK(out.gestures.double_tap.enabled &&
        out.gestures.double_tap.zoom_levels == 1);
  CHECK(!out.gestures.two_finger_tap.enabled);
}

TEST(CurveMomentumHasNoHalfLife) {
  map_texture_gesture_options options = GestureOptions();
  options.momentum_model = MLN_MOMENTUM_DECAY_MODEL_CURVE;
  options.glides = 0;
  options.snap_to_north = 0;
  mln_gesture_options out = GestureOptionsOf(options);
  CHECK(out.axes.pan.momentum.model == MLN_MOMENTUM_DECAY_MODEL_CURVE);
  CHECK(out.axes.pan.momentum.fields == MLN_MOMENTUM_DECAY_MODEL);
  CHECK(out.axes.pitch.momentum.half_life_ms == 0);
  CHECK(!out.axes.pan.glides && !out.axes.bearing.snaps);
  // Without the field's bit, MapLibre's default would turn the resistance on.
  CHECK(!out.axes.bearing.detents);
  CHECK((out.axes.bearing.fields & MLN_GESTURE_AXIS_OPTION_DETENTS) != 0);
}

map_texture_gesture_input Input(int32_t type) {
  map_texture_gesture_input input{};
  input.type = type;
  input.pointer_id = 3;
  input.pointer_kind = 1;
  input.drag_action = 2;
  input.flags = 1;
  input.modes = 5;
  input.has_anchor = 1;
  input.x = 10;
  input.y = 20;
  input.discrete = 1;
  input.pan_x = 1;
  input.pan_y = 2;
  input.zoom = 0.5;
  input.bearing = 15;
  input.pitch = 5;
  return input;
}

TEST(EachGestureInputTypeIsTranslated) {
  mln_gesture_input down = GestureInputOf(Input(MLN_GESTURE_INPUT_POINTER_DOWN));
  CHECK(down.size == sizeof(down) && down.type == MLN_GESTURE_INPUT_POINTER_DOWN);
  CHECK(down.data.pointer_down.id == 3 && down.data.pointer_down.kind == 1 &&
        down.data.pointer_down.position.x == 10 &&
        down.data.pointer_down.position.y == 20 &&
        down.data.pointer_down.drag_action == 2 &&
        down.data.pointer_down.flags == 1);
  mln_gesture_input move = GestureInputOf(Input(MLN_GESTURE_INPUT_POINTER_MOVE));
  CHECK(move.data.pointer_move.id == 3 && move.data.pointer_move.position.y == 20);
  mln_gesture_input up = GestureInputOf(Input(MLN_GESTURE_INPUT_POINTER_UP));
  CHECK(up.data.pointer_up.id == 3 && up.data.pointer_up.position.x == 10);
  mln_gesture_input cancel =
      GestureInputOf(Input(MLN_GESTURE_INPUT_POINTER_CANCEL));
  CHECK(cancel.data.pointer_cancel.id == 3 &&
        cancel.data.pointer_cancel.position.x == 10);
  mln_gesture_input modes = GestureInputOf(Input(MLN_GESTURE_INPUT_MODES));
  CHECK(modes.data.modes == 5);
  mln_gesture_input delta = GestureInputOf(Input(MLN_GESTURE_INPUT_DELTA));
  CHECK(delta.data.delta.has_anchor && delta.data.delta.anchor.x == 10 &&
        delta.data.delta.discrete && delta.data.delta.pan.x == 1 &&
        delta.data.delta.pan.y == 2 && delta.data.delta.zoom == 0.5 &&
        delta.data.delta.bearing == 15 && delta.data.delta.pitch == 5);
  mln_gesture_input end = GestureInputOf(Input(MLN_GESTURE_INPUT_DELTA_END));
  CHECK(end.type == MLN_GESTURE_INPUT_DELTA_END && !end.data.delta_end.has_fling);
  mln_gesture_input delta_cancel =
      GestureInputOf(Input(MLN_GESTURE_INPUT_DELTA_CANCEL));
  CHECK(delta_cancel.type == MLN_GESTURE_INPUT_DELTA_CANCEL);
  // The plugin's input has no drag decision, so the decision is empty; the
  // FFI ignores it for a pointer that doesn't wait for one.
  mln_gesture_input decision =
      GestureInputOf(Input(MLN_GESTURE_INPUT_DRAG_DECISION));
  CHECK(decision.type == MLN_GESTURE_INPUT_DRAG_DECISION &&
        decision.data.drag_decision.id == 0 &&
        decision.data.drag_decision.drag_action == 0);
  mln_gesture_input confirm =
      GestureInputOf(Input(MLN_GESTURE_INPUT_CONFIRM_TAP));
  CHECK(confirm.type == MLN_GESTURE_INPUT_CONFIRM_TAP);
  CHECK(GestureInputOf(Input(MLN_GESTURE_INPUT_TICK)).type ==
        MLN_GESTURE_INPUT_TICK);
  // A type that the FFI doesn't define is passed on for it to reject.
  mln_gesture_input unknown = GestureInputOf(Input(99));
  CHECK(unknown.type == 99 && unknown.data.pointer_down.id == 0);
}

TEST(OnlyAFailedSwapIsAFailedSwap) {
  CHECK(IsFailedSwap("eglSwapBuffers() failed: An Surface argument does not "
                     "name a valid surface"));
  CHECK(!IsFailedSwap("Drawing LineShader failed: eglSwapBuffers() failed"));
  CHECK(!IsFailedSwap(""));
}

TEST(GestureResultIsFlattened) {
  mln_gesture_result result{};
  result.size = sizeof(result);
  result.handled = true;
  result.next_tick = MLN_GESTURE_NEXT_TICK_FRAME;
  result.next_tick_ms = 16;
  result.box_zoom_active = true;
  result.box_zoom = {{1, 2}, {3, 4}};
  result.event_count = 2;
  result.events[0].type = MLN_GESTURE_EVENT_NOTCH;
  result.events[0].data.notch = {MLN_GESTURE_AXIS_BEARING, 7, 90,
                                    MLN_GESTURE_NOTCH_SOURCE_ACTIVE};
  result.events[1].type = MLN_GESTURE_EVENT_DOUBLE_TAP;
  result.events[1].data.double_tap = {4, {5, 6}};
  map_texture_gesture_result out;
  out.events[1].axis = 9;
  GestureResultOf(result, &out);
  CHECK(out.handled == 1 && out.next_tick == MLN_GESTURE_NEXT_TICK_FRAME &&
        out.next_tick_ms == 16 && out.box_zoom_active == 1);
  CHECK(out.box_min_x == 1 && out.box_min_y == 2 && out.box_max_x == 3 &&
        out.box_max_y == 4);
  CHECK(out.event_count == 2);
  CHECK(out.events[0].type == MLN_GESTURE_EVENT_NOTCH &&
        out.events[0].axis == MLN_GESTURE_AXIS_BEARING &&
        out.events[0].kind == 7 && out.events[0].value == 90 &&
        out.events[0].pointer_id == 0);
  CHECK(out.events[1].type == MLN_GESTURE_EVENT_DOUBLE_TAP &&
        out.events[1].pointer_id == 4 && out.events[1].x == 5 &&
        out.events[1].y == 6 && out.events[1].axis == 0);
}

TEST(GestureResultKeepsAtMostFourEvents) {
  mln_gesture_result result{};
  result.event_count = 6;
  for (auto& event : result.events) {
    event.type = MLN_GESTURE_EVENT_TAP;
    event.data.tap = {1, {2, 3}};
  }
  map_texture_gesture_result out;
  GestureResultOf(result, &out);
  CHECK(out.handled == 0 && out.box_zoom_active == 0);
  CHECK(out.event_count == 4);
  CHECK(out.events[3].type == MLN_GESTURE_EVENT_TAP && out.events[3].x == 2);
}

map_texture_fit Fit() {
  return {-1, -2, 1, 2, 0, 10, 20, 30, 40, 45, 30};
}

TEST(FitCommandTranslatesTheFitFields) {
  auto none = FitCommandOf(7, MLN_CAMERA_UPDATE_MODE_EASE, Fit(), 500);
  CHECK(none.has_value());
  if (!none) return;
  CHECK(none->type == CameraCommand::Type::kFit && none->request_id == 7 &&
        none->mode == MLN_CAMERA_UPDATE_MODE_EASE && none->fields == 0 &&
        none->duration_ms == 500);
  CHECK(none->south == -1 && none->west == -2 && none->north == 1 &&
        none->east == 2);
  CHECK((none->camera.padding == map_texture::EdgeInsets{10, 20, 30, 40}));
  CHECK(none->camera.bearing == 45 && none->camera.pitch == 30);
  map_texture_fit all = Fit();
  all.fields = MAP_TEXTURE_FIT_PADDING | MAP_TEXTURE_FIT_BEARING |
               MAP_TEXTURE_FIT_PITCH;
  auto every = FitCommandOf(7, MLN_CAMERA_UPDATE_MODE_JUMP, all, -1);
  CHECK(every && every->fields == (MLN_CAMERA_FIT_OPTION_PADDING |
                                   MLN_CAMERA_FIT_OPTION_BEARING |
                                   MLN_CAMERA_FIT_OPTION_PITCH));
}

TEST(FitCommandRejectsInvalidArguments) {
  CHECK(!FitCommandOf(1, 3, Fit(), 0));
  CHECK(!FitCommandOf(1, 0, Fit(), kNaN));
  map_texture_fit unknown = Fit();
  unknown.fields = 8;
  CHECK(!FitCommandOf(1, 0, unknown, 0));
  map_texture_fit infinite = Fit();
  infinite.pitch = kInfinity;
  CHECK(!FitCommandOf(1, 0, infinite, 0));
  map_texture_fit inverted = Fit();
  inverted.south = 2;
  CHECK(!FitCommandOf(1, 0, inverted, 0));
}

constexpr int32_t kBelowLabels = static_cast<int32_t>(PlacementKind::kBelowLabels);
constexpr int32_t kBelowLayer = static_cast<int32_t>(PlacementKind::kBelowLayer);
constexpr int32_t kTop = static_cast<int32_t>(PlacementKind::kTop);

TEST(OverlayLayersAreReadWithTheirIdsAndSources) {
  const char* json =
      R"([{"id": "route-casing", "type": "line", "source": "route"},
          {"source": "openmaptiles", "id": "water"},
          {"id": "bg", "type": "background"}])";
  auto layers = OverlayLayersOf(json, kBelowLayer, "road");
  CHECK(layers.has_value());
  if (!layers) return;
  CHECK(layers->layers.size() == 3);
  if (layers->layers.size() != 3) return;
  CHECK(layers->layers[0].id == "route-casing" &&
        layers->layers[0].source == "route" &&
        layers->layers[0].json ==
            R"({"id": "route-casing", "type": "line", "source": "route"})");
  CHECK(layers->layers[1].id == "water" &&
        layers->layers[1].source == "openmaptiles");
  CHECK(layers->layers[2].id == "bg" && layers->layers[2].source.empty());
  CHECK(layers->placement.kind == PlacementKind::kBelowLayer &&
        layers->placement.below_layer_id == "road");
  // Other placements ignore the below layer ID.
  auto top = OverlayLayersOf("[]", kTop, "road");
  CHECK(top && top->layers.empty() && top->placement.kind == PlacementKind::kTop &&
        top->placement.below_layer_id.empty());
  auto labels = OverlayLayersOf("[]", kBelowLabels, nullptr);
  CHECK(labels && labels->placement.kind == PlacementKind::kBelowLabels);
}

TEST(OverlayLayersRejectInvalidArguments) {
  const char* one = R"([{"id": "a", "source": "s"}])";
  CHECK(OverlayLayersOf(one, kTop, nullptr).has_value());
  CHECK(!OverlayLayersOf(nullptr, kTop, nullptr));
  CHECK(!OverlayLayersOf(one, -1, nullptr));
  CHECK(!OverlayLayersOf(one, map_texture::kLastPlacementKind + 1, nullptr));
  CHECK(!OverlayLayersOf(one, kBelowLayer, nullptr));
  CHECK(!OverlayLayersOf(one, kBelowLayer, ""));
  CHECK(!OverlayLayersOf("{}", kTop, nullptr));
  // A layer that isn't a well-formed object.
  CHECK(!OverlayLayersOf(R"([{"id": "a" "source": "s"}])", kTop, nullptr));
  // No ID, an empty ID or an ID that isn't a string.
  CHECK(!OverlayLayersOf(R"([{"source": "s"}])", kTop, nullptr));
  CHECK(!OverlayLayersOf(R"([{"id": ""}])", kTop, nullptr));
  CHECK(!OverlayLayersOf(R"([{"id": 7}])", kTop, nullptr));
  // The same ID twice.
  CHECK(!OverlayLayersOf(R"([{"id": "a"}, {"id": "b"}, {"id": "a"}])", kTop,
                         nullptr));
  // A source that isn't a string.
  CHECK(!OverlayLayersOf(R"([{"id": "a", "source": {"type": "geojson"}}])", kTop,
                         nullptr));
}

TEST(OverlayLayerPropertiesAreReadAsNamesAndJsonValues) {
  auto properties = OverlayLayerPropertiesOf(
      R"({"line-color": "red", "filter": ["==", ["get", "a"], 1], "minzoom": 3})");
  CHECK(properties.has_value());
  if (!properties) return;
  CHECK((*properties ==
         std::vector<std::pair<std::string, std::string>>{
             {"line-color", R"("red")"},
             {"filter", R"(["==", ["get", "a"], 1])"},
             {"minzoom", "3"}}));
  auto none = OverlayLayerPropertiesOf("{}");
  CHECK(none && none->empty());
  CHECK(!OverlayLayerPropertiesOf(nullptr));
  CHECK(!OverlayLayerPropertiesOf("[]"));
  CHECK(!OverlayLayerPropertiesOf(R"({"": 1})"));
  CHECK(!OverlayLayerPropertiesOf(R"({"a\x": 1})"));
}

TEST(OverlaySourceArgumentsAreChecked) {
  const uint8_t data[] = {'{', '}'};
  const int32_t json = static_cast<int32_t>(map_texture::SourceKind::kJson);
  const int32_t geojson = static_cast<int32_t>(map_texture::SourceKind::kGeoJson);
  CHECK(InvalidOverlaySource("s", json, "{}", nullptr, 0) == nullptr);
  CHECK(InvalidOverlaySource("s", geojson, "{}", nullptr, 0) == nullptr);
  CHECK(InvalidOverlaySource("s", geojson, "{}", data, 2) == nullptr);
  CHECK(InvalidOverlaySource(nullptr, json, "{}", nullptr, 0) != nullptr);
  CHECK(InvalidOverlaySource("", json, "{}", nullptr, 0) != nullptr);
  CHECK(InvalidOverlaySource("s", -1, "{}", nullptr, 0) != nullptr);
  CHECK(InvalidOverlaySource("s", map_texture::kLastSourceKind + 1, "{}", nullptr,
                             0) != nullptr);
  CHECK(InvalidOverlaySource("s", json, nullptr, nullptr, 0) != nullptr);
  CHECK(InvalidOverlaySource("s", json, "", nullptr, 0) != nullptr);
  CHECK(InvalidOverlaySource("s", geojson, "{}", nullptr, 2) != nullptr);
  CHECK(InvalidOverlaySource("s", json, "{}", data, 2) != nullptr);
  CHECK(InvalidOverlaySource("s", geojson, "{}", data, 0) != nullptr);
  CHECK(InvalidOverlaySource("s", geojson, "{}", data, -1) != nullptr);
}

TEST(OverlayImageCopiesItsPixels) {
  std::vector<uint8_t> pixels(2 * 3 * 4, 7);
  auto image = OverlayImageOf(pixels.data(), 24, 2, 3, 2.0, 1);
  CHECK(image.has_value());
  if (!image) return;
  CHECK(image->width == 2 && image->height == 3 && image->pixel_ratio == 2.0f &&
        image->sdf);
  CHECK(image->pixels && image->pixels->size() == 24 &&
        (*image->pixels)[23] == 7);
  auto plain = OverlayImageOf(pixels.data(), 24, 3, 2, 1.0, 0);
  CHECK(plain && !plain->sdf);
  CHECK(!OverlayImageOf(nullptr, 24, 2, 3, 1.0, 0));
  CHECK(!OverlayImageOf(pixels.data(), 24, 0, 3, 1.0, 0));
  CHECK(!OverlayImageOf(pixels.data(), 24, 2, 0, 1.0, 0));
  CHECK(!OverlayImageOf(pixels.data(), 24, -2, -3, 1.0, 0));
  CHECK(!OverlayImageOf(pixels.data(), 23, 2, 3, 1.0, 0));
  CHECK(!OverlayImageOf(pixels.data(), 24, 2, 3, 0.0, 0));
  CHECK(!OverlayImageOf(pixels.data(), 24, 2, 3, -1.0, 0));
  CHECK(!OverlayImageOf(pixels.data(), 24, 2, 3, kNaN, 0));
  CHECK(!OverlayImageOf(pixels.data(), 24, 2, 3, kInfinity, 0));
}

}  // namespace
