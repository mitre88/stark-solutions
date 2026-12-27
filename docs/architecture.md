# Architecture

The executable owns hardware, lifecycle and permissions. The `StarkCore` library accepts plain values, so contributors can replay a hand movement without a camera or access to the desktop.

```text
Built-in camera → AVFoundation → Vision → mirrored CameraFrame
                                                  │
                                   ┌──────────────┴──────────────┐
                              Viewfinder                   GestureEngine
                                                                 │
                                                       SessionController
                                                          │           │
                                                   Preview label   Armed only
                                                                      │
                                                               MacEventDriver
```

## Frame coordinates and scheduling

[CameraPipeline](../Sources/StarkSolutions/CameraPipeline.swift) selects a built-in wide-angle video device and excludes Continuity Camera. It prefers 1280 × 720 with a medium preset fallback. Session changes and inference run on separate serial queues so that stopping the camera does not wait for model warmup. AVFoundation drops late buffers. A locked slot holds at most one frame awaiting delivery to the main thread.

[Vision](https://developer.apple.com/documentation/vision/detecting-hand-poses-with-vision) analyzes the original upright buffer, looking for up to two hands. Single-hand coordinates with confidence at least 0.35 map to `(1 − x, 1 − y)` in the mirrored preview. Uncertain joints stay missing. All distances use the frame aspect ratio and wrist-to-middle-knuckle length. Never mirror the landmarks again downstream. Two detected hands hide the control pose. An incomplete pose can appear on the overlay for feedback but cannot keep a control session active.

## Energy and visibility

[WindowMonitor](../Sources/StarkSolutions/WindowMonitor.swift) observes the studio window and differentiates a visible background window, an occluded or minimized one, and an actual close. Losing focus alone does not interrupt control. The hidden control preference and selected profile persist in UserDefaults. Camera authorization, poses, diagnostics and the armed state are never written to preferences.

[CapturePlan](../Sources/StarkSolutions/Performance.swift) computes a budget from the profile, visibility, missing-hand interval and system power or thermal state. The session passes that value to the capture queue under the same lock as the frame mailbox. A pair of deadline samplers skips unnecessary Vision work before inference and independently skips preview rendering after inference. The samplers preserve a fractional rate such as 24 fps on a 30 Hz camera and never try to catch up by queuing old frames.

Vision receives full-size buffers. The mirrored preview is limited to 960 pixels wide and is optional. The controller discards retained images immediately when the studio becomes hidden, including a late frame already in flight. If control continues, the analysis queue sends only pose data and timestamps. If control is off or paused, hiding the studio ends capture entirely.

[FrameMeter and ProcessSample](../Sources/StarkSolutions/Performance.swift) report the analysis rate, capture-to-app latency and process usage about once per second while visible. The process counters come from getrusage. [CameraCheck](../Sources/StarkSolutions/CameraCheck.swift) keeps bounded timing samples and counts during a ten-second check. Its summary is in memory until the next session. No background timer starts for the diagnostics panel while the camera is off.

## Recognition

[GestureEngine](../Sources/StarkCore/GestureEngine.swift) consumes chronological, monotonic timestamps in seconds. It classifies finger extension, holds a candidate for 100 ms, and emits zero or more typed commands. It rejects missing required joints, malformed positions and input gaps over 240 ms. An open palm at rest has no command. A pose held through a zoom remains a zoom until the finger pattern changes.

- Pointing adapts the vertical reach once per gesture. The cursor uses a dead zone and time-based smoothing. The contact target freezes as the finger bends.
- A click needs prior pointing and at least two samples of contact. Enter contact at a tip distance of at most 0.26 palm lengths and release above 0.42. After 360 ms, or earlier movement past the drag threshold, closing turns into a drag.
- Scrolling tracks the palm midpoint. A horizontal swipe emits at most one navigation command until a pose change.
- Zoom requires a deliberate closed OK pose. Each 0.22-palm change triggers one step, with a minimum 140 ms between steps.

## Activation and output

[SessionController](../Sources/StarkSolutions/SessionController.swift) always starts with control disabled. It checks authorization and reserves Control + Option + Escape before arming. A 600 ms guard discards early movement. Pausing clears the gesture state and releases any held button. Stopping invalidates pending asynchronous callbacks, cancels capture and drops the retained preview.

A watchdog checks every 100 ms during control or every 500 ms during preview. It checks for stale frames, prolonged tracking loss and revoked permissions. It pauses control after a 300 ms interruption and stops a stalled preview after three seconds. Initial model warmup gets 25 seconds after camera authorization. The camera diagnostic has a separate 60-second ceiling including the permission prompt.

[MacEventDriver](../Sources/StarkSolutions/MacEventDriver.swift) is the only component that posts [Quartz events](https://developer.apple.com/documentation/coregraphics/cgevent). It maps normalized points to the main display, posts wheel deltas in pixels and resolves keyboard shortcuts using the current layout. It prepares a mouse-up before a button-down and attempts to send it on all exit paths. macOS can still reject a release if permission has already been revoked.

## Extending the project

Add a synthetic movement and a near-miss test in `Tests/StarkCoreTests` first. Update the engine, command mapping, gesture guide, both READMEs and the manual check. Check the [UI conventions](design.md) and [resource measurements](performance.md). Exercise pause, loss and reset transitions. Preserve the preview-only boundary. The app has no third-party runtime dependencies.
