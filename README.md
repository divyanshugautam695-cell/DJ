# AI DJ Studio

A Flutter Android + Windows local-music DJ prototype built around the native SoLoud audio engine.

> **Status: active prototype.** The project now has native two-deck playback, Auto DJ and Manual DJ crossfading, real-time DSP effects, BPM estimation, a phrase-boundary heuristic, and WAV master-mix recording/export. Automated builds and physical-device audio tests are still in progress.

## Implemented in source

- Import multiple local audio files and reorder the queue
- Native SoLoud two-deck playback
- Auto DJ with configurable equal-power crossfade and selectable 1–4 minute track sections
- Manual DJ with a user-controlled two-deck crossfader
- Seek, play/pause, skip, and master volume
- Live FFT spectrum visualizer
- Echo, reverb, bass boost, low-pass filter build-up, and one-shot bass drop
- PCM onset/autocorrelation BPM estimate with confidence
- Pitch-preserving tempo adjustment for close BPM estimates (within ±8%)
- Basic 8-bar phrase-boundary transition heuristic with a timed fallback
- Master-mix WAV recording and native save dialog for export
- GitHub Actions builds for Android APK and Windows desktop

## Still in development

- Reliable beat-grid and beat-phase alignment
- Vocal-aware phrase matching and intelligent song-section selection
- Automatic track ordering / energy planning
- Per-deck EQ, cue monitoring, and more advanced mixer controls
- Audio quality tuning and physical-device validation

## Requirements

- Flutter stable with Dart 3.12 or newer
- Android Studio and Android SDK for Android builds
- Visual Studio with **Desktop development with C++** for Windows builds

## Run locally

```bash
flutter doctor
flutter pub get
flutter create --platforms=android,windows .
flutter run
```

Build:

```bash
flutter build apk --release
flutter build windows --release
```

Run `flutter create` only if the `android/` or `windows/` platform folders are absent.

## Audio source note

The app works with local audio files selected by the user. Streaming platforms generally restrict third-party apps from extracting and remixing streamed audio; any future integration must use permitted provider APIs and licensing terms.

See [docs/AUDIO_ENGINE_DESIGN.md](docs/AUDIO_ENGINE_DESIGN.md) for the engine architecture and [docs/BUILD_STATUS.md](docs/BUILD_STATUS.md) for the feature matrix.
