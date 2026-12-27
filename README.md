# AI DJ Studio

A Flutter-based Android + Windows local-music DJ app foundation.

> **Status: early development.** This repository is not a finished AI DJ product yet. It currently provides local audio playback, a reorderable queue, and a basic two-player volume crossfade. It does not yet perform BPM analysis, beat-grid synchronization, time-stretching, intelligent phrase matching, generated DJ effects, or mix export.

## Current foundation

- Flutter app shell for Android and Windows
- Import multiple local audio files
- Play, pause, skip, and reorder tracks
- Two audio-player decks
- Basic automatic volume crossfade near the end of a track when Auto DJ is enabled
- Dark responsive interface

## Planned milestones

1. Build and validate the local player on Android and Windows.
2. Add audio decoding and waveform/onset analysis.
3. Estimate BPM and beat phase with confidence scores.
4. Implement synchronized decks and pitch-preserving tempo matching.
5. Add phrase-aware transition planning and equal-power crossfades.
6. Add automated filter/echo/gain effects with peak limiting.
7. Add offline mix rendering/export.
8. Test and package Android and Windows releases.

## Requirements

- Flutter stable with Dart 3.3+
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

This foundation plays local audio files selected by the user. Streaming platforms generally restrict third-party apps from extracting and remixing streamed audio; future integrations must use permitted provider APIs and licensing terms.

See [docs/AUDIO_ENGINE_DESIGN.md](docs/AUDIO_ENGINE_DESIGN.md) for the technical plan and [docs/BUILD_STATUS.md](docs/BUILD_STATUS.md) for the current feature matrix.
