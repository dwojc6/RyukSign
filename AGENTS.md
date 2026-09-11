# RyukSign — local fork merge workflow

This repository is a personal fork (`dwojc6/RyukSign`) tracking upstream
`faroukbmiled/RyukSign`. Local modifications live on the **`slowie`** branch
under a bundle identifier prefix of `slowie.anoxclan.com`. Upstream is
fetched as the `upstream` remote.

The "slowie" branch keeps two kinds of local deltas that must survive every
upstream sync:

1. **Removed targets** — the `RyukSignWidgetExtension` widget target and the
   `RyukSignTests` unit-test target. Their source files are deleted from
   disk and all references are stripped from `RyukSign.xcodeproj/project.pbxproj`.
2. **Customized signing/build settings** — bundle ID rewrite to
   `slowie.anoxclan.com`, per-sdk provisioning profile overrides stripped,
   SSL pack URL pointed at `https://certs.neelyha.tk/pack.json`,
   tweak-importer now accepts `.bundle` in addition to `.dylib`/`.deb`,
   `NSLocalNetworkUsageDescription` removed from `Info.plist`,
   `MARKETING_VERSION` set to `2.9.9`, "Build FilePickerFix" shell-script
   build phase added, and a new `post_removeOlderVersion` signing option
   that uses `Storage.deleteSigned(matchingIdentifier:excludingUUID:)`.

When a new upstream release drops, follow the steps below. Do **not** use
`git pull`, `git rebase`, or `git stash drop` without a recovery path — keep
the working tree in a state you can roll back from.

---

## 0. Pre-flight

```bash
git status                       # must be clean — commit any WIP first
git fetch upstream
git log --oneline HEAD..upstream/main | wc -l   # how many commits behind?
git log --oneline HEAD..upstream/main           # review them
```

If `git status` shows uncommitted changes, commit them to a WIP branch
(`git switch -c wip-slowie-<date>`) before continuing — never throw away
local edits.

---

## 1. Save the local delta as a patch (belt + suspenders)

The merge is automated but conflicts will happen. Stashing throws away the
staging area; a patch file doesn't.

```bash
# Capture any uncommitted changes (both staged and unstaged)
git diff --binary > /tmp/local-wip.patch
wc -l /tmp/local-wip.patch       # should be non-zero

# Verify the patch captures everything
git status                        # must be clean after the diff above
```

---

## 2. Merge upstream

```bash
git merge --no-ff upstream/main -m "merge: integrate upstream/main into slowie"
```

The `--no-ff` preserves a visible merge commit so you can see what came from
where. Most conflicts will auto-resolve because the local deltas are mostly
deletions + isolated edits in files upstream didn't touch.

If git refuses ("Your local changes would be overwritten"), the working
tree wasn't actually clean — go back to step 0.

---

## 3. Reapply the local delta

Two paths. Use the safer one unless you know exactly what changed upstream.

### Path A — clean apply (preferred)

```bash
git apply --reject /tmp/local-wip.patch
```

`--reject` applies every hunk that still matches and drops `.rej` files
next to the files it couldn't apply. The auto-merge moved context lines in
the files upstream also edited, so expect rejects on:

- `RyukSign.xcodeproj/project.pbxproj`
- `RyukSign/Backend/Observable/OptionsManager.swift`
- `RyukSign/Backend/Storage/Storage+Signed.swift`
- `RyukSign/Resources/Info.plist`
- `RyukSign/Views/Settings/Installation/Server & SSL/ServerView.swift`
- `RyukSign/Views/Tweaks/TweakDetailView.swift`
- `RyukSign/Views/Tweaks/TweaksView.swift`

### Path B — split the patch

If rejects are heavy, extract just `project.pbxproj` from the WIP patch and
apply it separately — that file is the most fragile and benefits from
isolation:

```bash
python3 - <<'PYEOF'
import re
with open('/tmp/local-wip.patch') as f:
    text = f.read()
sections = re.split(r'(?=^diff --git )', text, flags=re.MULTILINE)
for s in sections:
    if 'project.pbxproj' in s:
        with open('/tmp/pbxproj-only.patch', 'w') as out:
            out.write(s)
PYEOF

git apply --reject /tmp/pbxproj-only.patch
# Apply the rest of the WIP patch (everything except pbxproj)
grep -v 'project.pbxproj' /tmp/local-wip.patch > /tmp/non-pbxproj.patch
git apply --reject /tmp/non-pbxproj.patch
```

---

## 4. Resolve the rejects

