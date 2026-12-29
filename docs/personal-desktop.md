# Personal desktop builds

`personal/desktop` contains the latest selected upstream release plus the patches from
[PR #196](https://github.com/sqlpxc/airhand/pull/196). The original PR branch and the
fork's default branch are intentionally left alone. Keep the upstream tag in the
rebase base, not in the fork's release tag namespace.

Pushes to `personal/desktop` in the fork build Apple silicon DMG and Windows x64
NSIS installers. After both pass, the workflow saves a GitHub release draft
with the installers and SHA-256 sums. GitHub Actions artifacts in a public
repository are downloadable by signed-in readers; do not put a private relay,
private keys, or signing credentials in these builds. The workflow
does not publish the draft or change the fork's Latest release.

Existing relay settings are retained on upgrade; new installations start at
localhost and must configure their relay in the app. Upstream auto-update is
not enabled in the personal builds. The DMG is not notarized and the Windows
installer is not Authenticode-signed. Verify the checksums before use.

## Personal Mac signing

The Mac job signs the app with a fixed self-signed code signing certificate
before creating the DMG. It mounts the finished image read-only and verifies
the signature and designated requirement against the bundle ID and signing
certificate. Local Tauri builds and upstream releases keep their own settings.
The first switch from an ad-hoc build may require granting Screen Recording
and Accessibility again. macOS can still show periodic privacy prompts.

Keep the self-hosted runner dedicated to trusted builds. The private key stays
in the runner account’s `~/Library/Keychains/airhand-personal.keychain-db`.
Back up that keychain securely before replacing the runner. Losing it or its
password requires a new identity and may invalidate existing permissions.

The GitHub environment `personal-desktop` allows only the `personal/desktop`
branch. Set `AIRHAND_MAC_RUNNER` to the registered runner name and store a
random 32-byte lowercase hex password in the environment secret
`AIRHAND_MAC_KEYCHAIN_PASSWORD`. Keep the password unchanged across builds.
For first-time provisioning only, set `AIRHAND_MAC_CERT_SHA256` to
`initialize`. After the first successful Mac job, replace it with the
lowercase fingerprint printed as `Airhand certificate SHA-256`. With this
pin, a missing keychain or a different certificate stops the build.

Before shipping a new rebase, confirm compatible relay/client versions and test
a disposable Mac and Windows host (normal connection, manual unlock, opt-in
automatic unlock, and view-only without automatic unlock). Both peers need
the fork build for the opt-in feature. The fork uses its own message IDs to
avoid collisions with upstream desktop features.
