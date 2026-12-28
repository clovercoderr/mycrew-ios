#!/bin/bash
# Prints code=true when more than text and pictures of the documentation has changed.
# On main, BEFORE is the commit main was at before the push. In a pull request it is empty: the checked out commit is
# the merge, so its first parent is main.
set -euo pipefail
base=${BEFORE:-HEAD^1}
if ! git rev-parse -q --verify "$base^{commit}" > /dev/null; then echo code=true; exit; fi
files=$(git diff --name-only --no-renames "$base" HEAD)
if grep -qvE '\.md$|^docs/|^LICENSE$|^NOTICE$|^\.github/(ISSUE_TEMPLATE/|dependabot\.yml$)' <<< "$files"; then
  echo code=true
else
  echo code=false
fi
