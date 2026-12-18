# Personal desktop builds

`personal/desktop` contains the latest selected upstream release plus the patches from
[PR #196](https://github.com/sqlpxc/airhand/pull/196). The original PR branch and the
fork's default branch are intentionally left alone. Keep the upstream tag in the
rebase base, not in the fork's release tag namespace.

Pushes to `personal/desktop` in the fork build Apple silicon DMG and Windows x64
NSIS installers. After both pass, the workflow saves a GitHub release draft
with the installers and SHA-256 sums. GitHub Actions artifacts in a public
repository are downloadable by signed-in readers; do not put a private relay,
certificate material, or signing credentials in these builds. The workflow
does not publish the draft or change the fork's Latest release.

Existing relay settings are retained on upgrade; new installations start at
localhost and must configure their relay in the app. Upstream auto-update is
not enabled in the personal builds. The DMG is not notarized and the Windows
installer is not Authenticode-signed. Verify the checksums before use.

Before shipping a new rebase, confirm compatible relay/client versions and test
a disposable Mac and Windows host (normal connection, manual unlock, opt-in
automatic unlock, and view-only without automatic unlock). Both peers need
the fork build for the opt-in feature. The fork uses its own message IDs to
avoid collisions with upstream desktop features.
