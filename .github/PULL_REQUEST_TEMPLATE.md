## Summary

<!-- What problem does this pull request solve, and why is this change needed? -->

## Changes

<!-- Describe the important behavior and implementation changes. -->

## Related issue

<!-- Use "Closes #123" when applicable. Small maintenance changes do not require an issue. -->

## Validation

<!-- When checking app launch, ./script/build_and_run.sh --verify builds unsigned Debug, opens the app, and checks for its process. -->
<!-- For signing, entitlement, or helper changes, report the signed Runtime build and installation result from ./script/build_and_install.sh. Use the signed app for USB passthrough and VM boot checks. -->
<!-- For routing changes, separately report what you observed with a real USB RNDIS device during Network Service activation, IPv4 traffic over VZNAT, and cleanup after stop or disconnect. -->

- **Checks run and results** <!-- Give the commands or manual steps and what you observed. -->
- **Relevant checks skipped and why** <!-- Identify any affected behavior that still needs verification. -->

## User-facing impact

<!-- Describe user-facing or operational changes and link the updated documentation or release notes. Attach screenshots for visible UI changes directly to the PR using GitHub's file upload. -->

## Security and architecture

<!-- Describe changes to USB, VM lifecycle, VZNAT host routes, the privileged helper, VM Assets, signing, security, or privacy. Write "None" when there is no impact. -->
<!-- For guest or VM Asset changes, link any companion work on guest scripts or asset build tooling in Afcoo/ThruRNDIS_VM_Assets. -->

## Checklist

<!-- Omit the Xcode item unless this PR adds, moves, renames, or deletes Swift files. -->

- [ ] No credentials, provisioning profiles, personal signing values, or local build artifacts are included.
- [ ] Xcode groups, target membership, and build phases reflect the Swift file changes.
