## ADDED Requirements

### Requirement: Display of a cached view is independent of the cache's size
The time from a map's creation until it displays the first full frame of a view whose resources are all in the cache SHALL NOT increase with the number of resources in the cache. The first map that opens a cache file written by an earlier version of the package is excepted: it MAY take longer, once for that file.

#### Scenario: Large cache and small cache
- **WHEN** the same view, whose resources are all in the cache, is displayed by the first map of a new process once with a cache that holds at least 300 MiB of tiles and once with a cache that holds less than 10 MiB, with the same limit of 300 MiB
- **THEN** the times from the map's creation to its first full frame, measured over repeated loads on the same device, are in the same range for both caches
