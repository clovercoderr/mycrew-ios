# Adding something to MyCrew

One feature or fix is one small pull request.

1. For anything bigger, open an issue first.
2. `tools/new-feature.sh start short-name` makes a branch from the newest `main`.
3. Make the change. Add a test when there is new logic, and one line under "Next" in [CHANGELOG.md](CHANGELOG.md).
4. `git commit`, with a title that says what is better now.
5. `tools/new-feature.sh finish` checks, pushes, opens the pull request and merges it once all required checks are green. With `--dry-run` it only shows what it would do.

Without write access: fork, make a branch, and open the pull request by hand.

## Rules

- No real names, addresses, links, tokens, team ids or pictures of real chats. The pretend server has invented ones.
- Everything that knows how Kiro Crew talks goes into `CrewKit/`, every route and field name into `CrewKit/Contract.swift`.
- Every text in the app exists in English and German (`MyCrew/Localizable.xcstrings`), in simple words.
- No new package for a few lines of code.
- Your part is under the [Apache 2.0](LICENSE) licence, like the rest.

## The checks

| Check | What it looks at |
|---|---|
| Style | SwiftLint, shell scripts, workflows, and that the pretend server starts |
| App tests | Build, unit tests and the main path on iPhone and iPad |
| Shaky tests | The other screen tests. They may fail and do not block |
| CodeQL, Semgrep | Holes in Swift, Python and the workflows |
| Secrets | Passwords and keys in the whole history |
| Dependencies | Known holes in what we use |
| Workflow security | The workflows themselves |
| AI review | Comments by PR-Agent, only when a key is set. Never for forks |

Changes in text files only do not start the simulators.

## A release

Raise `CURRENT_PROJECT_VERSION` in `Config/App.xcconfig`, rename "Next" in the changelog to `v0.1-build4` with the date, and merge. Then:

```
git tag v0.1-build4 origin/main && git push origin v0.1-build4
```

GitHub makes the release with that part of the changelog. It holds the source, no signed app.
