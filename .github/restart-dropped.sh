#!/bin/bash
# Starts failed runs again when the only thing that went wrong is that GitHub had no machine for them.
#   .github/restart-dropped.sh [--dry-run]     needs GITHUB_REPOSITORY and a signed-in gh
set -euo pipefail
repo=repos/$GITHUB_REPOSITORY
dry=${1:-}
most=20 # GitHub allows 50

# Prints a line for each job that did not end well: "dropped" or "failed", and its name.
# "App tests" only repeats what the tests before it said.
ended_badly() {
  local id runner name why
  gh api "$repo/actions/runs/$1/jobs?per_page=100" --jq '.jobs[]
    | select(.name != "App tests" and .conclusion != "success" and .conclusion != "skipped" and .conclusion != "neutral")
    | [.id, .runner_id // 0, .name] | @tsv' |
    while IFS=$'\t' read -r id runner name; do
      why=failed
      if [ "$runner" = 0 ] && gh api "$repo/check-runs/$id/annotations" --jq '.[].message' < /dev/null | grep -q 'not acquired by Runner'; then
        why=dropped
      fi
      echo "$why $name"
    done
}

for workflow in checks.yml security.yml; do
  gh api "$repo/actions/workflows/$workflow/runs?status=failure&per_page=15&created=%3E$(date -u -d '-2 days' +%F 2> /dev/null || date -u -v-2d +%F)" \
    --jq '.workflow_runs[] | [.id, .run_attempt, .head_sha, .head_branch] | @tsv' |
    while IFS=$'\t' read -r run attempt commit branch; do
      # Only the newest commit of a branch matters, and only branches of this repository.
      [ "$(gh api "$repo/git/ref/heads/$branch" --jq .object.sha 2> /dev/null < /dev/null)" = "$commit" ] || continue
      jobs=$(ended_badly "$run" < /dev/null)
      if [ -z "$jobs" ] || grep -q '^failed' <<< "$jobs"; then
        echo "$workflow $run on $branch: a real failure, left alone."
      elif [ "$attempt" -ge "$most" ]; then
        echo "::warning::$workflow $run on $branch: no machine after $attempt tries, giving up."
      else
        echo "$workflow $run on $branch, try $((attempt + 1)): ${jobs//$'\n'/, }"
        [ -n "$dry" ] || gh run rerun "$run" --failed --repo "$GITHUB_REPOSITORY" < /dev/null
      fi
    done
done
