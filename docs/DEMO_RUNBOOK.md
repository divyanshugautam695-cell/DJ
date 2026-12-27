# Demo runbook (tomorrow)

## Before the presentation
1. Use a laptop with Flutter stable and Android Studio/Android SDK installed.
2. Clone this repository and run `flutter pub get`, then `flutter run`.
3. Put 3–5 legally obtained audio files on the device before the demo.
4. Test each file once. Keep device volume at a comfortable level.
5. Turn Auto DJ on and use tracks long enough to demonstrate the transition.

## Demonstration sequence
1. Import multiple audio files.
2. Reorder the queue and play a selected track.
3. Demonstrate pause/resume, seek, and master volume.
4. Enable Auto DJ. The next queued track starts near the end and a timed volume crossfade runs.
5. Show the queue advancing.

## Honest feature boundaries
The current implementation is a local audio player with two playback instances and a timed volume crossfade. It is not yet a professional beat-synchronised DJ mixer. BPM/beat-grid analysis, tempo time-stretching, phrase-aware selection, real-time EQ/filter/echo effects, recording, and mix export are not implemented. Do not present those as completed features.

## Build artifacts
After GitHub Actions succeeds, download the Android APK or Windows build from the workflow run's Artifacts section. A successful cloud build does not replace testing on the actual presentation device.
