## Context

See proposal.md for the motivation.

Today the core reports a failed glyph range through a process-global MapLibre log callback (`mln_log_set_callback`, installed once in `MapTexture` initialization with `std::call_once`). `OnLogRecord` passes an error record of the style log event whose text starts with `kGlyphFailurePrefix` ("Failed to load glyph range") as `MAP_TEXTURE_EVENT_LOADING_FAILED` to the map whose map thread logged it, which the thread-local `map_thread_owner` names. The approach depends on MapLibre's log text and on the logging thread, and it replaces any log callback that the application set through the FFI.

mln-rs 34f4215 logs the failure with structured fields ("Failed to load a glyph range", with `range` and `font_stack` fields), and it raises a map event for it: the FFI at 769990a delivers `MLN_RUNTIME_EVENT_MAP_GLYPHS_ERROR` with the payload `MLN_RUNTIME_EVENT_PAYLOAD_GLYPHS` (`mln_runtime_event_glyphs`: `font_stack`, `font_count`, `first`, `last`, `font_face`) and the error text as the event's `message`. mln-rs raises it from the glyph store each time a range fails (`crates/mln_engine/src/text/glyph_store.rs`, at mln-rs `ff5be29`).

Each `MapTexture` has its own runtime and one map, and `OnEvents` receives the events of that runtime, so an event belongs to the map without a lookup.

## Goals / Non-Goals

**Goals:**
- Report every failed glyph range as a load failure of the map that requested it, with a message that names the range, the font stack and the cause.
- Stop replacing the application's FFI log callback.

**Non-Goals:**
- Sprite failures (`MLN_RUNTIME_EVENT_MAP_SPRITE_ERROR`). They aren't reported today, and the rule that a failure is reported once while the map retries needs a decision for a sprite whose image and JSON both fail. They get a change of their own.
- Reporting `MLN_RUNTIME_EVENT_MAP_GLYPHS_REQUESTED` or `…_LOADED`, or a recovery after a failure.

## Decisions

### Report from the glyph error event

The map event mask gets `MLN_RUNTIME_EVENT_FLAG_MAP_GLYPHS_ERROR`, for maps that own their camera and maps whose camera Dart owns. `OnEvents` turns each `MLN_RUNTIME_EVENT_MAP_GLYPHS_ERROR` with a glyphs payload into `MAP_TEXTURE_EVENT_LOADING_FAILED`. Dart needs no change: the widgets already report `LoadingFailed` as `MapigradeLoadException`, once per message.

Alternative considered: keep the log callback and match the new structured record. Rejected because it keeps the dependency on log text, the thread-local owner, and the replacement of the application's callback, and the event exists for this purpose.

### The message

The core builds the message from the payload and the event's message:

- a range of a glyph PBF: `Failed to load glyph range <first>-<last> for font stack <fonts>: <error>`;
- a font file (`font_face` true): `Failed to load the font file for font stack <fonts>: <error>`;

where `<fonts>` is the font stack's names joined with `, `, and `<error>` is the event's message, or `unknown error` when it is empty. The message of one range stays the same for each failed attempt, so the widgets' de-duplication by message reports it once until the style changes. The first form keeps the start of the message that the log callback reported, "Failed to load glyph range".

### Remove the log callback

The core no longer calls `mln_log_set_callback`. `OnLogRecord`, `log_callback_once`, `map_thread_owner`, `MapThreadOwnerScope` and `kGlyphFailurePrefix` are removed, with the test wrapper of `mln_log_set_callback` and the tests that call it (`GlyphFailureIsReportedAsLoadFailure`, `OtherLogRecordsAreNotReported`). Without a callback, MapLibre writes every record to the platform's log, as the callback's `MLN_LOG_SEVERITY_FLAG_ALL` platform severities did.

### Native test with a real failure

A native test loads a style with a GeoJSON point, a symbol layer with `text-font` `["Missing Font"]`, and a `glyphs` URL that points to a missing `file://` directory, renders it, and checks that one `MAP_TEXTURE_EVENT_LOADING_FAILED` names the range and the font stack. It needs no network access and no injected events.

## Risks / Trade-offs

- [mln-rs raises the event for each attempt at a range that keeps failing] → The message is the same for each attempt, and the widgets report it once.
- [A style whose symbol layers use many ranges of a missing font] → One failure per range, as the log callback reported before mln-rs #1140.
- [An FFI that doesn't deliver the event] → The pinned 769990a delivers it; the native test and the integration test fail if a later pin doesn't.
