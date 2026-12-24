# Tebako v2 migration

SlovoKlad's packaging target is the current Rust-based Tebako v2 CLI and
three-part package format. Do not add new dependencies on the archived
Ruby/gem-era Tebako v1 implementation.

## Runtime contract and upstream validation

The host-package-path contract is available in Tebako v2.8.109 and
tebako-runtime-ruby v0.17.26. At application startup, read
`ENV['TEBAKO_PACKAGE_PATH']`:

- A non-empty value is the absolute canonical path of the installed package
  file, with symlinks resolved.
- An empty or absent value means that a host package path is unavailable.
  Managed runs, bare-image checks, and standalone runtimes must not guess one.
- The value is inherited by child processes.
- Never substitute `Process.argv0`, `$0`, or the runtime executable when the
  variable is absent.

The upstream runtime project reports real pressed-app coverage for Windows
x64 (normal launch, symlink launch, managed-run absence, child inheritance,
nested-package override, and update replacement) and Linux x86_64/aarch64
(normal launch, symlink launch, managed-run absence, child inheritance, and
update replacement). These are upstream results, not SlovoKlad's own
end-to-end updater acceptance tests.

The Ruby 4.0.10 runtime pair v0.17.26 is now published for all eight supported
runtime platforms. The upstream registry on `main` confirms the platform
artifacts, SHA-256 values, and per-line release shard tags below. The registry
is the machine-readable source of truth:
`tamatebako/tebako-runtime-ruby/tpkg-registry.yaml`, entry
`payloads[ruby].versions[4.0.10-0.17.26]`.

| Platform | Artifact | SHA-256 | Release tag |
| --- | --- | --- | --- |
| x86_64-linux-gnu | `tebako-runtime-0.17.26-ruby-4.0.10-linux-gnu-x86_64` | `5d267102e783a83609eda0f53f9773d23696f9bf36099a10128963cba96138d2` | `v0.17.26-ruby4.0-linux-gnu` |
| aarch64-linux-gnu | `tebako-runtime-0.17.26-ruby-4.0.10-linux-gnu-arm64` | `61b61ae817dec25e2058377898f5ac4f27d2ff4eeb437ae0042c0de1c9a7a516` | `v0.17.26-ruby4.0-linux-gnu` |
| x86_64-linux-musl | `tebako-runtime-0.17.26-ruby-4.0.10-linux-musl-x86_64` | `9b6ed8957a641e98bf451c793a7dcfb69b574b856b6da84716b3f91ca38d0f9b` | `v0.17.26-ruby4.0-linux-musl` |
| aarch64-linux-musl | `tebako-runtime-0.17.26-ruby-4.0.10-linux-musl-arm64` | `5c309a0196323b030a5492b34bd727f96bd596ea3de160684211fcdd4d6c256c` | `v0.17.26-ruby4.0-linux-musl` |
| x86_64-macos | `tebako-runtime-0.17.26-ruby-4.0.10-macos-x86_64` | `00b9ef3b72e2b0ec92f67a4f93e65a06b350357b332737a1903c041f11ea9eb9` | `v0.17.26-ruby4.0-macos` |
| aarch64-macos | `tebako-runtime-0.17.26-ruby-4.0.10-macos-arm64` | `aa650aee9f9b0c5a90c33998c5ae474cc0489cbe1704777f80180b2145ee96ba` | `v0.17.26-ruby4.0-macos` |
| x86_64-windows-ucrt | `tebako-runtime-0.17.26-ruby-4.0.10-windows-ucrt64` | `dcfea6c45829c3cc341af6874cf6e5c28bd27f88716af590837f3b245823050a` | `v0.17.26-ruby4.0-windows` |
| aarch64-windows-ucrt | `tebako-runtime-0.17.26-ruby-4.0.10-windows-ucrt-arm64` | `16dc9431d4e5fcd1c56f9b38eb8a62121c7705018ce2242f1ee2d74e39834aec` | `v0.17.26-ruby4.0-windows` |

