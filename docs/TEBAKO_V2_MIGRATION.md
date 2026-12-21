# Tebako v2 migration

SlovoKlad's packaging target is the current Rust-based Tebako v2 CLI and
three-part package format. Do not add new dependencies on the archived
Ruby/gem-era Tebako v1 implementation.

## First migration step

All platform builds must use the v2 Ruby engine and its
`self-contained` package mode. A self-contained v2 package carries the
runtime executable and runtime environment image as package slots.
SlovoKlad also uses `--no-install`: the distributed app is a standalone
executable, not a Tebako-managed installed payload. In v2 this freezes
`tebako install` attempts and suppresses lazy seeding of carried artifacts
into the shared cache, avoiding cross-version payload identity collisions.

The release build still produces the existing stable SlovoKlad executable
filenames. This keeps the publishing layout unchanged while the package
internals are migrated.

## Remaining migration work

- Verify the v2 press and cold-start behavior on macOS ARM64 first, then
  Windows, Linux x86_64/ARM64, and macOS x86_64.
- Replace the v1-era packaged updater assumptions. An application update
  must identify and atomically replace the SlovoKlad package itself; it must
  never select a shared runtime path as the update target.
- The v2 launcher ABI currently passes the package as the special `self`
  token in `--tebako-image self:<slot>:<mount>`. The driver parses that
  token but the documented Ruby-facing contract does not expose the
  resolved host package path. Do not assume `Process.argv0` or `$0` is that
  path. We need an explicit, documented driver-provided environment
  variable/API (requested upstream) before the app updater can safely
  locate its own package.
- Add an end-to-end test that records the actual executable/package path
  exposed by that driver contract on a real v2 macOS ARM64 package. Mocked
  argv values are not sufficient.
- Confirm Gemfile/Bundler deployment and native extensions on every target
  platform. The lockfile currently contains native platform variants for
  macOS ARM64 and Linux x86_64; other platforms need explicit validation.
- Keep the existing update manifest and publishing URLs stable until a
  tested migration path for existing v1 installations is available.

## Safety rule

Do not run the packaged updater against a test installation until the v2
package-path handoff is proven by a real packaged macOS ARM64 end-to-end
test. Preserve existing runtime caches and backups during this work.
