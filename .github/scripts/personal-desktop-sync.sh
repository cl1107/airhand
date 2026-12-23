#!/usr/bin/env bash
set -euo pipefail
# Run only in the trusted main-branch, GitHub-hosted prepare job.
[[ "$GITHUB_REPOSITORY" == cl1107/airhand && "$GITHUB_REF" == refs/heads/main && "$GITHUB_ACTOR_ID" == 21985353 ]]
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git config core.hooksPath /dev/null
git fetch --no-tags origin refs/heads/personal/desktop
old=$(git rev-parse FETCH_HEAD)
git fetch --no-tags https://github.com/sqlpxc/airhand.git '+refs/tags/*:refs/tags/upstream/*'
tag=$(gh api repos/sqlpxc/airhand/releases/latest --jq 'select(.draft == false and .prerelease == false) | .tag_name')
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
new=$(git rev-parse "refs/tags/upstream/$tag^{commit}")
base=
while IFS= read -r ref; do
  name=${ref#refs/tags/upstream/}
  [[ "$name" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
  if git merge-base --is-ancestor "$ref^{commit}" "$old"; then base=$ref; break; fi
done < <(git for-each-ref --sort=-version:refname --format='%(refname)' refs/tags/upstream/)
[[ -n "$base" ]] || { echo 'No stable upstream ancestor; inspect before rebasing.' >&2; exit 1; }
base_name=${base#refs/tags/upstream/}
if [[ "$base_name" != "$tag" ]]; then
  [[ "$(printf '%s\n%s\n' "$base_name" "$tag" | sort -V | tail -1)" == "$tag" ]] || { echo 'Refusing downgrade.' >&2; exit 1; }
  git merge-base --is-ancestor "$base^{commit}" "$new"
  count=$(git rev-list --count "$base..$old")
  [[ "$count" -gt 0 ]]
  git switch --detach "$old"
  git rebase --reapply-cherry-picks --empty=stop --onto "$new" "$base"
  head=$(git rev-parse HEAD)
  [[ "$(git rev-list --count "$new..$head")" == "$count" ]]
  git diff --check "$new..$head"
  # Never modify or relax the existing owner-only Mac runner workflow.
  git diff --exit-code "$old" "$head" -- .github/workflows/personal-desktop.yml
  if git grep -n -i -e 'self-hosted' -e 'pull_request_target' "$head" -- .github/workflows ':!.github/workflows/personal-desktop.yml'; then
    echo 'Unexpected privileged workflow; manual review required.' >&2; exit 1
  fi
  git range-diff "$base..$old" "$new..$head"
else
  head=$old
fi
# A failed packaging run can be resumed without another rebase/push. A completed
# manual or scheduled release with both installers and checksum is a no-op.
complete=$(gh api --paginate repos/cl1107/airhand/releases --jq   ".[] | select(.target_commitish == \"$head\") | [.assets[] | select(.state == \"uploaded\") | .name] | select(any(.[]; endswith(\"_macos-arm64.dmg\")) and any(.[]; endswith(\"_windows-x64-setup.exe\")) and any(.[]; . == \"SHA256SUMS.txt\")) | length")
echo "old=$old" >> "$GITHUB_OUTPUT"
echo "head=$head" >> "$GITHUB_OUTPUT"
echo "tag=$tag" >> "$GITHUB_OUTPUT"
if [[ -n "$complete" && "${FORCE_BUILD:-false}" != true ]]; then
  echo "build=false" >> "$GITHUB_OUTPUT"
  echo "Already delivered: $tag at $head" >> "$GITHUB_STEP_SUMMARY"
else
  git update-ref refs/heads/auto-build-candidate "$head"
  git bundle create "$RUNNER_TEMP/candidate.bundle" refs/heads/auto-build-candidate
  git bundle verify "$RUNNER_TEMP/candidate.bundle"
  echo "build=true" >> "$GITHUB_OUTPUT"
  echo "Build $tag at $head (hosted runners only)" >> "$GITHUB_STEP_SUMMARY"
fi