Each `.rej` file is a hunk the auto-apply couldn't place. Resolve by hand
using the patterns below — the WIP is mostly mechanical.

### `project.pbxproj.rej`

Two categories of hunk fail here:

1. **Bundle ID / provisioning profile** — upstream rewrote these blocks, so
   the context lines drifted. Re-run the rewrite with `sed`:
   ```bash
   sed -i '' 's|PRODUCT_BUNDLE_IDENTIFIER = ryuk2.anoxclan.com;|PRODUCT_BUNDLE_IDENTIFIER = slowie.anoxclan.com;|g' \
     RyukSign.xcodeproj/project.pbxproj
   sed -i '' '/"PROVISIONING_PROFILE_SPECIFIER\[sdk=iphoneos\*\]" = /d' \
     RyukSign.xcodeproj/project.pbxproj
   ```
2. **Widget / test target blocks** — the upstream merge re-adds the
   `RyukSignWidgetExtension` native target, the 4 widget build configs, the
   2 test build configs, the empty "Embed Foundation Extensions" build
   phase, and an orphan test Release-distribution config. Delete them by
   hand after the patch applies.

After editing, verify:
```bash
plutil -lint RyukSign.xcodeproj/project.pbxproj     # must say OK
grep -cE "WidgetExtension|RyukSignTests|Embed Foundation Extensions" \
  RyukSign.xcodeproj/project.pbxproj                # must be 0
```

If widget/test refs remain, find them and delete the orphan build
configuration blocks (each is a self-contained `… = { isa = XCBuildConfiguration; … };`
between the `/* Begin XCBuildConfiguration section */` and `/* End … */`
markers — start with the last remaining block and work upward so line
numbers stay valid).

### `OptionsManager.swift.rej`

Two hunks: one adds `post_removeOlderVersion: Bool` between
`post_installAppAfterSigned` and `post_deleteAppAfterSigned` in the struct,
and another adds the matching `decodeIfPresent` line in the init from
decoder. Apply both edits in place — context usually still matches.

### `Storage+Signed.swift.rej`

Upstream rarely touches this file, so the reject is usually a context drift
on the trailing `}`. Append the new `signedApps(matchingIdentifier:)` and
`deleteSigned(matchingIdentifier:)` helpers at the bottom of the file (see
the current implementation for the exact shape).

The helper must be named **`deleteSigned`** (singular), not
`deleteSignedApps` — `SigningView.swift` calls it that way. The unrelated
`deleteSignedApps()` static method on `ResetView` is a different function.

### `Info.plist.rej`

Remove `NSLocalNetworkUsageDescription` and its value string. The key sits
right above `NSUserNotificationUsageDescription`.

### `Server & SSL/ServerView.swift.rej`

Upstream now points `_serverPackUrl` at their own service
(`https://ryuksign-install.ryuksign.workers.dev/pack.json`). Replace it with
`https://certs.neelyha.tk/pack.json` to keep the local override.

### `TweaksView.swift.rej` and `TweakDetailView.swift.rej`

Both add `.bundle` to the tweak file-importer `allowedContentTypes`. Simple
edit.

---

## 5. Catch any leftover widget/test files

The patch application leaves one widget source file behind because the
upstream merge restored it. Remove it explicitly:

```bash
git rm RyukSignWidgetExtension/DownloadLiveActivity.swift
rmdir RyukSignWidgetExtension 2>/dev/null || \
  find RyukSignWidgetExtension -type f -delete
```

---

## 6. Clean up rejects

```bash
find . -name "*.rej" -not -path "./.git/*" -delete
git status --short | grep "^??.*\.rej"   # must be empty
```

---

## 7. Sanity checks before committing

```bash
plutil -lint RyukSign.xcodeproj/project.pbxproj
plutil -lint RyukSign/Resources/Info.plist
swift -frontend -parse RyukSign/Backend/Observable/OptionsManager.swift
swift -frontend -parse RyukSign/Backend/Storage/Storage+Signed.swift
swift -frontend -parse RyukSign/Views/Tweaks/TweaksView.swift
swift -frontend -parse RyukSign/Views/Tweaks/TweakDetailView.swift
swift -frontend -parse "RyukSign/Views/Settings/Installation/Server & SSL/ServerView.swift"
swift -frontend -parse RyukSign/Views/Signing/SigningView.swift
```

The `No such module 'UIKit'` / `No such module 'UIKit.UIImpactFeedbackGenerator'`
warnings that SourceKit sometimes shows are **false positives** — the
syntax check above is authoritative. Run a real Xcode build before pushing
to be safe.

