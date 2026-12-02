# Contributing to ThruRNDIS

Thank you for helping improve ThruRNDIS, a macOS 27+ menu-bar app that provides
USB RNDIS tethering through a Linux VM using Apple’s Virtualization framework.

Before making a substantial change, review the project’s architecture, ownership
boundaries, build paths, and signing and verification requirements in
[AGENTS.md](AGENTS.md).

## Before opening an issue

Search existing issues first.

- Use the Bug Report form for a reproducible defect or the Feature Request
  form to describe a user problem and desired outcome.
- Use [GitHub Discussions](https://github.com/Afcoo/ThruRNDIS/discussions)
  for installation, usage, or troubleshooting help.
- The VM Assets repository maintains guest scripts, dependency locks, and
  release tooling. Report guest kernel, initramfs, or published asset issues in
  [Afcoo/ThruRNDIS_VM_Assets](https://github.com/Afcoo/ThruRNDIS_VM_Assets/issues).
- Report suspected security vulnerabilities privately according to
  [SECURITY.md](SECURITY.md).

Keep personal signing values in the ignored `Configuration/LocalSigning.xcconfig`.
Exclude that file, provisioning profiles, signing and notary credentials, and
other secrets from commits and attachments. Redact personal paths and device
identifiers from logs unless they are needed to reproduce a problem.

## Architecture boundaries

This proof of concept covers IPv4 routing only.

```text
macOS managed IPv4 Network Service
-> Ethernet Bond 192.168.100.2
-> feth0 <-> feth1
-> VM-created VZNAT bridge
-> guest eth0 192.168.100.1
-> guest IPv4 forwarding and nftables masquerade on usb0
-> USB RNDIS upstream
```

The VM uses `VZNATNetworkDeviceAttachment`. The app passes an AccessoryAccess
`AAUSBAccessory` to `VZUSBPassthroughDeviceConfiguration(device:)`. To start
routing, the app needs a current, enabled helper and waits for the serial
console to report the guest’s VZNAT IPv4 address, its VZNAT gateway, and
`THRURNDIS_RNDIS_ROUTE_READY=1`. The authenticated helper adds its `feth1`
peer to the single active VZNAT bridge whose address matches the gateway and
whose subnet contains the guest address.

Only the helper configures the owned Bond, feth pair, bridge membership, and
Network Service. **Default route** uses the guest (`192.168.100.1`) as the
service’s IPv4 router and DNS server. In **Selected subnets only** mode, the
service routes the configured IPv4 CIDRs through the guest, omits its default
router, and disables its DNS protocol. The user controls
service priority and macOS applies the routes. Cleanup disables the service
before detaching and removing the owned interfaces.

Keep packet inspection and relaying out of the app and helper, and
administrative tools such as `ifconfig`, `route`, and `networksetup` out of
the app’s built-in network configuration.

## Development setup

Use Xcode with the macOS 27 SDK or later. The build scripts default to
`/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild`. For another
installation, set `THRURNDIS_XCODEBUILD` to its full `xcodebuild` path.

For unsigned development, `./script/build_and_run.sh` stops any running
ThruRNDIS process, builds Debug, and opens the app. Add `--verify` to check
that the app process appears after launch. Compile, UI, and documentation
work can proceed when signing is unavailable. The project has no automated
test target. New tests or test-only production abstractions require a
separately defined test plan.

### Signed Runtime and USB validation

Use the signed Runtime app to test USB passthrough, Linux VM boot, or changes
to signing, entitlements, or the privileged helper. Configure the local
signing file from `Configuration/LocalSigning.xcconfig.example` and stop the
managed network before replacing an installed build. Run
`./script/build_and_install.sh` to validate the app’s AccessoryAccess USB and
Virtualization entitlements and its embedded helper, then install the signed
app in `/Applications`.

During first-time onboarding, select or install valid VM Assets and choose
**Install** to register the helper. Approve it if prompted. The signed app
checks helper status over authenticated XPC before onboarding can finish and
normal USB monitoring can begin.

In **Settings > USB Devices**, double-click an available device to attach it
or the attached device to detach it. If you double-click a different device
while one is attached, confirm **Detach and Attach** to switch. A successful
attachment normally requests automatic routing. In Debug Mode, use **Start**
under **Network Routing** for attachments initiated from Settings or the menu
bar’s **Attach USB** submenu.
Accepting the device prompt or using Auto Connect still requests an automatic
start.

With a real RNDIS device, test a reachable IPv4 destination that macOS should
route through USB. **Active** means the managed service and its interfaces are
ready. In **Default route** mode, ThruRNDIS preserves the network service order
set in macOS. A higher-priority Wi-Fi or Ethernet service can therefore carry
default IPv4 traffic even while ThruRNDIS shows **Active**.

For **Selected subnets only**, set the CIDRs while routing is
stopped. Verify that an in-range destination uses USB, an out-of-range
destination retains its usual route, and the managed service contributes no DNS
servers.

To test **TCP/UDP Port Forwarding**, enable it in **Settings > Misc** and
choose ports before starting the VM. With routing active, send a TCP request and a UDP
request from the RNDIS side to a configured port on the guest’s `usb0` IPv4
address. Verify that each reaches the Mac service on the same port and that
its reply reaches the original sender’s IP address and port.

Verify that **Network Routing > Stop** removes the owned Network Service and
interfaces while keeping the USB session available. Disconnecting the attached
device also ends the VM session.

To test a connection script, enable **Run Script After Connecting** under
**Settings > Misc** while USB is detached and routing is stopped. Choose USB
attachment or successful routing startup as the trigger and enter the script.
It runs on the Mac as the current user under `/bin/sh`. **View Script Output…**
shows output from the latest run. Ending the selected connection stops its
script process group.

### Network Helper

Apple requires re-registration when the `ThruRNDISPrivilegedHelper` executable
or its launchd plist (`ThruRNDISPrivilegedHelper.plist`) changes. For an
executable change, Apple recommends unregistering the service first.
[Apple DTS on the SMAppService.h requirements](https://developer.apple.com/forums/thread/783539)

On launch, ThruRNDIS compares the bundled helper’s `CFBundleVersion` with the
build saved at registration and requests replacement if they differ.
For a local build with the same number, choose **Reinstall** under
**Settings > Network Routing > Network Helper** if either file changed.
If Auto Connect restarted routing and disabled the button, choose **Stop**
under **Network Routing** and wait for **Stopped** first.

Check **Network Helper** for the current status. Registration and replacement
errors appear in **Settings > General > Event Log**.

- **Not Enabled** — choose **Install** to retry registration. A signature
  error requires a correctly signed build.
- **Approval Required** — choose **Open Settings** and approve **ThruRNDIS**
  under **General > Login Items & Extensions > Background App Activity**.
- **Enabled** or **Update Required** after a failed **Reinstall** — if the
  **ThruRNDIS** background activity switch is on, try turning it off and back
  on. This can quit the app. Reopen `/Applications/ThruRNDIS.app`, check the
  helper status, and retry **Reinstall** if replacement is still needed.

A failed unregister can leave the old helper marked **Enabled**. Check the
Event Log entry for the current attempt.

| What completed | Expected result |
| --- | --- |
| **Install** finished immediately | `Network Helper is enabled for the current app build.` |
| **Reinstall** finished, or a refresh completed a pending replacement after an administrator approved **Install** | `Network Helper was reinstalled for the current app build.` |
| A first installation was approved later with no replacement pending | Refresh can show **Enabled** without a new success entry. |

With routing stopped, choose **Refresh** under **Network Helper**. Before
testing, confirm the helper shows **Enabled** and **Network Routing** shows
**Stopped** after the authenticated status check.

## Public releases

For a public release, run the full Developer ID, notarization, and DMG workflow.
Keep the marketing and build versions in sync across the app and helper
targets. A distinct signed update gets one new build number so the app can
replace an older registered helper.

```sh
./script/package_app.sh
```

To run the stages individually, use fresh output paths for the build steps.
The DMG filename must match the version in the built app.

```sh
release_app=dist/manual/ThruRNDIS.app
./script/build_app.sh --output "$release_app"
./script/notarize_app.sh "$release_app"
release_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$release_app/Contents/Info.plist")
release_dmg="dist/manual/ThruRNDIS-$release_version.dmg"
./script/build_dmg.sh --output "$release_dmg" "$release_app"
./script/notarize_dmg.sh "$release_dmg"
```

DMG signing requests a secure timestamp. Setting
`THRURNDIS_ALLOW_PROVISIONING_UPDATES=1` also allows Xcode to update signing
assets during archive and export. The notarization scripts submit the zipped
app or signed DMG to Apple, then staple and validate the ticket on the
original artifact. By default, `package_app.sh` resumes incomplete stages under
`dist/.package-work/ThruRNDIS-<version>-<build>/` and moves the completed
directory to `dist/ThruRNDIS-<version>-<build>/`.

## Code organization

Observable UI state belongs in stores, long-running workflows in coordinators,
external operations in services, and stateless transformations in focused
helpers.

The Xcode project uses explicit groups. When adding, moving, renaming, or
deleting Swift files, update the matching Xcode group, target membership, and
build phase.

For menu-bar icon changes, check the icon spacing and status dot together in
the menu bar. When the USB onboarding demonstration changes, update both the
in-app video (`ThruRNDIS/Resources/AccessoryAccessOnboarding.mp4`) and the
animation used by both READMEs (`images/accessory-access-onboarding.gif`).

## Commits and pull requests

Keep each pull request focused on one concern. For behavior changes and
larger designs, link an issue with `Closes #123` when applicable. Small
documentation and maintenance changes can go straight to a pull request.

Use Conventional Commits syntax for pull request titles.

```text
feat(network): bridge the feth peer into the VM network
fix(usb): serialize detach handling
docs: clarify Runtime signing
```

Allowed types are `feat`, `fix`, `docs`, `refactor`, `test`, `build`, `ci`,
`chore`, `perf`, and `revert`. Use a short lowercase scope when it adds useful
context. Add `!` before the colon for an intentional breaking change.

Write commit subjects and bodies in English. When squash merging, use the
validated PR title as the commit title if it is in English. For a title in
another language, supply an English squash commit message.

Describe the change and its architecture and security impact in the
[pull request template](.github/PULL_REQUEST_TEMPLATE.md).

- Record the commands or manual checks you ran and their results. For routing
  changes, report signed installation and real-device results separately.
- Identify relevant runtime paths you could not verify and explain why.
- Upload screenshots for visible UI changes as GitHub PR attachments and keep
  local copies outside the repository. Update documentation for user-facing
  or operational changes.
