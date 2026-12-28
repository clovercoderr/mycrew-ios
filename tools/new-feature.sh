#!/bin/bash
# One feature, one small pull request.
#   tools/new-feature.sh start short-name      a branch from the newest main
#   tools/new-feature.sh finish [--dry-run]    check, push, open the pull request, and say how it gets into main
# --dry-run changes nothing and needs no network.
set -euo pipefail
cd "$(dirname "$0")/.."
stop() { echo "$*" >&2; exit 1; }

start() {
  [[ ${1:-} =~ ^[a-z0-9][a-z0-9-]*$ ]] || stop "Give the feature a short name: small letters, numbers and -."
  [ -z "$(git status --porcelain)" ] || stop "There are changes that are not committed."
  git fetch origin main
  git switch --no-track -c "feature/$1" origin/main
}

# main gets exactly these commits, so their names become public.
check_names() {
  local me strangers
  me="$(git config user.name) <$(git config user.email)>"
  strangers=$(git log --format='%h %an <%ae>%n%h %cn <%ce>' origin/main..HEAD |
    while read -r commit who; do [ "$who" = "$me" ] || echo "  $commit $who"; done | sort -u)
  [ -z "$strangers" ] || stop "These commits are not by $me, as your git settings say:"$'\n'"$strangers"
}

check() {
  local script tool
  echo "Checks on this Mac:"
  git diff --check origin/main...HEAD
  for script in tools/*.sh .github/*.sh; do bash -n "$script"; done
  python3 -c 'import ast, sys; [ast.parse(open(f).read(), f) for f in sys.argv[1:]]' tools/*.py
  python3 -m json.tool MyCrew/Localizable.xcstrings > /dev/null
  echo "  scripts and texts: good"
  for tool in "swiftlint lint --strict --quiet" "actionlint" "gitleaks git --redact --no-banner --log-level=error --log-opts=origin/main..HEAD"; do
    if ! command -v "${tool%% *}" > /dev/null; then echo "  ${tool%% *}: not installed, GitHub runs it"; continue; fi
    $tool || stop "  ${tool%% *}: found something"
    echo "  ${tool%% *}: good"
  done
}

# The form, filled with what the commits say. Only the boxes a script can judge are ticked.
form() {
  local changed changelog=" " tested=" "
  changed=$(git diff --name-only origin/main...HEAD)
  if grep -qx 'CHANGELOG.md' <<< "$changed"; then changelog=x; fi
  if grep -q 'Tests/' <<< "$changed"; then tested=x; fi
  cat << FORM
## What is better now

$(git log --reverse --format='- %s%n%w(0,2,2)%b' origin/main..HEAD | sed '/^ *$/d')

## How it was tested

- The checks on the Mac: \`tools/new-feature.sh\`
- Build, unit tests and the main path: the checks of this pull request

## Before the merge

- [ ] One feature or fix, nothing else
- [$changelog] A line under "Next" in CHANGELOG.md, when people notice the change
- [$tested] A test, when there is new logic
- [ ] No real names, addresses, links, tokens or pictures of real chats
FORM
}

finish() {
  local dry=${1:-} branch title hook next
  [ -z "$dry" ] || [ "$dry" = --dry-run ] || stop "Unknown: $dry"
  branch=$(git branch --show-current)
  [[ $branch == feature/* ]] || stop "This is not a feature branch. Begin with: tools/new-feature.sh start short-name"
  [ -z "$(git status --porcelain)" ] || stop "There are changes that are not committed."
  [ -n "$dry" ] || git fetch origin main
  [ -n "$(git log -1 --format=%h origin/main..HEAD)" ] || stop "Nothing is new on this branch."
  git merge-base --is-ancestor origin/main HEAD || stop "main has moved on. Run: git rebase origin/main"
  check_names
  check
  title=$(git log --reverse --format=%s origin/main..HEAD | sed -n 1p)
  next="Next: wait until all required checks are green, then run: git push origin $branch:main"

  if [ -n "$dry" ]; then
    # A pre-push hook of your own, asked without a push.
    hook=$(git config core.hooksPath || echo .git/hooks)/pre-push
    if [ -x "$hook" ]; then
      "$hook" origin dry-run <<< "refs/heads/$branch $(git rev-parse HEAD) refs/heads/$branch 0000000000000000000000000000000000000000"
    fi
    printf '\nWould push %s and open this pull request:\n\n%s\n\n%s\n\n%s\n' "$branch" "$title" "$(form)" "$next"
    return
  fi
  git push -u origin "$branch"
  gh pr view "$branch" > /dev/null 2>&1 || gh pr create --base main --head "$branch" --title "$title" --body "$(form)"
  echo "$next"
}

case ${1:-} in
  start | finish) "$@" ;;
  *) sed -n '2,5s/^# //p' "$0"; exit 2 ;;
esac
