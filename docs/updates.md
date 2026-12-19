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
its SHA-256 digest before scheduling replacement. The replacement helper waits
for SlovoKlad to exit, replaces only the executable, and starts the new version.
Cloudflare credentials are never included in the application; only the public
manifest and download URLs are used at runtime.
