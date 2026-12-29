# Architecture

`StarkCore` accepts values and monotonically increasing timestamps. It has no access to AppKit, a capture session or the event sink. The `StarkSolutions` executable owns system integration. The project has no third-party runtime dependencies.

```text
Built-in camera → AVFoundation → HandAnalyzer → latest CameraFrame
                                              ├─ Viewfinder (visible only)
                                              └─ SessionController
                                                 ├─ camera check → counters
                                                 ├─ calibration / learning → draft
                                                 ├─ practice → local board
                                                 └─ guide / performance
                                                    ├─ preview → labels
                                                    └─ armed → MacEventDriver
```

## Frames and scheduling

[CameraPipeline](../Sources/StarkSolutions/CameraPipeline.swift) selects a built-in wide-angle device and excludes Continuity Camera. It prefers 1280 × 720 with a medium fallback. Session changes and inference run on separate serial queues. AVFoundation drops late buffers. A locked slot holds at most one frame awaiting delivery to the main thread. Each start creates a fresh stream. Stopping invalidates callbacks from that generation.

[Vision](https://developer.apple.com/documentation/vision/detecting-hand-poses-with-vision) looks for up to two hands. A 16 × 9 sample of the luma plane or BGRA buffer runs at most twice per second. Hysteresis limits toggling around the thresholds. In dim or bright scenes Core Image applies +0.85 or −0.50 EV to the input of Vision and the mirrored preview. The device exposure is unchanged. In normal light Vision consumes the original pixel buffer directly.

Joints with confidence of at least 0.35 map to `(1 − x, 1 − y)` in the mirrored preview. An incomplete skeleton can be displayed but cannot keep control armed. Distances account for aspect ratio and wrist-to-middle-knuckle length. A multi-hand frame has no single control pose, even if only one hand has usable landmarks.

[CapturePlan](../Sources/StarkSolutions/Performance.swift) selects analysis and drawing budgets using the profile, visibility, absence of a hand and power or thermal state. Two independent deadline samplers skip work before Vision and before drawing. They preserve fractional rates such as 24 fps on a 30 Hz input without queuing overdue work. Vision receives the full resolution.

[CameraPreview](../Sources/StarkSolutions/CameraPreview.swift) mirrors the video layer inside the same aspect-fit rectangle as the skeleton. The analyzer hands off the original IOSurface-backed pixel buffer in normal light. Corrected frames and inputs without a shared surface use a recyclable full-resolution BGRA surface shared with Vision. The pool permits up to four buffers and is released when the viewer is hidden or the direct path resumes.

If all four buffers are busy or allocation fails, tracking continues and the preview skips that update. The controller clears a stalled preview after 250 ms of continued tracking. Frames without a preview budget go directly to Vision. Where needed, the image handler applies exposure correction with the same Core Image context. There is no per-frame CGImage conversion.

The viewfinder and the numeric readouts have separate observable stores. A change in a counter does not republish the session. The floating indicator keeps one hosting view until dismissed and updates only the label on gesture changes.

[WindowMonitor](../Sources/StarkSolutions/WindowMonitor.swift) observes the studio window. Losing focus alone permits control. The active-session watchdog rechecks the window because ordering out an already occluded window can leave no new visibility notification. Hiding a preview stops capture. Hidden control can continue if enabled. It immediately drops retained images, stops drawing and publishing measurements, and discards images already in flight. Closing the window, sleep or an inactive user session stops capture and control.

[FrameMeter and ProcessSample](../Sources/StarkSolutions/Performance.swift) report about once per second while visible. CPU and peak resident memory use `getrusage`. On systems exposing a positive process energy counter, the difference between `ri_energy_nj` samples divided by elapsed seconds and 1,000,000 gives estimated mean process power in mW. Missing or regressing counters produce an unavailable reading. [CameraCheck](../Sources/StarkSolutions/CameraCheck.swift) holds bounded samples for a ten-second report. Its aggregate summary expires at the next camera start. There is no polling while the camera is off.

## Recognition paths

[GestureEngine](../Sources/StarkCore/GestureEngine.swift) holds candidate poses for 100 ms. Missing required joints, invalid positions, out-of-order input and gaps over 240 ms reset the engine. Reset returns a release command for an active drag. The controller also clears pending output on transitions.

- Pointing locks automatic reach for a gesture or uses the selected hand calibration. A time-based low-pass filter and dead zone reduce jitter. Optional prediction requires consistent movement and is bounded to 12 ms and 1.6% of normalized range. It stops for holds, direction changes and drags.
- A click needs prior pointing and two contact samples. The default contact gap is at most 0.26 palm lengths and release is above 0.42. The pointer freezes as the finger bends. At 360 ms of observed contact, or after 100 ms with sufficient movement, the pinch becomes a drag based on palm displacement. A release must be within 125 ms of the last contact, with the palm within 0.16 palm lengths of its starting position. When the first sample across 360 ms is already open, a confirmed pinch can still click up to 450 ms total. A drag never becomes a click. An extended index at release keeps the original pointing anchor for the next pinch.
- Scrolling follows palm displacement. Optional momentum decays only while fresh V poses arrive. Changing pose or losing the hand immediately stops it. Three fingers produce one navigation command per pose.
- One-hand zoom starts from a closed O with three other fingers extended. Each step requires a gap change of 0.15–0.38 palms, default 0.22. Minimum spacing is 140 ms or 100 ms for larger movements. Non-zoom actions assigned to this continuous gesture are limited to one every 480 ms.
- [PairZoom](../Sources/StarkCore/Calibration.swift) is opt-in. Two complete pinches at similar heights, separated horizontally, must stay steady for 320 ms. A change in palm separation of at least 0.055 frame widths emits a zoom step at most every 160 ms. It bypasses custom assignments. Dropping out of paired control, adding a second hand during drag or presenting an unexpected pair pauses control.
- [CalibrationRun](../Sources/StarkCore/Calibration.swift) collects a stable upper-left reach, lower-right reach and pinch. Each requires at least five samples over 600 ms. The result stores two medians and a bounded contact threshold. A bad or interrupted hold cannot overwrite a saved calibration.
- [PersonalSigns](../Sources/StarkCore/PersonalSigns.swift) classifies static poses by distance to ten rounded, palm-normalized feature means. The laboratory allows a second of preparation and requires 1.2 s with at least ten stable samples. Similar templates and ambiguous matches are rejected. Armed recognition requires 350 ms in a distinct neutral pose, then 550 ms holding a match. A dropout cannot rearm a latched sign. The mode excludes pointer gestures, paired zoom and application remapping.

## State, preferences and output

[SessionController](../Sources/StarkSolutions/SessionController.swift) starts with camera and control off. [PracticeSession](../Sources/StarkSolutions/PracticeSession.swift) consumes raw commands locally. [LabSession](../Sources/StarkSolutions/LabSession.swift) keeps enrollment drafts in memory. Learning and calibration stop capture when the sample is complete. A user must explicitly save a draft. The settings pages stop capture. Neither the laboratory nor settings can acquire the global control shortcut.

[ControlSettings](../Sources/StarkSolutions/ControlSettings.swift) keeps preferences in UserDefaults, including manually selected calibration, up to three named signs and the user's chosen per-app profiles. The app does not save frames, individual landmark samples, a list of running apps, display IDs, permissions, control state or command history. Learned templates and hand calibrations can be removed from the laboratory. Profile changes are keyed by the foreground bundle ID. Switching target apps attempts to release any drag, clears gesture candidates and imposes a 400 ms guard. A preset overrides the global layout. Remapping the short pinch away from click disables drag.

Activation checks a fresh frame, Accessibility authorization and registration of Control + Option + Escape. A 600 ms guard discards initial movement. The timer checks every 100 ms during control or 500 ms during preview. Control pauses on a 300 ms frame gap, five seconds without a complete hand, 60 seconds without commands or permission loss. A stalled preview stops after three seconds. Warmup gets 25 seconds after authorization. The diagnostic has a 60-second ceiling including permission prompts.

[MacEventDriver](../Sources/StarkSolutions/MacEventDriver.swift) is the only component that posts [Quartz events](https://developer.apple.com/documentation/coregraphics/cgevent). It maps normalized positions to the selected display, posts wheel deltas in pixels and resolves text shortcuts using the current layout. System actions are a closed enum of keyboard chords and auxiliary key events. The destination can ignore the event. The driver constructs a mouse-up before pressing and attempts release on every exit path. Permission loss can block the release. Display reconfiguration pauses control.

Consecutive primary clicks use the system double-click interval and a 14-point radius. The count stops at three. Loss of tracking, reset, target changes and other actions break the sequence. Explicit double and secondary clicks are independent actions at the current pointer location.

[MacIntegration](../Sources/StarkSolutions/MacIntegration.swift) provides an optional floating, click-through panel and the user-operated login preference. Neither grants camera access nor arms control. The login option reads the system service status. It does not create a background daemon.

## Extending the project

Add an intended synthetic sequence and a near miss before editing the engine. Exercise loss, pause, remapping, application switches and reset. Keep every new command behind the same explicit activation boundary. Update the [lab instructions](laboratory.md), both READMEs and the [manual checks](verification.md). See [interface conventions](design.md), [resource measurements](performance.md) and the [contribution guide](../CONTRIBUTING.md).
