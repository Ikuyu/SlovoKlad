# SlovoKlad updates

Packaged executables and the update manifest are hosted in the one.com webspace
at `https://tope.nu/updates.slovoklad/`. GitHub Actions uploads release files
over SFTP using the repository secret `ONECOM_SFTP_PASSWORD`.

The updater requests `https://tope.nu/updates.slovoklad/update-manifest.json`.
The manifest contains the release version and a platform-specific HTTPS download
URL and SHA-256 digest for each published executable.

Example manifest shape:

```json
{
  "version": "0.16.1",
  "platforms": {
    "linux-x86_64": {
      "url": "https://tope.nu/updates.slovoklad/slovoklad-linux-x86_64",
      "sha256": "<64-character-sha256>"
    },
    "linux-aarch64": {
      "url": "https://tope.nu/updates.slovoklad/slovoklad-linux-aarch64",
      "sha256": "<64-character-sha256>"
    },
    "windows-x86_64": {
      "url": "https://tope.nu/updates.slovoklad/slovoklad-windows-x86_64.exe",
      "sha256": "<64-character-sha256>"
    },
    "macos-arm64": {
      "url": "https://tope.nu/updates.slovoklad/slovoklad-macos-arm64",
      "sha256": "<64-character-sha256>"
    },
    "macos-x86_64": {
      "url": "https://tope.nu/updates.slovoklad/slovoklad-macos-x86_64",
      "sha256": "<64-character-sha256>"
    }
  }
}
```

The updater validates the manifest, requires HTTPS, checks the platform and
version, downloads the executable beside the installed executable, and verifies
its SHA-256 digest before replacement.

On Linux and macOS, the downloaded file atomically replaces the executable on
disk; SlovoKlad then uses `exec` to start the new version in the same process.
This keeps the current terminal session and its standard input/output attached.
On Windows, where a running executable cannot be replaced, a PowerShell helper
waits for SlovoKlad to exit, replaces the executable, and starts the new version
in the existing console. The original SlovoKlad command-line arguments are
preserved on all platforms.

For source installations, the updater performs a fast-forward-only Git update
and restarts the Ruby entry point with the original application arguments and
inherited environment and working directory. It does not rerun an arbitrary
shell wrapper's post-launch commands.

The terminal emulator selected during installation is used only by the generated
desktop launcher. An in-app update does not prompt for a terminal name or open
a second terminal; it keeps the terminal session in which SlovoKlad is already
running.

## Isolated updater testing

The manual `workflow_dispatch` test mode publishes only to
`https://tope.nu/updates.slovoklad/test/`. It never changes the production
`update-manifest.json` or production executable URLs.

Run **Build and publish release executables** manually with:

- `test_publish: true`
- `platform: all` to build all five supported targets, or select one target
- leave `tag` empty to generate a version newer than the current production
  version (for example `0.16.4-test.42`)
- leave `publish: false`

The workflow creates a manifest containing only the platforms built in that
run and uploads those executables plus the manifest to the isolated `/test/`
directory. The updater URL for packaged test builds is selected at launch with
the environment variable:

```sh
SLOVOKLAD_UPDATE_MANIFEST_URL=https://tope.nu/updates.slovoklad/test/update-manifest.json
```

Set that variable only in the test process environment. Do not change the
production manifest URL or test an existing production installation. The
test package updater replaces its own package, so use a separate test copy
and back up any test data.

### Testing source/GitHub installations

The source updater deliberately follows `origin/main`. To test an update,
create a disposable clone, keep its branch named `main`, and move only that
clone back to a previous release. For example:

```sh
git clone https://github.com/Ikuyu/SlovoKlad.git SlovoKlad-update-test
cd SlovoKlad-update-test
git reset --hard v0.16.2
```

Install dependencies in that disposable clone using the normal source
installation procedure, then launch SlovoKlad from that clone and run its
in-app update check. It should detect commits on `origin/main`; confirm the
update and verify that the clone advances to the current `main` version.
Do not run these commands inside your normal installation or working repo.

### Platform acceptance matrix

For each available platform, test a disposable older source install and an
older standalone package separately. Record the starting version, offered
version, update result, resulting version, and whether the same terminal
session and original command-line arguments are preserved. On Windows also
confirm that the delayed replacement helper exits cleanly. The Linux ARM64
and macOS Intel builds require matching hardware or a suitable native runner
environment; do not treat cross-architecture emulation as equivalent to a
native acceptance test.

## Publishing a release

Pushing a version tag such as `v0.16.1` starts
`.github/workflows/release-build.yml`. The workflow:

1. Builds the Linux x86-64, Linux ARM64, Windows x86-64, macOS ARM64, and macOS Intel
   executables on native GitHub-hosted runners.
2. Checks that the tag version matches `app_info.yml`.
3. Calculates SHA-256 digests and creates `update-manifest.json`.
4. Uploads all five executables to one.com over SFTP, then uploads the manifest
   last so clients only see the new version after all binaries are present.

The workflow can also be started manually with an existing version tag. Add
`ONECOM_SFTP_PASSWORD` under the repository's Settings → Secrets and variables
→ Actions → New repository secret. Use the SFTP password for the account
`cu3xil2vh_ssh`; never commit it to the repository.

The current updater supports Linux x86-64/ARM64, Windows x86-64, and macOS
Intel/ARM64 detection. The automated release workflow currently publishes
Linux x86-64/ARM64, Windows x86-64, and macOS ARM64/Intel builds. A platform not
included in the manifest cannot receive a packaged update from that release.
