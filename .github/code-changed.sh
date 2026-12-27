#!/bin/bash
# Prints code=true when the newest commit changes more than text and pictures of the documentation.
# In a pull request the checked out commit is the merge, so its first parent is main. On main every merge is one commit.
set -euo pipefail
if ! git rev-parse -q --verify HEAD^1 >/dev/null; then echo code=true; exit; fi
files=$(git diff --name-only --no-renames HEAD^1 HEAD)
if grep -qvE '\.md$|^docs/|^LICENSE$|^NOTICE$|^\.github/(ISSUE_TEMPLATE/|dependabot\.yml$)' <<< "$files"; then
  echo code=true
else
  echo code=false
fi
