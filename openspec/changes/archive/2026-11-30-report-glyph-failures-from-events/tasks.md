## 1. Native core

- [x] 1.1 Add `MLN_RUNTIME_EVENT_FLAG_MAP_GLYPHS_ERROR` to the map event mask, and in `OnEvents` emit `MAP_TEXTURE_EVENT_LOADING_FAILED` for each `MLN_RUNTIME_EVENT_MAP_GLYPHS_ERROR` with the glyphs payload, with the message of the design; verify with a native test that a style with a symbol layer whose `text-font` is `["Missing Font"]` and a `glyphs` URL to a missing `file://` directory reports a load failure that names the range and `Missing Font`, run against the pinned 769990a xcframework that `scripts/fetch_ffi_release.sh` unpacks (task 1.3)
- [x] 1.2 Remove the log callback: the `mln_log_set_callback` call, `OnLogRecord`, `log_callback_once`, `map_thread_owner`, `MapThreadOwnerScope` and `kGlyphFailurePrefix`, the test wrapper of `mln_log_set_callback` with `LogCallbackRegistrations` and `Log`, and the tests `GlyphFailureIsReportedAsLoadFailure` and `OtherLogRecordsAreNotReported`; verify that the native tests build and pass against the same xcframework
- [x] 1.3 Make `test/native/CMakeLists.txt` find the FFI of a hosted pin: in `third_party/maplibre-native-ffi-release/<MAPLIBRE_FFI_HOSTED_TAG>/`, where `scripts/fetch_ffi_release.sh` unpacks it, and check that the chosen `FFI_XCFRAMEWORK` exists, so that an override with `-DFFI_XCFRAMEWORK` works; verify that `cmake -S test/native` configures with the hosted pin after `scripts/fetch_ffi_release.sh`, without a local FFI build

## 2. Integration tests

- [x] 2.1 Verify that `resource_test.dart` passes on the Mac, the iPhone 13 and the Pixel against the pinned FFI, with the local FFI build moved aside, one background run per device

## 3. Docs

- [x] 3.1 State the fix in both package CHANGELOGs under "Unreleased", and remove the statements in the docs that the core installs a MapLibre log callback (search `docs/`, the READMEs and `CONTRIBUTING.md` for "log callback"); verify by reading the changed files
