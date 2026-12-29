# Stark Solutions

[Español](../README.md) · [Contributing](../CONTRIBUTING.md) · [MIT license](../LICENSE)

Use hand gestures and the built-in MacBook camera to move the pointer, click, drag, scroll, zoom and navigate. The app uses Apple Vision locally. No account, cloud connection, API key, microphone or recording is involved. The interface is in Spanish.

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

If you keep the project in iCloud, choose a local destination for the app. Run `./scripts/build-app.sh ~/Applications` followed by `open "$HOME/Applications/Stark Solutions.app"`. The script detects iCloud destinations before replacing an existing build because synchronization can invalidate the signature.

## First session

1. Select a gesture on the left and click each of its three steps to inspect the hand position. Choose **Iniciar cámara** and allow camera access. Use front lighting, show one hand, and keep your wrist in frame.
2. Practice in **Solo vista previa**. Check the mirrored dots and the gesture label. The system pointer should stay still.
3. Choose **Activar control**. Allow Stark Solutions in System Settings → Privacy & Security → Accessibility. Return and click **Activar control** again. Start in a blank document.
4. Select **Pausar control** to keep the preview, or **Apagar cámara** to end the session. While controlling the Mac, press **Control + Option + Escape** to shut off both camera and control in any app. The hand menu has stop and quit actions.

| Action | Movement |
| --- | --- |
| Point | Extend just the index finger and keep the thumb away. The central camera area maps to the selected display. |
| Click | Point first, touch index and thumb briefly, then separate within 0.36 seconds. Hold the palm still. |
| Double-click | Repeat two short pinches at the same spot within the Mac's double-click interval, or assign **Doble clic** to a single gesture. |
| Secondary click | Assign **Clic secundario** under **Ajustes → Acciones** or **Mis señales**. |
| Drag | Point and hold the same pinch for half a second. Move the palm and open the pinch to release. |
| Scroll | Extend index and middle fingers in a V and move the hand horizontally or vertically. |
| Zoom | Touch index and thumb in an OK sign with the other three fingers extended. Pause briefly, spread to zoom in, pinch to zoom out. |
| Back / forward | Hold up index, middle and ring fingers, pause briefly, then swipe right for back or left for forward. Change pose before repeating. |

Zoom and navigation use application shortcuts (⌘+ or ⌘=, ⌘−, ⌘[ and ⌘]). When brackets need Shift or Option, Stark sends ⌘← and ⌘→ in supported browsers including Safari and Chrome. If the active app is unrecognized on such layouts, Stark pauses control without sending the shortcut. Try navigation outside a text field. Zoom is stepped. The pointer targets one display at a time. Select it in **Ajustes → General**.

When detection drops, the app cancels the gesture and attempts to release any drag. Unexpected second hands, delayed video, revoked permissions, five seconds without a hand or a minute without commands pause control. Activation requires an explicit click.

## The 0.3 lab

**Laboratorio → Práctica** uses the same gesture engine with a local exercise board that has no system event output. Complete six tasks with the camera, or try them with a mouse or trackpad while the camera is off.

![Practice board with the camera off](practice.png)

1. Use **Calibrar la mano** to set comfortable reach and pinch thresholds. Select the hand, point toward the upper left and lower right, then pinch. Hold each position for 0.6 seconds and save explicitly. Each hand has its own calibration. Completing calibration or recording a sign stops the camera before you confirm the result.
2. Use **Mis señales** to teach up to three static poses. Choose a pose different from your resting hand. Hold it still for 1.2 seconds, name it and select an action. Test it locally before switching the guide to sign-only mode. When controlling, show a neutral pose first, then hold the sign for 0.55 seconds. Rest between repetitions.
3. For optional two-hand zoom, turn on **Zoom con dos manos** in **Ajustes → Movimiento**. Make two pinches, hold still briefly and move the hands apart or together. Only zoom steps are sent. Leaving the two-hand pose pauses control.

## Settings

**General** controls appearance, the optional floating status, target display and optional login launch. Login launch never starts camera capture. **Movimiento** controls pointer smoothing, motion prediction, momentum and zoom sensitivity. **Acciones** maps the short pinch, both swipes and both single-hand zoom directions. **Por aplicación** assigns navigation, presentation, media or desktop presets to open apps. A manual remap applies wherever there is no preset.

Slide actions use arrow keys. Switching desktops and Mission Control rely on system shortcuts. Media actions, brightness and volume depend on the receiving hardware or app. A display reconfiguration pauses control. Switching apps clears any pending click and attempts to release a drag.

## Performance and privacy

Select **Rendimiento** or press **⌘,**. The panel reports analysis rate, median capture-to-app latency, process CPU, average process power where supported, and peak resident memory. **Probar 10 s** runs a timed camera check with control disabled. The last summary stays in memory until you start another session.

The default **Equilibrado** profile targets up to 24 fps when visible and 20 fps when controlling with the window hidden. **Ahorro** limits both to 15 fps. **Fluido** allows 30 and 24 fps respectively. Low Power Mode and thermal pressure take precedence.

- Covering the entire window, hiding the app or minimizing it stops preview-only capture. Without a complete hand, a visible preview slows after 1.5 seconds and turns off after a minute.
- While controlling another app, hidden tracking keeps the camera on but skips image rendering. Turn off **Mantener el control al ocultar la ventana** to stop capture and control whenever the window is hidden. A background safety pause also stops the camera.
- Closing the window ends the session and releases its timer. Showing it again never arms control. Quit with ⌘Q to exit the menu bar process.

Local preferences can include saved reach bounds, a pinch threshold, app profile selections and a name, an action and ten numeric proportions per learned sign. Delete the sign or reset calibration to remove its saved values. Frames, raw landmark coordinates and app usage history are never saved.

See [measurements and methodology](performance.md), [hardware checks and troubleshooting](verification.md), [architecture](architecture.md) and [privacy reporting](../SECURITY.md). Contributions and issue reports are welcome in English or Spanish. Keep real photos and video out of reports.
