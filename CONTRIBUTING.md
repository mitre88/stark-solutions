# Contributing to Stark Solutions

Issues, pull requests and reviews are welcome in English or Spanish. Puedes participar en español. A written report about a missed gesture, an accessibility barrier or a confusing instruction is useful even if you never write Swift.

Read the [code of conduct](CODE_OF_CONDUCT.md). For a privacy or security concern, use the [private reporting process](SECURITY.md).

## Try a change

1. Check existing issues. For a new gesture, open a gesture proposal first so people can discuss accidental triggers, fatigue and alternatives.
2. Fork the repository, clone your fork and make a branch from the current upstream `main`.
3. On macOS 14 or later with Swift 5.9 or later and the macOS SDK, run these commands from the repository root.

```sh
swift test
./scripts/build-app.sh
open 'dist/Stark Solutions.app'
```

The tests should run without a camera or Accessibility permission. For a manual check, use a MacBook with its built-in camera. Review any unfamiliar code before running it or granting permissions.

If GitHub reports that a hosted runner never acquired the job and the step list is empty, the tests have yet to run. Share the run link and your local results in the pull request. A maintainer can rerun the same commit. If a step did start, include the first failing step and a short excerpt with private details removed.

For changes to the practice board, also run `./scripts/test-practice.sh` from a logged-in macOS desktop. It briefly opens an isolated window and sends local AppKit events to its real SwiftUI controls. It checks all six exercises, a missed drop and retry, and the camera-off state. The test double rejects permission requests, global shortcuts and system input. This check is separate from the headless unit tests.

## Reproduce a gesture safely

Start with **Laboratorio → Práctica**. Its six targets accept trackpad input with the camera off and local gestures with the camera on. See the [exercise guide](docs/laboratory.md). For recognition issues, leave system control off. Hold up one open hand, extend only the index finger, then remove the hand. Describe the displayed gesture at each step and whether the system pointer stayed still. Repeat three times and report how often the problem occurred.

For a specific bug, replace the middle step with the shortest movement that reproduces it. Include the commit, macOS version, lighting, hand orientation and approximate timing. Keep reports text-only. Never attach real camera frames, photos or videos of people, recordings of your desktop, serial numbers or unredacted logs.

If an issue occurs only during system control, describe what already happened. Do not repeat an unsafe action to collect evidence.

## Write a regression test

- For a recognition change, add a synthetic sequence of `HandPose` values with explicit timestamps to `Tests/StarkCoreTests`. Assert both the intended command and a nearby pose that must stay idle.
- For a change to camera handling or event output, use generated buffers or test doubles in `Tests/StarkSolutionsTests`. Automated tests must never open a live camera, request permissions, move the real pointer or send keystrokes.
- Check losing a hand mid-drag, changing the foreground app, switching screens and restarting preview. Any laboratory or learning path must remain isolated from the system event sink. Cover ambiguous two-hand poses, timing gaps and cancellation where relevant.
- Keep sign training local. Use synthetic coordinates in tests. Never commit real templates, saved preferences, app identifiers from your own desktop, camera samples or learned feature vectors.
- For a performance change, run `./scripts/profile.sh 6 4` from a full clone. Report hardware, scenario, analysis rate, CPU range, available process power and workload conditions. Follow the [measurement guide](docs/performance.md). Keep battery claims separate from process counters.
- For changes to the interface, check the [visual and accessibility guidelines](docs/design.md). Include camera-off views at the smallest and default window sizes, with no personal data.

## Send a pull request

Make focused commits with a conventional prefix such as `fix:`, `feat:` or `docs:`. Push the branch to your fork and open a pull request against `mitre88/stark-solutions:main`. Link the issue, explain the user-visible change and list what you tested, including anything you could not verify. Update the gesture guide when behavior changes.

Contributions are offered under the project's [MIT license](LICENSE).