The registry default for Ruby 4.0.10 is now `4.0.10-0.17.26`. SlovoKlad's
`build.rb` selects Ruby 4.0.10 by default; Tebako resolves the matching
runtime pair from its registry. Use Tebako CLI 2.8.109 or newer; 2.8.110 is
recommended. Verify a downloaded runtime artifact against its published
`.sha256` sidecar before using it.

Runtime v0.17.27 / Tebako v2.8.110 also includes the fix for launching a
second pressed package from within a packaged payload (the nested-package
boot issue tracked upstream in Tebako PR #1317). That edge is distinct from
SlovoKlad's current updater flow, which replaces the currently running
package; v0.17.26 is sufficient for that updater scenario.

## First migration step

All platform builds use the v2 Ruby press flow. The canonical mode name is
`self-contained`; `fat` remains a deprecated CLI alias. The `Gemfile`
identifies the project as Ruby; the engine is resolved from project metadata
rather than an invented `--engine` switch. `-m self-contained` carries the
runtime pair in the executable, so the distributed file does not need a
runtime download on first launch. `--no-install` marks the package
standalone-only: `tebako install` refuses it, and Tebako does not lazily seed
any carried artifacts into the shared machine cache. The runtime pair remains
carried in the self-contained package.

The FriBidi native library used by the terminal text editor is copied into
`lib/native` during staging and loaded from the package first. Build runners
must provide the matching host-platform FriBidi library; release workflows
install it for Linux/macOS and provide the UCRT64 DLL for Windows. This avoids
requiring users to install FriBidi separately.

The release build still produces the existing stable SlovoKlad executable
filenames. This keeps the publishing layout unchanged while the package
internals are migrated.

## Updater behavior and migration boundary

The packaged updater reads `TEBAKO_PACKAGE_PATH` as its only self-update
target. It fails closed if the variable is missing, empty, or does not identify
an existing file. It does not fall back to `Process.argv0` or the runtime
executable.

On Linux and macOS, the downloaded package is verified by SHA-256 and
atomically replaces the target package with a same-directory rename. On
Windows, replacement is scheduled after the current process exits. The
updater unit tests cover the path contract and replacement mechanics; a
real packaged SlovoKlad update-and-restart test is still required on each
release platform before production publication is enabled.

Do not publish a v2 executable to the production update manifest while v1
installations may still consume it. The v1-era updater derives its replacement
target from `Process.argv0`; on the affected macOS runtime this resolves to
the shared Tebako runtime, not the SlovoKlad package. Replacing that path could
damage the shared runtime. Do not promise an in-place v1-to-v2 update.

Production uploads from `.github/workflows/release-build.yml` are gated by
the repository Actions variable `SLOVOKLAD_ENABLE_V2_UPDATER=true`. Leave
this variable unset (or set to any other value) until all of the following
are complete:

1. A supported migration procedure for existing v1 installations is
   documented and tested without overwriting user data or shared runtimes.
2. The Tebako host-package-path contract is available in the runtime shipped
   with the SlovoKlad package.
3. Real packaged SlovoKlad update tests prove that the updater replaces the
   v2 package, never the shared runtime, and successfully restarts on every
   release platform.
4. Production update publication and rollback have been tested.

Until then, v2 release artifacts may be built and inspected, and isolated
test publishing remains separate; the production update manifest must remain
unchanged. Existing v1 users must use a separately documented/manual
migration once that procedure is approved.

## Remaining migration work

- Confirm the actual Tebako CLI and Ruby runtime versions embedded in each
  SlovoKlad artifact, including the selected v0.17.26 pair on every build
  platform.
- Add and run real packaged SlovoKlad update-and-restart acceptance tests on
  Linux x86_64, Linux aarch64, macOS arm64, and Windows x64.
- Confirm that a failed download, invalid digest, interrupted replacement,
  or failed restart leaves a recoverable package and preserves user data.
- Document and test a supported v1-to-v2 migration without replacing shared
  runtimes or overwriting user data.
- Keep the existing update manifest and publishing URLs stable until those
  safety gates and rollback tests pass.

## Safety rule

Never run the packaged updater against a production installation as a test.
Use isolated version-A/version-B installations, preserve user data and
runtime caches, and verify that the target is exactly the package path
provided by `TEBAKO_PACKAGE_PATH` before allowing replacement.
