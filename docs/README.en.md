# Stark Solutions

[Español](../README.md) · [Contributing](../CONTRIBUTING.md) · [MIT license](../LICENSE)

Use one hand and the built-in MacBook camera to move the pointer, click, drag, scroll, zoom and navigate. The app uses Apple Vision locally. No account, cloud connection, API key, microphone or recording is involved. The interface is in Spanish.

![Camera-off window showing the zoom guide](studio.png)

## Build and run

Use macOS 14 or later, a MacBook with a built-in camera, and Xcode 15 or later with its command-line tools.

```sh
git clone https://github.com/mitre88/stark-solutions.git
cd stark-solutions
./scripts/build-app.sh
open 'dist/Stark Solutions.app'
```

This builds a locally signed app for the current architecture. Move it to Applications first if you plan to keep it there. Launch the bundle so that macOS can read its camera usage description. Rebuilding the app may require renewed permission.

## First session

1. Select a gesture in the side panel to see a diagram. Choose **Iniciar cámara** and allow camera access. Use front lighting, show one hand, and keep your wrist in frame.
2. Practice in **Solo vista previa**. Check the mirrored dots and the gesture label. The system pointer should stay still.
3. Choose **Activar control**. Allow Stark Solutions in System Settings → Privacy & Security → Accessibility. Return and click **Activar control** again. Start in a blank document.
4. Select **Pausar control** to keep the preview, or **Apagar cámara** to end the session. While controlling the Mac, press **Control + Option + Escape** to shut off both camera and control in any app. The hand menu has stop and quit actions.

| Action | Movement |
| --- | --- |
| Point | Extend just the index finger and keep the thumb away. The central camera area maps to the main display. |
| Click | Point first, touch index and thumb briefly, then separate within 0.36 seconds. Hold the palm still. |
| Drag | Point and hold the same pinch for half a second. Move the palm and open the pinch to release. |
| Scroll | Extend index and middle fingers in a V and move the hand horizontally or vertically. |
| Zoom | Touch index and thumb in an OK sign with the other three fingers extended. Pause briefly, spread to zoom in, pinch to zoom out. |
| Back / forward | Hold up index, middle and ring fingers, pause briefly, then swipe right for back or left for forward. Change pose before repeating. |

Zoom and navigation use application shortcuts (⌘+ or ⌘=, ⌘−, ⌘[ and ⌘]). Support depends on the active app and keyboard layout. Zoom is stepped. Continuous trackpad magnification, switching Spaces and multiple displays are outside this experimental version.

When detection drops, the app cancels the gesture and attempts to release any drag. Two hands, delayed video, revoked permissions or five seconds without a hand pause control. Activation requires an explicit click.

See [hardware checks and troubleshooting](verification.md), [architecture](architecture.md) and [privacy reporting](../SECURITY.md). Contributions and issue reports are welcome in English or Spanish. Keep real photos and video out of reports.
