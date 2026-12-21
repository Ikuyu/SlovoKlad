# Tebako v2 migration

SlovoKlad's packaging target is the current Rust-based Tebako v2 CLI and
three-part package format. Do not add new dependencies on the archived
Ruby/gem-era Tebako v1 implementation.

## First migration step

All platform builds use the v2 Ruby press flow. The canonical mode name is
`self-contained`; `fat` remains a deprecated CLI alias. The `Gemfile` identifies
the project as Ruby; the engine is resolved from project metadata rather
than an invented `--engine` switch. `-m self-contained` carries the runtime pair in
the executable, so the distributed file does not need a runtime download
on first launch. `--no-install` marks the package standalone-only: `tebako install` refuses
it, and Tebako does not lazily seed any carried artifacts into the shared
machine cache. The runtime pair remains carried in the fat package.
The content-specific package name remains the protection against payload
identity collisions between successive SlovoKlad builds.

The FriBidi native library used by the terminal text editor is copied into
`lib/native` during staging and loaded from the package first. Build runners
must provide the matching host-platform FriBidi library; release workflows
install it for Linux/macOS and provide the UCRT64 DLL for Windows. This avoids
requiring users to install FriBidi separately.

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
