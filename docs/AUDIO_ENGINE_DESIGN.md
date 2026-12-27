# Audio engine design

A real automatic DJ requires more than two independent media players with volume sliders. The engine must own timing, decoding, synchronization and rendering.

## Proposed modules

- `library`: local file import, metadata, duration and artwork.
- `analysis`: PCM decode, waveform, onset strength, BPM candidates, beat phase, key estimate and confidence.
- `planner`: compatible track ordering, phrase boundaries, transition length and energy curve.
- `deck`: two synchronized playback decks with seek, tempo and gain control.
- `effects`: filter, echo/delay, gain automation and limiter.
- `mixer`: sample-clocked summing, equal-power crossfade and clipping protection.
- `renderer`: offline mix export.
- `ui`: library, queue, deck status, Auto DJ, manual override, transition controls and per-deck controls.

## Operating modes

### Auto DJ

- Analyse each track and estimate BPM, beat phase, phrase boundaries and energy.
- Select a suitable transition window and prepare the incoming deck before the outgoing track reaches it.
- Automate beat-aware alignment, EQ/filter movement, echo throws, build-ups and drops with peak protection.
- Continue through the queue while allowing the user to take over at any time.

### Manual DJ

- Let the user choose the next track and trigger the transition at any moment.
- Expose deck A/B transport, cue/seek, crossfader, channel gain, EQ, filter, echo and transition length.
- Allow manual effect triggering and automation overrides without requiring Auto DJ.
- Keep manual controls available when Auto DJ is enabled so the user can intervene.

The current UI now supports a manual two-deck crossfader: the user loads the next deck, then moves a slider to blend the outgoing and incoming tracks. Auto DJ uses a timed equal-power crossfade whose duration is configurable. These controls still operate on player volume; they are not yet beat-synced mixing or audio effects.

## Engineering requirements

1. Both decks must share a stable audio clock or be synchronized to a common output callback.
2. BPM matching must use beat phase, not BPM alone.
3. Time stretching should preserve pitch within a configurable range.
4. Transition planning should prefer phrase boundaries and avoid abrupt vocal collisions.
5. Effects must be automated and peak-limited.
6. Analysis should expose confidence and allow manual correction.
7. The app must continue safely if a track cannot be decoded or has unreliable beat estimates.

## Current limitation

The current Flutter foundation uses independent `audioplayers` instances. It can fade volumes, but it does not expose a shared sample-accurate clock, pitch-preserving time-stretching or PCM mixing. A dedicated native audio layer for Android and Windows is needed before beat-matched transitions can be claimed.
