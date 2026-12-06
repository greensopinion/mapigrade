## Context

See `proposal.md` for the motivation. Facts that shape the approach:

- The defect is in mln-rs, which mapigrade uses through MapLibre Native FFI. mapigrade creates one runtime per map, and each runtime has its own database object, so the size computation runs for every map.
- mapigrade submits `mln_runtime_set_maximum_ambient_cache_size` before it creates the runtime's map (D61), which is where the computation runs today. Without that call it runs at the runtime's first write.
- mapigrade main is pinned to the upstream FFI release 0.202612.2, which pins mln-rs 91a4796. mln-rs main has a breaking FFI change since that commit (#1425).

Measurements on a copy of the phone's cache file (322 MB, 78,598 pages, 8,046 tiles averaging 39 KB, 13 resources, no offline regions), as pages that SQLite 3.51 read with a 100-page cache on a Mac:

| Size computation | Pages read | Result |
| --- | --- | --- |
| As written | 29,850 (122 MB) | 312,360,756 |
| With the constant 12 for the three columns after `data` | 5,234 | 312,360,756 |
| With the indexes of D392 | 25 | 312,360,756 |
| From page counts | 2 | 319,750,144 |

On the phone, the call that computes the size completed after 1429.5 ms in a slow load and after 38 to 49 ms in fast loads. 3 of 28 recorded loads were slow.

Not verified on the phone: that the time is spent in the computation and not in opening the database or waiting for a lock of another runtime's connection.

## Goals / Non-Goals

**Goals:**

- The size computation reads a number of pages that does not increase with the bytes of cached data.
- The computed size is the value that mln-rs computes today, so the limit keeps its meaning.

**Non-Goals:**

- A workaround in mapigrade or in the application, such as reading the cache file before the first map.
- Sharing one runtime or one database among maps.
- Keeping the cache's maximum in the database. That is the change `keep-ambient-cache-maximum`.
- Explaining the slow load of 08:12:00 in the findings, which came 43 s after a scan.

## Decisions

### D391: Fix the defect in mln-rs

We fix the size computation in mln-rs and do not work around it in mapigrade.

- Deferring the call in mapigrade is unsafe: a write that runs before the call evicts the cache below 50 MB.
- Reading the cache file's pages into memory before the first map reduces 1.4 s to 30 to 45 ms only while the operating system keeps the pages, and every map still pays the 30 to 45 ms.

### D392: An index on the summed expression, without `accessed`

Each of `tiles` and `resources` gets an index on the expression that the size computation adds for a row, without the `accessed` term. The computation adds the constant 10 for `accessed`.

- SQLite answers the unchanged sum from the indexes, and maintains them in every write, so the write and evict paths don't change.
- Without `accessed` in the expression, the write of cache hits' `accessed` times does not write to the index. Verified with `EXPLAIN` on a copy of the phone's cache file.
- `accessed` has 10 digits until the year 2286, so the value is the one computed today.

Alternatives considered:

- **The constant 12 for the three columns after `data`, without an index.** Reads 5,234 pages on the phone's file, and still reads every row.
- **The size from page counts when no offline region exists.** Reads 2 pages, but gives 319.8 MB where the sum gives 312.4 MB and does not help a file with offline regions.
- **A size kept in the database and updated in every write.** Needs code in every write and evict path.
- **Reordering columns.** Same reduction as the constant 12, and rewrites the file.
- **Leaving `expires` and `must_revalidate` out of the index as well**, so a 304 response does not write to it. The value would be 10 too high for each row without an expiry. We offer it to the maintainers as a variant.

### D393: Add the indexes with schema version 7 (superseded by D407)

Version 7 of the schema adds the indexes `tiles_size` and `resources_size`. A new database has them, and a database of version 6 or earlier gains them in a migration at its first writable open. SQLite uses an index only when the query's expression is the index's expression, so a later change of the sum needs a new schema version whose migration creates the indexes again. A read-only open does not migrate and computes the size as today.

The user chose this on 2026-12-06 because a schema version is how mln-rs makes its other schema changes; if the maintainers want another approach, we change the fix then. It replaces the first implementation, which created indexes named `tiles_size_1` and `resources_size_1` at every writable open and left `user_version` at 6. The hosted build `maplibre-native-ffi-daaf2e1` has that first implementation, and tasks 2.3 to 2.5 ran with it.

Costs of the version change:

- A runtime without the fix deletes a database of version 7 as an unknown version and starts an empty one, so a rollback of the FFI pin empties the cache once.
- `merge_database` refuses a side database whose version differs from the main database's, so a side database of version 6 no longer merges.
- A hosted build with version 7 writes files that an upstream release would delete or misread if upstream takes another approach or uses version 7 for another change. This bears on the decision of task 4.1.

Alternatives considered:

- **Indexes created at open with a version in their names, `user_version` unchanged** (the first implementation). An earlier runtime still opens the file, and merges keep working. It needs a query of `sqlite_master` and a drop of other versions' indexes at every open, and a changed sum without a new version number uses the full scan with no error.
- **Compare the index's stored `CREATE INDEX` text with the expected text and recreate on a difference.** SQLite stores a normalized copy of the statement, so a difference for another reason recreates the indexes at every open, with no error.
- **A hash of the expression in the index name.** Needs no developer action on a changed sum, but is not how mln-rs makes schema changes.

### D407: Adopt the fix as merged in mln-rs, without a schema version change

The mln-rs maintainer declined the schema version change of D393 on 2026-12-06, because the cache file's format is shared with MapLibre Native C++, and revised the pull request. The user then decided not to release mapigrade with a schema version change, and we closed the release pull request that pinned the hosted build `maplibre-native-ffi-7ccfde7`. mapigrade adopts the fix as merged (mln-rs 00b8f0c23):

- `user_version` stays 6. A new database has the indexes `tiles_size_1` and `resources_size_1`; an existing database gains them at the first size computation by a writable runtime.
- The indexed expression is the length of `data` plus the length of the URL column, and the sum adds 32 for each row. `expires` and `must_revalidate` are not in the index, the variant that D392 offered.
- Setting a maximum that the database's pages in use already fit under does not compute the size. The size is then computed at the first write of a resource.

On a copy of the phone's file with macOS SQLite 3.51.0, the size query read 25 pages and the creation of the indexes read 5,228 pages.

Limitation: on Apple platforms mln-rs uses the system's SQLite. A SQLite earlier than 3.41 (iOS 15 and 16) does not compute the sum from the indexes alone and reads the table's rows, 5,223 pages on that file against 29,850 before the fix. The requirement excepts those systems.

mln-rs main has a breaking FFI change after 91a4796, so the hosted build has the merged commit cherry-picked onto 91a4796 (D394).

### D394: Verify with a hosted FFI build, then decide the pin with the user

We develop the fix on mln-rs main for the pull request, and cherry-pick it onto mln-rs 91a4796 for a hosted FFI build (the skill `maplibre-ffi-pin`) with the FFI commit of release 0.202612.2, because that FFI commit may not build against mln-rs main. We verify on the hosted build. Whether main is pinned to the hosted build, which makes the next release a beta, or waits for an upstream FFI release with the fix, is the user's decision at task 4.1.

### D395: Verify by measurement on the phone, before the public report

The verification first finds a procedure that produces the slow load in every run on the current build, such as a load directly after a restart of the phone, and then runs the same procedure with the fix. Without such a procedure, loads without a slow one prove nothing, because only 3 of 28 loads were slow. The issue and the pull request are opened after this verification, so that the reported cause is confirmed on the phone.

The scenario of the new requirement compares loads with a large and a small cache, and is validated with the diagnostic trace on the iPhone 15 Pro Max. It states no duration, because a duration depends on the device and the view. An automated test that asserts a duration would fail intermittently on shared runners. mln-rs gets a test that asserts the query plan uses the indexes, which is deterministic.

## Risks / Trade-offs

- [The mln-rs maintainers reject an index in the schema] → The issue lists the alternatives of D392. We rework this change when that happens.
- [The verification shows that the scan is not the cause, or not the only one] → Stop and report before any public action (D395). The trace separates the size call's completion from the first cache read.
- [The first open after the update creates the indexes, which reads every resource row once] → 0.44 s on the Mac for the phone's file, and 470 ms on the phone until the cache size call completed (task 2.5). The requirement excepts this open.
- [A hosted pin on main blocks a non-beta release] → D394 leaves the decision to the user.
- [Every write of a tile's data updates one more index entry] → Task 2.3 compares write time with and without the index in mln-rs.

## Migration Plan

The cache file needs no migration by the application: the fixed runtime adds the indexes at its first size computation (D407). Rollback: pin the previous FFI build. Its runtime opens the cache file with the indexes, and SQLite keeps them up to date.
