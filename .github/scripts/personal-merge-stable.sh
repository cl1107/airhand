#!/usr/bin/env bash
# Used exclusively by the trusted main workflow in a disposable Git checkout.
# stdout is the exact candidate object ID; status messages go to stderr.
set -euo pipefail
base=${1:?upstream base commit}
old=${2:?current personal commit}
new=${3:?upstream target commit}
tag=${4:?stable upstream tag}
[[ "$base" =~ ^[0-9a-f]{40}$ && "$old" =~ ^[0-9a-f]{40}$ && "$new" =~ ^[0-9a-f]{40}$ ]]
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
git merge-base --is-ancestor "$base" "$old"
git merge-base --is-ancestor "$base" "$new"

# Verify that there IS a personal overlay and that merge preserves its exact
# patch against the new baseline. Zero context tolerates unrelated adjacent
# platform changes; patch-id ignores line numbers. Rename/binary ambiguity,
# an upstream absorption or a substantial rewrite stops for manual review.
# Keep whitespace changes significant as well (patch-id --verbatim).
overlay() {
  git -c diff.noprefix=false diff --no-ext-diff --no-textconv --no-renames --binary -U0 "$1" "$2" |
    git patch-id --verbatim | cut -d' ' -f1
}
before=$(overlay "$base" "$old")
[[ "$before" =~ ^[0-9a-f]{40}$ ]] || { echo 'No verifiable personal overlay.' >&2; exit 1; }
git switch --detach "$old" >&2
git -c core.hooksPath=/dev/null -c rerere.enabled=false merge --no-ff --no-edit \
  -m "Merge upstream $tag into the personal GPUI desktop" "$new" >&2 || {
    git -c core.hooksPath=/dev/null merge --abort >&2 || true
    echo 'Upstream conflicts; personal/desktop was not changed.' >&2; exit 1;
  }
head=$(git rev-parse HEAD)
git merge-base --is-ancestor "$old" "$head"
git merge-base --is-ancestor "$new" "$head"
git diff --check "$new" "$head" >&2
if [[ "$before" != "$(overlay "$new" "$head")" ]]; then
  echo 'Personal changes differ against the new upstream base; stopped before publication.' >&2
  exit 1
fi
# Do not import an altered job trigger/runner, local action or personal signing
# helper automatically. Text matching for "self-hosted" is not a trust boundary.
git diff --exit-code "$old" "$head" -- .github/workflows .github/actions .github/scripts/personal-mac.sh \
  .github/scripts/personal-build.sh >&2 || {
    echo 'CI or personal signing changes require owner review.' >&2; exit 1;
  }
printf '%s\n' "$head"
