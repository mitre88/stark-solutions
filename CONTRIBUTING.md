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

## Reproduce a gesture safely

Start the camera in preview mode. Leave system control off. Hold up one open hand, extend only the index finger, then remove the hand. Describe the displayed gesture at each step and whether the pointer stayed still. Repeat three times and report how often the problem occurred.

For a specific bug, replace the middle step with the shortest movement that reproduces it. Include the commit, macOS version, lighting, hand orientation and approximate timing. Keep reports text-only. Never attach real camera frames, photos or videos of people, recordings of your desktop, serial numbers or unredacted logs.

If an issue occurs only during system control, describe what already happened. Do not repeat an unsafe action to collect evidence.

## Write a regression test

- For a recognition change, add a synthetic sequence of `HandPose` values with explicit timestamps to `Tests/StarkCoreTests`. Assert both the intended command and a nearby pose that must stay idle.
- For a change to camera handling or event output, use generated buffers or test doubles in `Tests/StarkSolutionsTests`. Automated tests must never open a live camera, request permissions, move the real pointer or send keystrokes.
- Check transitions such as losing the hand mid-drag, pausing control and restarting preview. Preserve local processing and explicit user activation.
- For a performance change, run `./scripts/profile.sh 8 4` from a full clone. Report the hardware, scenario, analysis rate and CPU range. Follow the [measurement guide](docs/performance.md) and keep power or battery claims separate from process CPU measurements.
- For changes to the interface, check the [visual and accessibility guidelines](docs/design.md). Include camera-off views at the smallest and default window sizes, with no personal data.

## Send a pull request

Make focused commits with a conventional prefix such as `fix:`, `feat:` or `docs:`. Push the branch to your fork and open a pull request against `mitre88/stark-solutions:main`. Link the issue, explain the user-visible change and list what you tested, including anything you could not verify. Update the gesture guide when behavior changes.

Contributions are offered under the project's [MIT license](LICENSE).
