# SlovoKlad updates

Packaged executables use the public GitHub Releases of
`Ikuyu/SlovoKlad`. No Cloudflare bucket, API token, payment method, or
runtime secret is required.

The updater requests the stable GitHub URL for the `update-manifest.json`
asset of the latest public release. GitHub redirects that URL to the current
release asset. The manifest
contains the release version and a platform-specific download URL and SHA-256
digest for each published executable.

Example manifest shape:

```json
{
  "version": "0.15.0",
  "platforms": {
    "linux-x86_64": {
      "url": "https://github.com/Ikuyu/SlovoKlad/releases/download/v0.15.0/slovoklad-linux-x86_64",
      "sha256": "<64-character-sha256>"
    },
    "linux-aarch64": {
      "url": "https://github.com/Ikuyu/SlovoKlad/releases/download/v0.15.0/slovoklad-linux-aarch64",
      "sha256": "<64-character-sha256>"
    },
    "windows-x86_64": {
      "url": "https://github.com/Ikuyu/SlovoKlad/releases/download/v0.15.0/slovoklad-windows-x86_64.exe",
      "sha256": "<64-character-sha256>"
    },
    "macos-arm64": {
      "url": "https://github.com/Ikuyu/SlovoKlad/releases/download/v0.15.0/slovoklad-macos-arm64",
      "sha256": "<64-character-sha256>"
    },
    "macos-x86_64": {
      "url": "https://github.com/Ikuyu/SlovoKlad/releases/download/v0.15.0/slovoklad-macos-x86_64",
      "sha256": "<64-character-sha256>"
    }
  }
}
```

The updater validates the manifest, requires HTTPS, checks the platform and
version, downloads the executable beside the installed executable, and verifies
its SHA-256 digest before replacement. GitHub's release download redirects are
followed over HTTPS.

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

The terminal emulator selected at build time is used only by the generated
desktop launcher. An in-app update does not prompt for a terminal name or open
a second terminal; it keeps the terminal session in which SlovoKlad is already
running.

## Publishing a release

Pushing a version tag such as `v0.15.0` starts
`.github/workflows/release-build.yml`. The workflow:

1. Builds the Linux x86-64, Linux ARM64, Windows x86-64, macOS ARM64, and macOS Intel
   executables on native GitHub-hosted runners.
2. Checks that the tag version matches `app_info.yml`.
3. Calculates SHA-256 digests and creates `update-manifest.json`.
4. Publishes the executables and manifest as public assets of the GitHub
   Release for that tag.

The workflow can also be started manually with an existing version tag.
Release assets are public because the SlovoKlad repository is public. The
workflow uses the repository's built-in `GITHUB_TOKEN`; no additional
Cloudflare or GitHub secret is needed.

The current updater supports Linux x86-64/ARM64, Windows x86-64, and macOS
Intel/ARM64 detection. The automated release workflow currently publishes
Linux x86-64/ARM64, Windows x86-64, and macOS ARM64/Intel builds. A platform not
included in a release manifest cannot receive a packaged update from that
release.
