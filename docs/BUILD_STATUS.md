# Build status

| Capability | Status |
|---|---|
| Flutter app and Android/Windows CI | Implemented; latest CI run pending |
| Local audio import and reorderable queue | Implemented in source; physical-device test pending |
| Native two-deck playback | Implemented with SoLoud; physical-device test pending |
| Auto DJ timed equal-power crossfade | Implemented in source; physical-device test pending |
| Selectable 1–4 minute track section length | Implemented in source; transitions can move on before a full track ends |
| Manual two-deck crossfader | Implemented in source; physical-device test pending |
| Master volume and seek | Implemented in source; physical-device test pending |
| Live spectrum visualizer | Connected to the native mixer; physical-device test pending |
| Echo, reverb and bass boost | Connected to native DSP filters; physical-device test pending |
| Low-pass filter build-up | Implemented as a real filter sweep; physical-device test pending |
| One-shot bass drop | Implemented with bass boost and master duck/recovery; physical-device test pending |
| PCM onset/autocorrelation BPM estimate | Implemented with synthetic-pulse tests; real-library validation pending |
| Pitch-preserving tempo matching | Implemented for close BPM estimates (±8%); beat-phase alignment is not implemented |
| Phrase-boundary transition heuristic | Implemented: estimates an 8-bar boundary and uses it only when within 6 seconds of the timed transition point; otherwise falls back |
| AI track ordering / segment selection | Not implemented |
| Full per-deck EQ and cue monitoring | Not implemented |
| WAV master-mix recording and export | Implemented in source; device and file-save test pending |
| Physical Android / Windows testing | Pending |

## Important limits

- BPM analysis estimates tempo from a bounded sample window. It does not yet produce a reliable beat-phase grid.
- Auto DJ currently selects a transition window near the end of a track. It does not yet choose phrase boundaries or intelligently cut to a song section.
- Tempo matching adjusts playback speed while preserving pitch when the BPM estimate is sufficiently confident and the ratio is within 8%. It does not yet phase-align kick drums.
- The effects are native DSP controls, but the app still needs listening tests and tuning on real songs and devices.
- A successful CI build proves compilation and automated tests only. It does not prove audio quality or device compatibility.

This is an actively developed DJ prototype, not yet a production-ready professional DJ system.
