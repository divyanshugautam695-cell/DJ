# Audio engine design

AI DJ Studio uses the SoLoud native mixer through `flutter_soloud`. The application has two independent playback decks feeding one shared mixer output, with a master effects chain and a capture stream for WAV export.

## Current architecture

- `library`: local file selection, queue and cached decoded sources.
- `deck`: two SoLoud voice handles with independent gain, seek and transport.
- `analysis`: bounded PCM sample read, RMS/onset envelope, autocorrelation BPM estimate, confidence and approximate beat phase.
- `planner`: 8-bar phrase-boundary heuristic; uses a phrase boundary only when it is within six seconds of the preferred timed transition point, otherwise falls back.
- `tempo`: pitch-preserving playback-rate adjustment when both BPM estimates are confident and the required adjustment is within ±8%.
- `effects`: native echo, reverb, bass boost, low-pass filter sweep, one-shot bass drop and a master limiter.
- `visualization`: live FFT data from the master mixer.
- `recorder`: SoLoud master mixer WAV capture, header finalization, then native Android save dialog / Windows save dialog.
- `ui`: Auto DJ, Manual DJ, queue, transport, effects, spectrum and recording controls.

## Auto DJ

1. Analyse a bounded window from the current track and estimate BPM, confidence and an approximate beat offset.
2. Estimate the next track's BPM when preparing a transition.
3. If both estimates are confident and the tempo ratio is within ±8%, adjust the incoming deck's speed with pitch preservation.
4. Prefer an 8-bar boundary only when it is close to the configured transition point; otherwise use the timed fallback.
5. Use the selected 1–4 minute section length as the transition target; blend decks with an equal-power crossfade.

**Not yet implemented:** sample-accurate beat-phase alignment, vocal collision detection, full phrase segmentation, energy-aware track ordering, and intelligent selection of song sections.

## Manual DJ

- Load the next track on the standby deck.
- Move the crossfader to blend the current and incoming tracks.
- Use transport, seek, master gain and the shared effects chain.
- Trigger a filter build-up or bass drop, or leave echo/reverb/bass boost enabled as desired.

Per-deck EQ, cue monitoring and headphone preview remain future work.

## Recording and export

The engine captures the master mixer output as WAV chunks. On stop, the app finalizes the WAV header and opens the platform save flow. Android uses the system document save dialog; Windows uses the desktop save dialog.

## Engineering notes and limits

- BPM estimation is statistical and must be treated as a confidence-scored estimate, not ground truth.
- The current beat offset is approximate; the planner is a heuristic, not a full DJ phrase detector.
- The ±8% tempo guard avoids extreme speed changes. The engine does not currently align kick transients at sample accuracy.
- Global DSP effects affect both decks together. Independent per-deck EQ/filter chains are not implemented yet.
- CI verifies compilation and automated tests, not audio quality. Test with varied real songs and on the target Android device before relying on a mix.
