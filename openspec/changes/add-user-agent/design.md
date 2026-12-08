## Context

See `proposal.md` for the motivation. Facts that shape the approach, read from the source of the FFI of release 0.202612.2 and its mln-rs:

- `mln_runtime_options.user_agent` sets the `User-Agent` of the runtime's HTTP requests. Empty means mln-rs's default, `mln-rs/<version>`. mln-rs sends the value as given. `mln_runtime_create` returns `MLN_STATUS_INVALID_ARGUMENT` for a value that is empty after trimming or that contains a byte other than horizontal tab and 0x20 to 0x7E.
- A header rule may contain `User-Agent`. The transports send the runtime's value only when the request's rule headers contain no `User-Agent`, so a request has one `User-Agent` header. `Accept` has the same behavior, and `HttpHeaderRule` already allows it.
- On a redirect to another origin (scheme, host and port), the transports for Apple platforms and for Android drop the rule's headers and send the runtime's value as `User-Agent`.
- mapigrade creates one runtime per map, so a parameter of a map widget corresponds to one runtime option. The native core already reads the header rules only when it creates the map.
- The list of header names that `HttpHeaderRule` rejects exists only in `packages/mapigrade/lib/src/http_header_rule.dart`. The native core has no copy.
- `packages/test_harness/integration_test/resource_test.dart` serves styles and tiles from a local `HttpServer` and passes `httpHeaders`.
- mapigrade has no native library on web, so web needs no decision.

## Goals / Non-Goals

**Goals:**

- An application sets the `User-Agent` of all of a map's requests with one parameter.
- An application sets a `User-Agent` for some URLs with `HttpHeaderRule`, with the semantics that every other header has.

**Non-Goals:**

- A default that names the application without the application's code. It needs the bundle identifier and version from platform code.
- Product tokens that mapigrade appends to the application's value.
- Changing the `User-Agent` of a map after its creation.
- A process-wide setting. The value is per map, as the header rules are.

## Decisions

### D408: A parameter for the default and a rule header for the override

Add the parameter `defaultUserAgent` to both map widgets, and allow `User-Agent` in `HttpHeaderRule`. This is the structure of the FFI: a default per runtime, and a rule's value that replaces it for the requests the rule matches.

Alternatives:

- The parameter only, with `HttpHeaderRule` still rejecting `User-Agent`. The developer would then set every header through rules except `User-Agent`, which the FFI no longer requires.
- The rule header only. A request that matches an earlier rule doesn't get the `User-Agent` of a later `**` rule, and a request after a redirect to another origin gets `mln-rs/<version>`.
- Treat a rule with the pattern `**` and a `User-Agent` as the default. The rule would then apply to requests that an earlier rule matched, which contradicts "the first matching rule only", and `**` would behave differently from `https://**` on a redirect.

### D409: The name `defaultUserAgent`

Name the parameter `defaultUserAgent`, not `userAgent`. The name states that a rule's `User-Agent` replaces it, so the parameter isn't a second way to set the same header. The parameter isn't an exported name, so the package-api naming rule doesn't apply.

The type is `String?`. `null` means that the map sends mln-rs's default. An empty string is an error (D411) and doesn't mean "no value", so that there is one way to state each case.

### D410: Send the value as given, and keep mln-rs's default

mapigrade passes the value to the FFI unchanged and appends no token for itself or for mln-rs. The application controls the complete header, which is what tile providers' policies ask for, and the value doesn't change with a mapigrade update.

Without the parameter, mapigrade doesn't set `mln_runtime_options.user_agent`, so the map sends the FFI's default, `mln-rs/<version>` today. mapigrade never chooses or changes a `User-Agent` itself: the header changes only when the application sets `defaultUserAgent` or a rule's `User-Agent` (confirmed by the user, 2026-12-07). Alternative: mapigrade builds a default that names itself. It identifies the application no better than `mln-rs/<version>`, and it would change what existing applications send.

### D411: Validate the default in Dart with mln-rs's check

One function in `mapigrade` checks the value: not empty, not only spaces and horizontal tabs, and every code unit is horizontal tab or 0x20 to 0x7E. It throws an `ArgumentError` named `defaultUserAgent`. The message may contain the value, which isn't secret.

- Both widgets call the function when they are inserted into the tree and when they are rebuilt, as the package-api requirement "Argument errors" states for a widget with a `const` constructor. `MapigradeLayer` is a stateless widget and calls it in `build`, where it already checks `alignment`. `MapigradeMap` calls it in `initState`, so that an invalid value creates no map, and in `build`. It doesn't call it in `didUpdateWidget`: Flutter shows an error widget for a throw from `build`, but a throw from `didUpdateWidget` failed a framework assertion in the widget test (`_dependents.isEmpty`).
- `MapTextureController.create` calls it too, so that code that creates a controller without a widget gets the same error.

The check is the same as mln-rs's, so `mln_runtime_create` doesn't fail on the value. If it fails anyway, the widget reports a `MapigradeCreateException` as for any failed creation.

A rule's `User-Agent` value keeps the check that every rule header has. mln-rs applies no stricter check to it.

### D412: Read the value at creation only

The widgets read `defaultUserAgent` when they create the map, as they read `httpHeaders`, because the FFI reads the option only in `mln_runtime_create`. A rebuild with a different valid value changes nothing. The doc comment and the README state it, and that a new `key` creates a new map. A rebuild with an invalid value still throws (D411).

### D413: Pass the value through `map_texture_create`

`map_texture_create` gets the parameter `const char* user_agent`, which is null or a NUL-terminated string. The native core copies it into the map object next to the header rules and sets `mln_runtime_options.user_agent` when it isn't empty. `MapTextureController.create` and the platform functions get the named parameter `defaultUserAgent`.

Alternative: a separate ABI function called before creation, as `map_texture_set_maximum_cache_size` is. That function sets a process-wide value, and the `User-Agent` is per map.

### D414: Verify with local HTTP servers, including a redirect

Extend `resource_test.dart`. The local server records the `User-Agent` header of each request. The cases are those of the scenarios of the `map-layer` requirement "Default User-Agent" and the scenario "User-Agent in a rule". For the redirect case, a second local `HttpServer` has a different port and therefore a different origin; the first server answers a tile request with a redirect to it.

Run the tests on macOS, the iPhone and Android, because each platform has its own transport.

## Risks / Trade-offs

- [The Android transport handles a rule's `User-Agent` or the redirect differently from what the source shows] → The integration tests of D414 run on Android. If a case fails, stop and report it; it would be an mln-rs defect.
- [An application expects a rule's `User-Agent` on the request after a redirect to another origin] → The doc comment of `HttpHeaderRule` and the README state that the request gets the default.
- [The hosted FFI build that main pins differs from release 0.202612.2 in mln-rs] → It contains the same FFI commit and a later mln-rs commit. The integration tests run against the pinned build.
- [An application sets a `User-Agent` that a tile provider blocks] → The application chooses the value. The README states the form that providers ask for: a product name and version, and a contact in a comment.
