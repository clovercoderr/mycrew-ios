# Adding something to MyCrew

One feature or fix is one small pull request.

1. For anything bigger, open an issue first.
2. `tools/new-feature.sh start short-name` makes a branch from the newest `main`.
3. Make the change. Add a test when there is new logic, and one line under "Next" in [CHANGELOG.md](CHANGELOG.md).
4. `git commit`, with a title that says what is better now.
5. `tools/new-feature.sh finish` checks, pushes and opens the pull request. With `--dry-run` it only shows what it would do.
6. Wait until all required checks are green. Then move `main` forward to exactly these commits:

   ```
   git push origin feature/short-name:main
   ```

   GitHub marks the pull request as merged by itself. When `main` has moved on in the meantime, run `git rebase origin/main`, push the branch again and wait for the checks once more.

We do not use the merge button for our own branches. It would write a new commit with the name of the account that presses it. `finish` stops when a commit has another author or committer than your git settings say.

Without write access: fork, make a branch, and open the pull request by hand. Those pull requests, and the ones from Dependabot, are squashed into one commit.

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
| App tests | Build, unit tests and the main path on iPhone and iPad. The same jobs then run the other screen tests: when those fail there is a warning, but nothing is blocked |
| CodeQL analysis, Semgrep | Holes in Swift, Python and the workflows |
| CodeQL | The result of the analysis, posted by GitHub itself: nothing serious is new |
| Secrets | Passwords and keys in the whole history |
| Dependencies | Known holes in what we use |
| Workflow security | The workflows themselves |
| AI review | Comments by PR-Agent, only when a key is set. Never for forks |

Changes in text files only do not start the simulators.

GitHub does not always have a Mac free and then drops the job. The workflow Restart starts such jobs again, so there is nothing to do but wait. A test that really failed is left alone.

## A release

Raise `CURRENT_PROJECT_VERSION` in `Config/App.xcconfig`, rename "Next" in the changelog to `v0.1-build4` with the date, and bring that into `main` like a feature. Then:

```
git tag v0.1-build4 origin/main && git push origin v0.1-build4
```

GitHub makes the release with that part of the changelog. It holds the source, no signed app.
