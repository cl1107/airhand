# Personal Airhand automation

These workflows live on the fork's default branch, `main`, not the rebased
desktop branch. They use the repository-scoped, short-lived Actions token.

- **Automatic personal desktop releases**: every day 02:00 UTC (10:00 China time).
  Selects the latest official stable tag, rebases all personal commits on a
  GitHub-hosted Ubuntu runner, and bundles the immutable candidate. Hosted
  Mac and Windows runners test and build before the final job moves
  `personal/desktop` using an expected-old-SHA lease. Installers and
  SHA256SUMS are attached to an owner-only Release draft. A delivered version
  is skipped; an incomplete draft can be rebuilt without another rebase.
- **AltStore official iOS sync**: every day 04:40 UTC (12:40 China time).
  Checks existing and new official asset metadata, verifies the original IPA
  with the hash-pinned verifier from `altstore-source`, and updates only
  `source.json` after validation. It never installs or rehosts an IPA.
- Manual pushes to `personal/desktop` still use the existing owner-only
  self-hosted Mac mini workflow. Scheduled upgrades do **not** run upstream
  code on that computer. No new PAT or global permission is required.

GitHub may reject a push that introduces changed workflow files using the
standard Actions token. The automated release will fail safely instead of
adding a broad PAT or weakening the Mac runner checks; inspect and sync that
release manually if needed. A conflict, changed credential/permissions,
non-stable release, stale branch lease, or incompatible test also stops.
Use Actions > the workflow > Run workflow on `main` for a one-off check.
The optional desktop rebuild flag packages even an already delivered commit.
GitHub may delay schedules during load, and disables schedules after 60 days
without activity on public repositories; re-enable in Actions if needed.
