# workflows

Reusable GitHub Actions workflows. MIT licensed.

## ios-testflight.yml

Archives an iOS app, signs it with Apple's cloud-managed certificate and uploads it to TestFlight.
No certificate, profile or keychain item is stored anywhere: an App Store Connect API key and
`-allowProvisioningUpdates` are all it needs. Every upload waits for you to approve it.

### Use it

Add `.github/workflows/ios-release.yml` to your app's repository:

```yaml
name: iOS release
on:
  workflow_dispatch: {}
  push:
    tags: [ios-v*]
permissions:
  contents: read
jobs:
  testflight:
    uses: oldsj/workflows/.github/workflows/ios-testflight.yml@<commit sha>
    with: { project: App.xcodeproj, scheme: App, bundle-id-key: APP_BUNDLE_ID }
    secrets: inherit
```

Pin `@<commit sha>` to a commit of this repository, and let Renovate move it.

What a run does: refuses to start from a pull request or any ref other than `main` or an `ios-v*`
tag; checks the secrets and variables and their shapes before it builds anything; checks that the
commit is on `main`; uses the run number as the build number; takes `MARKETING_VERSION` from an
`ios-v1.2.3` tag (a manual run keeps the version in the project); checks the archive; uploads;
and deletes the key and the local configuration at the end, even on failure.

### Inputs

| Input | Default | |
| --- | --- | --- |
| `project` | required | The `.xcodeproj` name. |
| `scheme` | required | The scheme to archive. |
| `project-dir` | `ios` | Directory of the project. `Config/Local.xcconfig` is written inside it. |
| `bundle-id-key` | `PRODUCT_BUNDLE_IDENTIFIER` | The xcconfig key your project reads its bundle ID from. |
| `xcodegen` | `true` | Run `xcodegen generate` first. Set `false` for a committed `.xcodeproj`. |
| `xcodegen-version`, `xcodegen-sha256` | pinned | Change both together. |
| `runner` | `xcode-27` | The `runs-on` label. See "Runners". |
| `environment` | `testflight` | The GitHub environment that holds the secrets and variables. |
| `branch` | `main` | The branch releases come from. |
| `required-xcconfig-keys` | none | Keys that `IOS_XCCONFIG` must set to a value; the run fails early without them. |
| `archive-plist-checks` | none | Lines `Key=value` that must match the archived app's `Info.plist`. |

### Secrets and variables

Put these in the GitHub **environment** (default `testflight`), not the repository. The called
workflow's job runs in that environment, so its `vars` are read there, and `secrets: inherit` in the
caller is what lets the environment's secrets reach it (a calling job cannot name an environment, and
explicit `secrets:` can only pass what the caller sees). Both were checked on GitHub, not assumed.

| Name | Kind | |
| --- | --- | --- |
| `ASC_KEY_ID` | secret | App Store Connect API key ID (10 characters). |
| `ASC_ISSUER_ID` | secret | The issuer UUID on the API keys page. |
| `ASC_KEY_P8` | secret | The contents of `AuthKey_<ID>.p8`. |
| `APPLE_TEAM_ID` | secret | Your Team ID. |
| `IOS_BUNDLE_ID` | variable | The bundle ID, written to the xcconfig as `<bundle-id-key> = ...`. |
| `IOS_XCCONFIG` | variable, optional | More build settings, one `KEY = value` per line. Values are limited to letters, digits and `. _ : / @ + -`. `//` is escaped for you. It cannot set signing, version or identity keys. |

Everything is written to `<project-dir>/Config/Local.xcconfig` on the runner, which your project
should include with `#include? "Local.xcconfig"`, and which you should gitignore.

### Setup

1. In the Apple Developer account: register the App ID for the bundle ID, with the capabilities the
   app needs, and create the app record in App Store Connect (the bundle ID appears in its list only
   after the first step). Create an API key under Users and Access > Integrations > Team Keys with
   access **App Manager** (use **Admin** if the first run reports a cloud signing permission error)
   and download the `.p8` once.
2. Put the key in `~/ios-keys/AuthKey_<ID>.p8` and run
   [`scripts/ios-testflight-setup.sh`](scripts/ios-testflight-setup.sh):

   ```sh
   scripts/ios-testflight-setup.sh owner/repo com.example.app --var APP_ORIGIN=https://app.example.com
   ```

   It creates the environment with you as the required reviewer and `main` and `ios-v*` as the only
   allowed refs, sets the four secrets and the variables, and prints names only, never values. It is
   safe to re-run. Each `--var KEY=VALUE` becomes a line of `IOS_XCCONFIG`.
3. Run the caller workflow from `main`, approve the run, and wait for TestFlight to process the build.

### Runners

The job needs a macOS runner with an Xcode new enough for your project. In a **public** repository,
GitHub-hosted macOS runners are free: pass `runner: macos-latest` (or a specific `macos-NN` label).
Do not run public repositories on self-hosted runners. The default `xcode-27` is a larger runner
label from the owner's account; set `runner` for yours.

### Checks on the archive

The archive must contain one app with the expected bundle ID and the run number as build number. If
the app declares iPad support (`UIDeviceFamily` contains 2), all four interface orientations must be
declared, which is what App Store Connect requires for multitasking, so the run fails before the
upload instead of after it.
