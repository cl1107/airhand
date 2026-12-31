# Personal desktop builds — Airhand 0.6

The upstream baseline is `v0.6.0` (7511e0fc98e784588c279db8c4f0dec1983c7292).
The last Tauri-based personal desktop revision is 3bd45d3e4e62105b8f77a15d53bd87b86d13369b;
the old installer draft and Git history remain available as rollback references.
The three previously merged upstream changes (#406, #408, #409) are already included in v0.6.0.

## Compatibility / upgrade

**Do not perform a mixed-version rollout.** Version 0.6 reorganizes the desktop,
mobile, relay and web applications and does not automatically migrate 0.5
settings. Follow upstream's upgrade guidance: back up data, keep working
installation/access available, update matching endpoints together, and pair again
if required. Uninstalling the iOS/Android app clears its local settings and saved
devices. The AltStore source is independent of desktop builds; do not install a
new phone client until the intended host and any relay are compatible.

## Personal functionality

- Optional automatic unlock uses the operating system credential store on the
  controller, keyed by the authenticated host public key. It is not a general
  authentication bypass, password storage in a relay, or an agent/mobile/web
  feature. Fresh pairing, read-only control, applications, and terminal sessions
  must not initiate automatic unlock. Re-enable only for an explicitly selected
  saved host as needed. OS lock-screen implementations can vary.
- The Mac independent extension-screen connection requests local cursor rendering
  by default, with an opt-out and fallback to host-drawn cursor when the host
  does not confirm support. Game mode and view-only policy remain authoritative.
- Desktop display selection follows the primary display by default across a
  reconnect or changed virtual-screen topology. Retain a deliberate manual
  selection where it remains identifiable instead of treating a recycled index
  as the same monitor.

## Delivery

Only the protected, owner-push `personal/desktop` branch uses the dedicated
non-admin Mac ARM64 runner and hosted Windows x64. The original candidate
passed Windows tests and packaging, but hosted Mac acquisition repeatedly
failed. The owner authorized Mac mini validation on the protected branch;
full native tests run before signing and packaging, and the previous 0.5.8
installers and branch remain available. Scheduled upstream builds stay hosted.
Use `[mac-only]` in an owner-push commit message for Mac-only validation;
Windows is not scheduled and the draft release step is skipped. A normal push
builds both installers. The Mac runner downloads the selected Xcode's official
Metal toolchain when absent, without sudo; a failed download must be resolved
before building.
The normal production workflow makes an owner-only draft release with both installers and
SHA256SUMS.txt, without publishing a public Latest release. The Mac package is
not Apple-notarized; Windows is not Authenticode-signed. A matching signing identity does not guarantee that macOS
will preserve TCC permissions; confirm accessibility and Screen Recording.

Existing personal Mac keychain settings and its pinned certificate are retained.
A missing or wrong signing key is a blocker, not a reason to silently replace it.
Do not allow upstream automatic builds or untrusted PRs to run on the personal
Mac mini. Never include private relay addresses or credentials in artifacts.

## Acceptance checklist

- Protocol/core tests: confirmed full-control unlock only, malformed/duplicate
  requests are rejected, no credentials in logs or serialized profile.
- Mac/Windows native builds and OS-specific installer validation; retain the
  fixed signing identity and verify mounted DMG signature on owner runner.
- Real controlled acceptance on a disposable matched-version pair: initial
  pairing, reconnect and lock/unlock, failure without saved/valid password,
  view-only and non-desktop modes without credential access.
- Mac extension screen: local cursor, opt-out and unsupported-host fallback;
  verify host cursor, game mode and reconnect.
- Windows virtual displays: default follows primary on reconnect, explicit
  manual selection survives a stable display, recycled index gets a fresh
  picture, single-display settings remain accessible.
- Compare native vs Auto on iOS on the same small-text sample and host scaling;
  LAN direct and off-LAN relay are independent checks.

Build and test reports are not a substitute for interactive acceptance on the
actual paired hardware. No existing installed host is changed by building this
branch.
