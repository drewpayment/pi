# Pi Roam Pre

Unofficial Apple Silicon build of [Pi Roam](https://github.com/earendil-works/pi), distributed by [drewpayment/pi](https://github.com/drewpayment/pi) under the [MIT license](../../LICENSE). Requires macOS 26.2 or newer. Not signed by Earendil or notarized by Apple. Updates are manual.

## Install and connect

1. Download `Pi-Roam-Pre-arm64.zip` and `SHA256SUMS` from the same [prerelease](https://github.com/drewpayment/pi/releases). In the download folder run `shasum -a 256 -c SHA256SUMS`. Stop if verification fails. This detects corruption, not publisher identity.
2. Unzip and drag **Pi Roam Pre.app** into Applications. It can coexist with Pi Roam. macOS may block this ad-hoc signed build. Only if you trust the source and your organization permits it, use the app-specific **Open Anyway** option in Privacy & Security. If that option is unavailable, ask your administrator. Do not disable Gatekeeper.
3. Connect to the required private network or VPN first. In the window switcher, choose the option for your situation:
   - **New person:** Choose **Join by Invitation**. Paste a private HTTPS workspace invitation, check the server address, enter your name and an optional local Pi nickname, then choose **Join**. The app opens the invited workspace or item. If this app is already signed in to that server, it stops without spending the link. Use your own Mac or macOS user profile. Builds without this menu can redeem the invitation in a signed-out browser first, then follow the next step with the new account.
   - **Existing account:** Choose **Add Pi by URL**. Enter a trusted HTTPS origin such as `https://pi.example.com:8444` and an optional nickname. Under **Settings → Sign-ins and security → Sign in another device**, generate your own one-time device link. Paste it only in the sign-in sheet. Never use another person's device link: it grants their access.

The local server uses `~/.pi-roam-pre` and a dynamically allocated port. The app has a separate bundle ID and preferences. This is not a sandbox: local agents run with your user permissions. Direct connections keep separate WebKit sessions by HTTPS origin. Removing a switcher entry does not revoke credentials. Sign out in Pi before removing it. Quit and stop the local Pi before removing the app; deleting the app does not remove your data.

## Build and release

For a local trial, start with the [Mac build prerequisites](README.md) and the Node version in `scripts/pins/pins.env`. From the repository root, in a fresh checkout:

```sh
npm ci --ignore-scripts
npm run hydrate:model-data
apps/roam-mac/scripts/nightly-daemons.sh packages/env
work=$(mktemp -d)
npm run pieces:roam:local -- --out "$work/pieces"
apps/roam-mac/scripts/package-pre.sh "$work/pieces" "$work/pre"
```

The local trial uses the upstream nightly pi-env daemons. Do not redistribute that trial. The **Pi Roam Pre** workflow builds all daemons from the selected commit, packages the server and Node, signs ad hoc, extracts the ZIP and checks the packaged runtime in a disposable home. Same-repository Mac pull requests test without publishing.

To release, run **Actions → Pi Roam Pre → Run workflow** on `main` with `publish` checked. The default is an artifact only. Publishing requires a passing build and the same commit still at the tip of `main`. The tag is `pi-roam-pre-<version>-<run number>`; it does not trigger official `v*` releases. No Apple credentials, npm publishing, Sparkle feed or upstream release service are used.
