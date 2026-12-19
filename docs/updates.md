# SlovoKlad updates

Packaged executables use a public HTTPS JSON manifest. The manifest contains the
latest application version and one independently downloadable executable for
each supported platform.

The manifest URL is configured through
`SLOVOKLAD_UPDATE_MANIFEST_URL`; the built-in URL remains unset until the
Cloudflare R2 bucket and public download domain are configured.

Example manifest shape:

```json
{
  "version": "0.15.0",
  "platforms": {
    "linux-x86_64": {
      "url": "https://<public-r2-domain>/linux-x86_64/slovoklad",
      "sha256": "<64-character-sha256>"
    },
    "linux-aarch64": {
      "url": "https://<public-r2-domain>/linux-aarch64/slovoklad",
      "sha256": "<64-character-sha256>"
    },
    "windows-x86_64": {
      "url": "https://<public-r2-domain>/windows/slovoklad.exe",
      "sha256": "<64-character-sha256>"
    },
    "macos-arm64": {
      "url": "https://<public-r2-domain>/macos-arm64/slovoklad",
      "sha256": "<64-character-sha256>"
    },
    "macos-x86_64": {
      "url": "https://<public-r2-domain>/macos-x86_64/slovoklad",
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

The terminal emulator selected at build time is used only by the generated
desktop launcher. An in-app update does not prompt for a terminal name or open
a second terminal; it keeps the terminal session in which SlovoKlad is already
running.

Cloudflare credentials are never included in the application; only the public
manifest and download URLs are used at runtime.
