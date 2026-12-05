## Context

See proposal.md for the motivation and `specs/package-api/spec.md` for the rules.

The public API has 15 `assert` calls on arguments in 7 files, all of them checks of what the application passed or where it placed a widget, none an invariant of the package's own code:

| File | Check | Constructor `const`? |
|---|---|---|
| `http_header_rule.dart` | header name is a token; value has no control character | no |
| `polyline/mapigrade_polyline.dart` | widths, `dashes`, gradient arguments | no |
| `polyline/mapigrade_polyline_layer.dart` | below a map widget | (widget state) |
| `map/markers.dart` | `altitude` finite | `MapigradeMarker`: yes |
| `map/markers.dart` | below a `MapigradeMap` | (render object) |
| `mapigrade_controller.dart` (2) | controller has no other owner | (claim function) |
| `map/mapigrade_camera_controller.dart` | controller has no other owner | (claim function) |
| `layer/layer_alignment.dart` | `lead > 0` | `LayerAlignment.prediction`: yes |

The header names that MapLibre or the platform manages are listed in the `HttpHeaderRule` documentation, and a rule with one of them is rejected when the map is created, as a `MapigradeCreateException`.

`add-style-overlay` (D340) wrote down the same error rule for style overlays. This change makes it a rule of the whole API, and `add-style-overlay` refers to it.

## Goals / Non-Goals

**Goals:**
- One written rule for errors, style JSON and change detection, checked when changes are written and reviewed.
- No argument check that only debug builds run.

**Non-Goals:**
- Changing errors that already follow the rule, such as the `StateError` and `ArgumentError` of `MapigradeController` calls.
- Assertions in `lib/src/texture/` and other internal code that check the package's own invariants.
- A lint that finds `assert` on arguments; the rule is applied in review and by the `openspec/config.yaml` rule.

## Decisions

### D347: The conventions are requirements of the package-api spec

The `package-api` spec already holds the naming rule for the whole API, and its API tests check it. The three new requirements go next to it. `openspec/config.yaml` gets one rule each for `proposal`, `specs` and `design` that points to them, so that a change applies them when it is written.

Alternatives: a document in `docs/`, rejected because it would repeat the spec and nothing checks it; rules only in `openspec/config.yaml`, rejected because the config shapes how artifacts are written but isn't a requirement that review or archive checks.

### D348: A const constructor stays const; the widget that receives the value checks it

A `const` constructor can't run code other than assertions. `MapigradeMarker` and `LayerAlignment.prediction` stay `const`, and the widget that receives the value checks it in its `build`: `MapigradeMarkers` checks each marker's altitude, and `MapigradeLayer` checks the lead. The error names the argument, and Flutter reports it at the receiving widget, which in debug builds shows that widget's creation location. `MapigradeMarkers` becomes a `StatelessWidget` that builds a private render object widget, because Flutter reports an error from `createRenderObject` at the parent widget instead. The constructors' assertions are removed, because the package-api rule allows assertions only for the package's own invariants.

Alternative: drop `const`. Rejected: applications build marker lists with `const` constructors so that Flutter can skip rebuilding them, and dropping `const` breaks their code at compile time to move an error message one level up.

### D349: Header rules are checked in the constructor

The `HttpHeaderRule` constructor throws an `ArgumentError` for an invalid name, a control character in a value, and the managed names it documents. The message names the header and doesn't contain the value, which can be secret. The core keeps its own check, so that the C ABI rejects such headers from any caller. A rule with a managed name thus fails at the constructor call instead of later as a `MapigradeCreateException`.

### D350: The newest claim takes a controller; a conflict throws after the frame

Flutter can mount the widget that a controller moves to before it deactivates the widget that the controller moves from: in a list of keyed children it inflates the new children first, and deactivates the old ones afterwards. A check in `initState` can't tell such a move from a real conflict, and before this change the claim was released only in `dispose`, at the end of the frame.

The newest claim therefore takes the controller at once. A widget marks its claim inactive in `deactivate`, and claims again in `activate`. If the widget that had the controller is still active at the end of the frame, the widget that claimed it second rebuilds and throws the `StateError` from its `build`, so that Flutter reports it at that widget. A map widget moved with a `GlobalKey` keeps its controllers and its pending camera commands, because `deactivate` doesn't release them.

Alternatives: throw in `initState`, rejected because it throws for a controller moved between keyed siblings; release in `deactivate`, rejected because it cancels the pending camera commands of a map moved with a `GlobalKey`.

### D351: The API tests check the widget prefix

The API test of each package resolves its main library, and for each exported class that is a subtype of `Widget`, checks that its name starts with `Mapigrade`. All exported widgets already do: `MapigradeMap`, `MapigradeLayer`, `MapigradeMarkers`, `MapigradePolylineLayer`.

## Risks / Trade-offs

- [Applications that pass invalid arguments now fail in release builds] → That's the purpose; the CHANGELOG entries are marked **BREAKING** and state the migration. Epic Ride Weather is checked with a release build before the release.
- [A check reported at the receiving widget (D348) is one level away from the constructor call] → The message names the argument and, for markers, the marker's index.
- [A conflicting claim is reported one frame after the widget is inserted (D350)] → Until then the widget that claimed second has the controller. Widget tests cover two widgets with one controller, a controller moved between keyed widgets in one rebuild, and a map moved with a `GlobalKey`.
- [Checks on every build cost time] → The rule limits them to linear time in the number of arguments, IDs or list entries, without walking JSON.

## Migration Plan

Applications pass valid arguments, and give each controller to one map widget at a time. Applications that handled a `MapigradeCreateException` for an invalid header rule handle the `ArgumentError` where they create the rule instead.
