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
  # Require the tested GPUI migration before any automatic promotion. A fork
  # still based on 0.5.x must be migrated once by the owner.
  git cat-file -e "$old:.github/scripts/personal-build.sh" || {
    echo 'Personal GPUI migration has not landed yet.' >&2; exit 1;
  }
  # Snapshot the TRUSTED main script before changing the checkout.
  merge_script="$RUNNER_TEMP/personal-merge-stable.sh"
  git show "HEAD:.github/scripts/personal-merge-stable.sh" > "$merge_script"
  head=$(bash "$merge_script" "$(git rev-parse "$base^{commit}")" "$old" "$new" "$tag")
else
  head=$old
fi
# The owner-push workflow is responsible for an already-current branch. A
# scheduled no-op must not race it or silently replace its personally signed
# Mac build with an ad-hoc one. Explicit rebuild remains a hosted-only recovery.
echo "old=$old" >> "$GITHUB_OUTPUT"
echo "head=$head" >> "$GITHUB_OUTPUT"
echo "tag=$tag" >> "$GITHUB_OUTPUT"
if [[ "$head" == "$old" && "${FORCE_BUILD:-false}" != true ]]; then
  echo "build=false" >> "$GITHUB_OUTPUT"
  echo "Already synchronized: $tag at $head; no duplicate build. Use explicit rebuild for recovery." >> "$GITHUB_STEP_SUMMARY"
else
  git update-ref refs/heads/auto-build-candidate "$head"
  git bundle create "$RUNNER_TEMP/candidate.bundle" refs/heads/auto-build-candidate
  git bundle verify "$RUNNER_TEMP/candidate.bundle"
  echo "build=true" >> "$GITHUB_OUTPUT"
  echo "Build $tag at $head (hosted runners only)" >> "$GITHUB_STEP_SUMMARY"
fi
