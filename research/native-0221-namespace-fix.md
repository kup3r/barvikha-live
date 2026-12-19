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

## Validated artifact

- CI: https://github.com/kup3r/barvikha-live/actions/runs/50380519715 (attempt 2).
- Launcher source: `74e32bf2a16da71d10e8e1264850a813a766dd39`.
- All 667 namespace/catalogue checks passed; chat, names, snapshot/map, camera
  and physical-cell regressions passed, followed by the iPhoneOS Release build.
- IPA SHA-256: `ba30c0d2986c84b01adcf747db3b182d6a0b6c0c4e93806d0509e305319dc943`.
- Model expansion is byte-identical to 0.22.0. Its actual content ID is
  `2baaa66a5fef25a9603f16b258f9b8710bc8a98f93b1839010bd2397be6033cf`.
- See `native-0221-namespace-validation.json` and
  `native-0221-delivery-validation.json`. Physical iPhone and Metal activation
  remain untested; no Maze Host deployment or public-cache publication.
