# Development cleanup on macOS

Use the same macOS account and checkout that built the app. Select a full Xcode installation. The registration tool uses Swift, AppKit and the system's Launch Services and PluginKit utilities. It needs no external packages, signing account or elevated permissions.

## Everyday use

| Command | Effect |
| --- | --- |
| `make registrations` | Inspect registered applications, Markdown handlers, embedded providers and counts of missing paths. |
| `make clean-plan` | Preview this project's unregistrations and disposable output directories. |
| `make clean` | Check the outputs, unregister current builds, verify the result, then remove those outputs. |
| `make registrations-clean` | Unregister current builds and retain all files. |
| `make registrations-plan` | Preview current and abandoned Debug registrations separately. |
| `make registrations-clean-orphans` | Unregister verified abandoned Debug apps and their embedded providers. Keep the files. |
| `make registrations-check` | Fail if either the current project or abandoned Debug scope still needs attention. |

Finish builds and quit the targeted app before cleanup. A running app, the Markdown default, a linked output directory or missing identity evidence blocks the affected operation. A failed registration check stops file removal. Resolve the reported condition and run the same command again. The tool never quits apps, sets defaults, changes extension elections or rebuilds the global registration database.

`clean` removes only `build/dd`, `build/mas-dd`, `build/{hosted,ui}.xcresult`, `web-engine/{dist,test-results,playwright-report}`, `macOS/PebloCore/.build` and the staged WebApp and QuickLook resources. It leaves other build directories, Xcode archives, `dist-packages`, user data and external DerivedData files in place. Move any release package found inside a disposable directory to safety before retrying. Run `make build` to recreate the normal build outputs.

## Finder integration

Ordinary Debug uses `com.chieworks.app.peblo.dev`. The embedded renderer remains available to tests. Its private preview type has no Markdown extension. `make build-integration` uses the same development identity and enables the release document and preview declarations. In Xcode, set the Debug build setting `PEBLO_DEBUG_PLIST` to `Info.plist` for the same behavior. Restore `DevInfo.plist` for ordinary development. The two development plists are derived from the release plists by `scripts/generate-xcodeproj.py`.

After an integration test, use `make clean` or rebuild with `make build`. Opening an app or browsing a directory containing a retained application can register it again. Before removing a worktree, run `make registrations-clean` from that worktree.

## Explicit scopes

The script defaults to read-only status. Run it from the checkout root. Use the CLI directly when the exact exit code matters. Make may translate nonzero codes.

```sh
xcrun swift scripts/peblo-registrations.swift plan --scope orphan-debug --json
xcrun swift scripts/peblo-registrations.swift apply --scope orphan-debug
xcrun swift scripts/peblo-registrations.swift check --scope orphan-debug
```

| Scope | Eligible objects |
| --- | --- |
| `project` | This checkout's Debug products and test runner, the MAS intermediate and Xcode Debug registrations whose workspace matches the project. |
| `orphan-debug` | User-owned Xcode Debug applications whose original local project is absent and whose Xcode registration ledger confirms the path. Test runners are separate. |
| `quicklook` | Only embedded providers belonging to verified project or abandoned builds. |
| `test-runner` | Only verified project or abandoned UI test runner registrations. |
| `archive` | One explicitly named archive under Xcode Archives or this checkout's build directory. The action unregisters its app and associated preview provider while preserving archive contents. |
| `temporary` | A single packager work directory. The DMG packager supplies its own `.dmg.XXXXXX` path. MAS supplies `build/mas-dd`. |

For an archive, supply the absolute path to the enclosing `.xcarchive` with `--path`. Inspect the plan before changing the verb to `apply`. Use `check` with the same scope and path to verify absence.

```sh
xcrun swift scripts/peblo-registrations.swift plan --scope archive --path "$archive"
```

The DMG exit handler retains the temporary directory if it cannot verify unregistration. Retry `apply --scope temporary --path "$work"` with the exact reported directory before disposing of it. Both packagers preserve an earlier build failure. A cleanup failure also stops an otherwise successful job. Check the job result before using an existing package.

On a fresh Mac, Xcode can register a temporary Release build as the default Markdown handler. When `GITHUB_ACTIONS=true` and `RUNNER_ENVIRONMENT=github-hosted`, the packagers put DMG staging and MAS DerivedData in separate directories under [`RUNNER_TEMP`](https://docs.github.com/en/actions/reference/workflows-and-actions/variables). The [job's disposable VM](https://docs.github.com/en/actions/how-tos/write-workflows/choose-where-workflows-run/choose-the-runner-for-a-job) owns these files and registrations until teardown. A missing or invalid temporary directory stops the build. Workstations and self-hosted runners keep the scoped cleanup above.

Missing historical paths are diagnostic only. Xcode can move the MAS intermediate into the archive before returning. The packaging command can unregister that exact missing intermediate when the workspace and Xcode registration ledger match. No archive files are removed.

## Verification and recovery

Each report groups an app and its provider by the host path. `--json` includes a schema version, before and after default paths, planned and completed actions, blocked targets and the verification result. Exit codes are 0 for success, 1 for execution or verification failure, 2 for incorrect arguments, 3 for missing capabilities, 4 for a protection rule, 5 for pending work in check mode and 6 for partial completion. If a tool or output format is unsupported, inspect the error before trying again.

To restore a retained build, use its exact original absolute path. Only register the provider if it was present beforehand and is still absent. Re-registration may make the app available in Finder again.

```sh
lsreg=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$lsreg" -f "$app"
make registrations
# If the original Quick Look provider is still missing
/usr/bin/pluginkit -a "$app/Contents/PlugIns/PebloQuickLook.appex"
make registrations
```

Run `make test-registrations` with Xcode and Python 3.9+ for simulated policy, Makefile, metadata and packaging failure tests. CI uses this suite. Run `make test-registrations-live` from a writable checkout in a macOS desktop session to exercise Launch Services. It creates two disposable apps sharing a random test identifier with no document claims. Expect one removal, zero on repeat, successful recovery, and an unchanged Markdown default. The test removes its own fixtures at exit.
