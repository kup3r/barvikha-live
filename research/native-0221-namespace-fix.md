# iOS 0.22.1 (31): prepared model namespace

The 0.22.0 bundled expansion contains ten legitimate pedestrian basenames with
hyphens, including `arm-gen` and `kop-dps`. Prepared-runtime admission and both
skin-catalogue constructors rejected those names, although the atlas loader
already supported them. This prevented activation of the entire expansion.

Use one bounded ASCII basename policy for these three entry paths: lowercase
letters, digits, underscore and hyphen, 1–40 bytes. Paths, traversal components,
dots, whitespace, escapes and non-ASCII values remain invalid. Keep model IDs,
filenames, blobs, cache manifests and their content identities unchanged.

The build must execute the actual Swift namespace helper and both production
skin-catalogue constructors against the exact bundled index and skin JSON.
The regression covers all 300 pedestrian mappings, the ten rejected names,
unsafe names, invalid IDs and malformed tables. Packaging requires the matching
PASS report, rather than merely confirming that model blobs exist in the IPA.

This Foundation/CPU regression does not exercise Metal or a physical iPhone.
Install the hotfix over the existing app and retry cache/model installation;
do not delete the full source cache. Server 0.8 needs no update for this fix.