---

## 8. Commit

```bash
git add -A
git commit -m "chore: reapply local slowie WIP after upstream merge"
```

`git log --oneline -3` should now show three commits: previous slowie tip,
the merge commit, the WIP reapply commit.

---

## 9. Push

```bash
git push origin slowie
```

Do not push to `upstream` — that fork is read-only as a reference.

---

## Quick reference — the local delta to preserve

If you need to recreate the WIP from scratch, these are the changes that
must survive every merge:

| Area | Change |
|------|--------|
| `project.pbxproj` | Drop `RyukSignWidgetExtension` native target, 4 widget configs, 2 test configs, empty Embed Foundation Extensions phase, and the orphan test Release-distribution config |
| `project.pbxproj` | `PRODUCT_BUNDLE_IDENTIFIER` → `slowie.anoxclan.com` (4 occurrences) |
| `project.pbxproj` | `INFOPLIST_KEY_CFBundleDisplayName` → `Feather` (4 occurrences) |
| `project.pbxproj` | `ONLY_ACTIVE_ARCH = NO` in both Debug configs; `= YES` added to both Release configs |
| `ServerInstaller+TLS.swift` | `app.threadPool` → 4 threads (1 starves `streamFile` IO) |
| `ServerInstaller.swift` | Answer `HEAD` from file metadata before `streamFile` (installd sends 2 HEADs first) |
| English prose | `RyukSign` → `Feather` in user-facing strings only — 27 Swift `.localized`/`Text` literals + 21 keys and 10 `en` values in `Localizable.xcstrings` |
| `project.pbxproj` | Remove all `"PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]"` lines |
| `OptionsManager.swift` | Add `post_removeOlderVersion: Bool` field + decoder line + default value |
| `Storage+Signed.swift` | Append `signedApps(matchingIdentifier:excludingUUID:)` and `deleteSigned(matchingIdentifier:excludingUUID:)` |
| `ServerView.swift` | `_serverPackUrl` → `https://certs.neelyha.tk/pack.json` |
| `TweaksView.swift` | `allowedContentTypes: [.dylib, .deb, .bundle]` |
| `TweakDetailView.swift` | `allowedContentTypes: [.dylib, .deb, .bundle]` (2 spots) |
| `Info.plist` | Remove `NSLocalNetworkUsageDescription` key + value |
| `MARKETING_VERSION` | Track upstream (currently `3.0.0`) in 4 build configs |
| Files | Delete `RyukSignWidgetExtension/` tree and `RyukSignTests/RyukSignTests.swift` |
| Build phase | Keep "Build FilePickerFix" `PBXShellScriptBuildPhase` for `Tweaks/FilePickerFix/FilePickerFix.m` |

### Display name rename — what must NOT be touched

The app is displayed as **Feather**, but only in *user-facing English prose*. A
blind `RyukSign` → `Feather` replace will break the app. Never rename:

- **`UserDefaults` / `@AppStorage` keys** — `RyukSign.autoShowSigningLogs`,
  `RyukSign.vault.*`, `RyukSign.archiveBackend`, `RyukSign.premiumSourceHosts`,
  `RyukSign.premiumFilter.*`, `RyukSign.useLastExportLocation`,
  `RyukSign.importFolderBookmark.*`, `RyukSign.importFolderName.*`,
  `RyukSign.excludedSourceIdentifiers`, `RyukSign.defaultImportFolder*`.
  Renaming orphans every stored setting.
- **`IdentityVault.swift`** Application Support directory `"RyukSign"` —
  renaming strands saved identities.
- **Remote endpoints** — `faroukbmiled/RyukSign` (self-update repo, repos.json,
  app-repo.json, GitHub/license URLs).
- **Backup format** — `.ryukbackup` extension and `RyukSign-Backup-` prefix;
  changing either makes existing backups unreadable.
- **Attribution in `AboutView.swift`** — the GPL-3.0 notice ("derived from
  Feather by claration") and the "RyukSign Developer" credit. GPL-3.0 requires
  preserving these.

Non-English translations in `Localizable.xcstrings` still say RyukSign by
choice — only the 21 renamed keys and their 10 `en` values were changed.

When editing `Localizable.xcstrings`, **do not** round-trip it through
`json.dump` — Xcode writes `"key" : {` (space before the colon) and Python
writes `"key": {`, which reformats all ~50k lines and guarantees a conflict on
every future merge. Rewrite the specific key/value lines as text instead.
