import 'dart:async';
import 'dart:math' as math;
import 'package:flutter_soloud/flutter_soloud.dart';
import 'audio/dj_audio_engine.dart';
import 'audio/beat_analyzer.dart';
import 'audio/transition_planner.dart';
import 'audio/beat_sync_planner.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

void main() => runApp(const AiDjApp());

class Track {
  Track(this.path, this.name);
  final String path;
  final String name;
}

class AiDjApp extends StatelessWidget {
  const AiDjApp({super.key, this.enableAudioEngine = true});

  final bool enableAudioEngine;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'AI DJ Studio',
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: const Color(0xFF090B14),
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF9B6CFF),
            brightness: Brightness.dark,
          ),
        ),
        home: DjHome(enableAudioEngine: enableAudioEngine),
      );
}

class DjHome extends StatefulWidget {
  const DjHome({super.key, this.enableAudioEngine = true});

  final bool enableAudioEngine;

  @override
  State<DjHome> createState() => _DjHomeState();
}

class _DjHomeState extends State<DjHome> {
  final DjAudioEngine _engine = DjAudioEngine.instance;
  DjDeck _activeDeckId = DjDeck.a;
  bool _engineReady = false;
  bool _echoOn = false;
  bool _reverbOn = false;
  bool _bassBoostOn = false;
  bool _autoFxOn = true;
  bool _recording = false;
  bool _recordingBusy = false;
  AudioVisualizationData? _visualization;
  StreamSubscription<AudioVisualizationData>? _visualizationSubscription;
  Timer? _uiTimer;
  bool _tickRunning = false;
  bool _analysisBusy = false;
  final Map<String, BeatAnalysis> _trackAnalyses = <String, BeatAnalysis>{};
  String _tempoMessage = 'BPM analysis pending';
  final List<Track> _queue = [];

  int _current = -1;
  bool _autoDj = false;
  bool _playing = false;
  bool _transitioning = false;
  bool _manualMixActive = false;
  double _crossfade = 0;
  double _masterVolume = 1.0;
  double _transitionSeconds = 6.0;
  double _autoTrackSegmentSeconds = 150.0;
  bool _fadeTickRunning = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  Timer? _fadeTimer;
  String _status = 'Add music to build your queue';

  DjDeck get _activeDeck => _activeDeckId;
  DjDeck get _standbyDeck => _activeDeckId == DjDeck.a ? DjDeck.b : DjDeck.a;

  @override
  void initState() {
    super.initState();
    if (widget.enableAudioEngine) _initializeAudio();
    _uiTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      _tickAudioState();
    });
  }

  Future<void> _initializeAudio() async {
    try {
      await _engine.initialize();
      _engine.setMasterVolume(_masterVolume);
      _visualizationSubscription = _engine.visualizationStream.listen((data) {
        if (mounted) setState(() => _visualization = data);
      });
      if (mounted) {
        setState(() {
          _engineReady = true;
          _status = 'Native audio engine ready • add tracks to begin';
        });
        if (_queue.isNotEmpty && _current == -1) {
          unawaited(_startTrack(0));
        }
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'Audio engine failed to start: $error');
    }
  }

  Future<void> _toggleRecording() async {
    if (!_engineReady || _recordingBusy) return;
    setState(() => _recordingBusy = true);
    try {
      if (!_recording) {
        await _engine.startRecording();
        if (mounted) {
          setState(() {
            _recording = true;
            _status = 'Recording the master mix • play and mix your tracks';
          });
        }
      } else {
        final file = await _engine.stopRecording();
        if (mounted) setState(() => _recording = false);
        final saved = await _engine.exportRecording(file);
        if (mounted) {
          setState(() {
            _status = saved != null
                ? 'Mix exported successfully • $saved'
                : 'Export cancelled • recording saved in temporary storage';
          });
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recording = false;
          _status = 'Recording/export error: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _recordingBusy = false);
    }
  }

  Future<BeatAnalysis?> _analyzeTrackIfNeeded(Track track) async {
    final cached = _trackAnalyses[track.path];
    if (cached != null) return cached;
    if (_analysisBusy || !_engineReady) return null;

    _analysisBusy = true;
    if (mounted) setState(() => _tempoMessage = 'Analysing beat pattern…');
    try {
      final result = await _engine.analyzeTrack(track.path);
      if (result != null && mounted) {
        setState(() {
          _trackAnalyses[track.path] = result;
          _tempoMessage =
              '${result.bpm.toStringAsFixed(1)} BPM • ${(result.confidence * 100).round()}% confidence';
        });
      }
      return result;
    } catch (error) {
      if (mounted) setState(() => _tempoMessage = 'BPM analysis unavailable for this file');
      return null;
    } finally {
      _analysisBusy = false;
    }
  }

  Future<void> _tickAudioState() async {
    if (!_engineReady || _tickRunning || !_playing || _current < 0 ||
        _current >= _queue.length || _transitioning) return;
    _tickRunning = true;
    try {
      final position = _engine.positionFor(_activeDeck);
      if (mounted) setState(() => _position = position);
      if (_duration > Duration.zero) {
        final currentAnalysis = _trackAnalyses[_queue[_current].path];
        final plan = currentAnalysis != null && currentAnalysis.confidence >= 0.25
            ? TransitionPlanner.plan(
                trackDuration: _duration < Duration(seconds: _autoTrackSegmentSeconds.round())
                    ? _duration
                    : Duration(seconds: _autoTrackSegmentSeconds.round()),
                currentPosition: position,
                bpm: currentAnalysis.bpm,
                beatOffsetSeconds: currentAnalysis.beatOffsetSeconds,
                transitionSeconds: _transitionSeconds,
              )
            : TransitionPlan(
                startAt: (_duration < Duration(seconds: _autoTrackSegmentSeconds.round())
                        ? _duration
                        : Duration(seconds: _autoTrackSegmentSeconds.round())) -
                    Duration(milliseconds: (_transitionSeconds * 1000).round()),
                phraseAligned: false,
              );

        if (_autoDj && _current + 1 < _queue.length &&
            position >= plan.startAt) {
          if (plan.phraseAligned) {
            _tempoMessage = 'Phrase-aligned transition • ${currentAnalysis!.bpm.toStringAsFixed(1)} BPM';
          }
          await _prepareAndCrossfade();
        } else if (position >= _duration) {
          await _onTrackEnded();
        }
      }
    } finally {
      _tickRunning = false;
    }
  }

  Future<void> _addSongs() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: true,
      withData: false,
    );
    if (result == null || !mounted) return;

    final added = result.files
        .where((file) => file.path != null)
        .map((file) => Track(file.path!, file.name))
        .toList();

    setState(() {
      _queue.addAll(added);
      _status = '${_queue.length} tracks in queue';
    });

    if (_current == -1 && _queue.isNotEmpty) {
      await _startTrack(0);
    }
  }

  Future<void> _startTrack(int index) async {
    if (index < 0 || index >= _queue.length) return;
    if (!_engineReady) {
      if (mounted) setState(() => _status = 'Audio engine is still starting…');
      return;
    }

    _fadeTimer?.cancel();
    _fadeTickRunning = false;
    _transitioning = false;
    _manualMixActive = false;
    await _engine.stopDeck(DjDeck.a);
    await _engine.stopDeck(DjDeck.b);
    _activeDeckId = DjDeck.a;
    _crossfade = 0;
    _current = index;

    try {
      await _engine.playOnDeck(_activeDeck, _queue[index].path, volume: 1);
      _duration = await _engine.durationFor(_queue[index].path);
    } catch (error) {
      if (mounted) setState(() => _status = 'Could not play track: $error');
      return;
    }
    if (!mounted) return;
    setState(() {
      _playing = true;
      _position = Duration.zero;
      _status = 'Playing • ${_queue[index].name}';
    });
    unawaited(_analyzeTrackIfNeeded(_queue[index]));
  }

  Future<void> _prepareAndCrossfade() async {
    if (_transitioning) return;
    if (!_autoDj) {
      await _beginManualMix();
      return;
    }
    if (_current + 1 >= _queue.length) {
      if (_autoDj && mounted) {
        setState(() => _status = 'Queue finished • add more tracks');
      }
      return;
    }

    _transitioning = true;
    final nextTrack = _queue[_current + 1];

    try {
      final incomingDeck = _standbyDeck;
      final outgoingDeck = _activeDeck;
      if (_autoFxOn) {
        _engine.runAutoTransitionEffects(
          duration: Duration(milliseconds: (_transitionSeconds * 1000).round()),
        );
      }
      final currentAnalysis = _trackAnalyses[_queue[_current].path] ??
          await _analyzeTrackIfNeeded(_queue[_current]);
      final nextAnalysis = await _analyzeTrackIfNeeded(nextTrack);
      final incomingDuration = await _engine.durationFor(nextTrack.path);
      final outgoingPosition = _engine.positionFor(outgoingDeck);
      final syncPlan = currentAnalysis != null && nextAnalysis != null
          ? BeatSyncPlanner.plan(
              outgoingBpm: currentAnalysis.bpm,
              incomingBpm: nextAnalysis.bpm,
              outgoingOffsetSeconds: currentAnalysis.beatOffsetSeconds,
              incomingOffsetSeconds: nextAnalysis.beatOffsetSeconds,
              outgoingPosition: outgoingPosition,
              incomingDuration: incomingDuration,
              outgoingConfidence: currentAnalysis.confidence,
              incomingConfidence: nextAnalysis.confidence,
            )
          : null;
      final tempoScale = syncPlan?.tempoScale ?? 1.0;
      await _engine.playOnDeck(
        incomingDeck,
        nextTrack.path,
        volume: 0,
        speed: tempoScale,
        preservePitch: tempoScale != 1.0,
      );
      if (syncPlan?.phaseAligned ?? false) {
        await _engine.seekDeck(incomingDeck, syncPlan!.incomingStart);
        _tempoMessage = 'BEAT SYNC LOCKED • ${currentAnalysis!.bpm.toStringAsFixed(1)} BPM';
      } else {
        _tempoMessage = 'Beat sync unavailable • using natural timing';
      }

      var step = 0;
      final steps = (_transitionSeconds * 10).round().clamp(10, 120);
      _fadeTimer?.cancel();
      _fadeTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
        if (_fadeTickRunning || !_playing) return;
        _fadeTickRunning = true;
        step++;
        final amount = (step / steps).clamp(0.0, 1.0).toDouble();
        _crossfade = amount;
        final angle = amount * (math.pi / 2);
        _engine.setDeckVolume(incomingDeck, math.sin(angle));
        _engine.setDeckVolume(outgoingDeck, math.cos(angle));
        if (mounted) {
          setState(() => _status = 'Equal-power mix • ${(amount * 100).round()}%');
        }
        if (step >= steps) {
          timer.cancel();
          _engine.stopDeck(outgoingDeck);
          _activeDeckId = incomingDeck;
          _current++;
          _duration = incomingDuration;
          _crossfade = 0;
          _transitioning = false;
          if (mounted) {
            setState(() {
              _playing = true;
              _position = Duration.zero;
              _status = 'Playing • ${_queue[_current].name}';
            });
          }
        }
        _fadeTickRunning = false;
      });
    } catch (error) {
      _transitioning = false;
      if (mounted) {
        setState(() => _status = 'Could not mix next track: $error');
      }
    }
  }

  Future<void> _beginManualMix() async {
    if (_current + 1 >= _queue.length || _transitioning) return;
    _transitioning = true;
    _manualMixActive = true;
    final incomingDeck = _standbyDeck;
    try {
      final nextTrack = _queue[_current + 1];
      final outgoingAnalysis = _trackAnalyses[_queue[_current].path] ??
          await _analyzeTrackIfNeeded(_queue[_current]);
      final incomingAnalysis = await _analyzeTrackIfNeeded(nextTrack);
      final incomingDuration = await _engine.durationFor(nextTrack.path);
      final syncPlan = outgoingAnalysis != null && incomingAnalysis != null
          ? BeatSyncPlanner.plan(
              outgoingBpm: outgoingAnalysis.bpm,
              incomingBpm: incomingAnalysis.bpm,
              outgoingOffsetSeconds: outgoingAnalysis.beatOffsetSeconds,
              incomingOffsetSeconds: incomingAnalysis.beatOffsetSeconds,
              outgoingPosition: _engine.positionFor(_activeDeck),
              incomingDuration: incomingDuration,
              outgoingConfidence: outgoingAnalysis.confidence,
              incomingConfidence: incomingAnalysis.confidence,
            )
          : null;
      await _engine.playOnDeck(
        incomingDeck,
        nextTrack.path,
        volume: 0,
        speed: syncPlan?.tempoScale ?? 1.0,
        preservePitch: (syncPlan?.tempoScale ?? 1.0) != 1.0,
      );
      if (syncPlan?.phaseAligned ?? false) {
        await _engine.seekDeck(incomingDeck, syncPlan!.incomingStart);
      }
      if (!mounted) return;
      setState(() {
        _crossfade = 0;
        _status = syncPlan?.phaseAligned == true
            ? 'Beat sync locked • move the crossfader to blend'
            : 'Manual crossfade ready • beat sync unavailable';
      });
    } catch (error) {
      _transitioning = false;
      _manualMixActive = false;
      if (mounted) setState(() => _status = 'Could not load next deck: $error');
    }
  }

  Future<void> _syncManualDeck() async {
    if (!_manualMixActive || _current < 0 || _current + 1 >= _queue.length) return;
    try {
      final outgoing = _trackAnalyses[_queue[_current].path] ??
          await _analyzeTrackIfNeeded(_queue[_current]);
      final incoming = _trackAnalyses[_queue[_current + 1].path] ??
          await _analyzeTrackIfNeeded(_queue[_current + 1]);
      if (outgoing == null || incoming == null) {
        if (mounted) setState(() => _status = 'SYNC unavailable • analyse both tracks first');
        return;
      }
      final duration = await _engine.durationFor(_queue[_current + 1].path);
      final plan = BeatSyncPlanner.plan(
        outgoingBpm: outgoing.bpm,
        incomingBpm: incoming.bpm,
        outgoingOffsetSeconds: outgoing.beatOffsetSeconds,
        incomingOffsetSeconds: incoming.beatOffsetSeconds,
        outgoingPosition: _engine.positionFor(_activeDeck),
        incomingDuration: duration,
        outgoingConfidence: outgoing.confidence,
        incomingConfidence: incoming.confidence,
      );
      if (!plan.phaseAligned) {
        if (mounted) setState(() => _status = 'SYNC unavailable • BPM gap or analysis confidence too low');
        return;
      }
      await _engine.seekDeck(_standbyDeck, plan.incomingStart);
      if (mounted) {
        setState(() => _status = 'BEAT SYNC LOCKED • incoming deck phase-aligned');
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'Beat sync failed: $error');
    }
  }

  Future<void> _setManualCrossfade(double amount) async {
    if (!_manualMixActive) return;
    final value = amount.clamp(0.0, 1.0).toDouble();
    final angle = value * (math.pi / 2);
    _crossfade = value;
    _engine.setDeckVolume(_activeDeck, math.cos(angle));
    _engine.setDeckVolume(_standbyDeck, math.sin(angle));
    if (mounted) {
      setState(() => _status = 'Manual crossfade • ${(value * 100).round()}%');
    }
    if (value >= 0.999) {
      final outgoingDeck = _activeDeck;
      final incomingDeck = _standbyDeck;
      await _engine.stopDeck(outgoingDeck);
      _activeDeckId = incomingDeck;
      _current++;
      _duration = await _engine.durationFor(_queue[_current].path);
      _crossfade = 0;
      _manualMixActive = false;
      _transitioning = false;
      if (mounted) {
        setState(() {
          _playing = true;
          _position = Duration.zero;
          _status = 'Playing • ${_queue[_current].name}';
        });
      }
    }
  }
  Future<void> _onTrackEnded() async {
    if (_transitioning) return;
    if (_current + 1 < _queue.length) {
      await _startTrack(_current + 1);
    } else if (mounted) {
      setState(() {
        _playing = false;
        _status = 'Queue finished';
      });
    }
  }

  Future<void> _togglePlay() async {
    if (_current == -1 && _queue.isNotEmpty) {
      await _startTrack(0);
      return;
    }

    if (_current == -1) {
      await _addSongs();
      return;
    }

    if (_playing) {
      _engine.pauseDeck(_activeDeck, true);
      if (_transitioning) _engine.pauseDeck(_standbyDeck, true);
      if (mounted) {
        setState(() {
          _playing = false;
          _status = 'Paused';
        });
      }
    } else {
      _engine.pauseDeck(_activeDeck, false);
      if (_transitioning) _engine.pauseDeck(_standbyDeck, false);
      if (mounted) {
        setState(() {
          _playing = true;
          _status = 'Playing';
        });
      }
    }
  }

  Future<void> _skip() async {
    if (_current + 1 < _queue.length) {
      await _startTrack(_current + 1);
    }
  }

  Future<void> _removeTrack(int index) async {
    if (index < 0 || index >= _queue.length) return;
    final removedCurrent = index == _current;
    setState(() {
      _queue.removeAt(index);
      if (index < _current) _current--;
      if (_queue.isEmpty) {
        _current = -1;
        _playing = false;
      } else if (removedCurrent) {
        _current = -1;
        _playing = false;
        _status = 'Track removed • choose another track to play';
      }
    });
    if (removedCurrent || _queue.isEmpty) {
      await _engine.stopDeck(DjDeck.a);
      await _engine.stopDeck(DjDeck.b);
      _transitioning = false;
      _manualMixActive = false;
    }
  }

  String _formatTime(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _fadeTimer?.cancel();
    _uiTimer?.cancel();
    _visualizationSubscription?.cancel();
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentName = _current >= 0 && _current < _queue.length
        ? _queue[_current].name
        : 'No track loaded';
    final progress = _duration.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0).toDouble();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'AI DJ STUDIO',
          style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2),
        ),
        actions: [
          IconButton(
            onPressed: _addSongs,
            tooltip: 'Add audio files',
            icon: const Icon(Icons.library_music),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth > 900 ? 900 : double.infinity,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildAutopilotCard(),
                    const SizedBox(height: 18),
                    _buildNowPlaying(currentName, progress),
                    const SizedBox(height: 18),
                    _buildQueue(),
                    const SizedBox(height: 16),
                    Text(
                      _status,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white.withOpacity(.68)),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'NATIVE AUDIO ENGINE: Dual-deck playback, real-time DSP effects and spectrum analysis are connected. Automatic BPM/phrase detection and WAV mix export remain in development.',
                      style: TextStyle(
                        color: Colors.white.withOpacity(.45),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildAutopilotCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF21143F), Color(0xFF101D35)],
        ),
        border: Border.all(color: const Color(0xFF7653C9).withOpacity(.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.graphic_eq, color: Color(0xFFB89AFF), size: 30),
              const SizedBox(width: 10),
              const Text(
                'AUTOPILOT',
                style: TextStyle(letterSpacing: 2, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Switch(
                value: _autoDj,
                onChanged: (value) {
                  setState(() {
                    _autoDj = value;
                    _status = value
                        ? 'Auto DJ enabled • automatic basic transitions'
                        : 'Manual DJ mode • you control the mix';
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            _autoDj ? 'AUTO DJ IS ON' : 'YOUR MUSIC. YOUR SET.',
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            _autoDj
                ? 'Auto DJ plays a chosen section of each track, then prepares the next deck and blends.'
                : 'Load the next deck when ready, then move the crossfader yourself.',
            style: TextStyle(color: Colors.white.withOpacity(.7)),
          ),
          const SizedBox(height: 14),
          if (_autoDj) ...[
            Row(
              children: [
                const Text('TRANSITION LENGTH'),
                const Spacer(),
                Text('${_transitionSeconds.toStringAsFixed(1)} sec'),
              ],
            ),
            Slider(
              value: _transitionSeconds,
              min: 1,
              max: 12,
              divisions: 11,
              label: '${_transitionSeconds.toStringAsFixed(1)} sec',
              onChanged: (value) => setState(() => _transitionSeconds = value),
            ),
            Row(
              children: [
                const Text('TRACK SECTION LENGTH'),
                const Spacer(),
                Text(_formatTime(Duration(seconds: _autoTrackSegmentSeconds.round()))),
              ],
            ),
            Slider(
              value: _autoTrackSegmentSeconds,
              min: 60,
              max: 240,
              divisions: 18,
              label: _formatTime(Duration(seconds: _autoTrackSegmentSeconds.round())),
              onChanged: (value) => setState(() => _autoTrackSegmentSeconds = value),
            ),
          ],
          if (!_autoDj)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: (_current >= 0 && _current + 1 < _queue.length && _playing && !_transitioning)
                    ? _prepareAndCrossfade
                    : null,
                icon: const Icon(Icons.compare_arrows_rounded),
                label: const Text('LOAD NEXT DECK FOR MANUAL MIX'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
              ),
            ),
          if (_manualMixActive) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _engineReady ? _syncManualDeck : null,
                icon: const Icon(Icons.sync_rounded),
                label: const Text('SYNC BEATS NOW'),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('DECK A'),
                const Spacer(),
                const Text('CROSSFADER', style: TextStyle(color: Color(0xFFB89AFF), fontWeight: FontWeight.bold, letterSpacing: 1)),
                const Spacer(),
                const Text('DECK B'),
              ],
            ),
            Slider(value: _crossfade, min: 0, max: 1, onChanged: _setManualCrossfade),
            const Text('Drag left for the current track • drag right to finish the blend', style: TextStyle(fontSize: 11, color: Colors.white60)),
          ],
          const SizedBox(height: 16),
          const Text('LIVE FX', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.5)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('AUTO TRANSITION FX'),
                selected: _autoFxOn,
                onSelected: (value) => setState(() => _autoFxOn = value),
              ),
              FilterChip(
                label: const Text('ECHO'),
                selected: _echoOn,
                onSelected: (value) {
                  setState(() => _echoOn = value);
                  _engine.setEcho(value);
                },
              ),
              FilterChip(
                label: const Text('REVERB'),
                selected: _reverbOn,
                onSelected: (value) {
                  setState(() => _reverbOn = value);
                  _engine.setReverb(value);
                },
              ),
              FilterChip(
                label: const Text('BASS BOOST'),
                selected: _bassBoostOn,
                onSelected: (value) {
                  setState(() => _bassBoostOn = value);
                  _engine.setBassBoost(value);
                },
              ),
              OutlinedButton.icon(
                onPressed: _engineReady ? _engine.sweepLowPass : null,
                icon: const Icon(Icons.waves_rounded),
                label: const Text('FILTER BUILD-UP'),
              ),
              OutlinedButton.icon(
                onPressed: _engineReady ? _engine.triggerBassDrop : null,
                icon: const Icon(Icons.bolt_rounded),
                label: const Text('BASS DROP'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _engineReady && !_recordingBusy ? _toggleRecording : null,
              icon: Icon(_recording ? Icons.stop_circle_outlined : Icons.fiber_manual_record),
              label: Text(_recording ? 'STOP & EXPORT WAV MIX' : 'RECORD LIVE MIX'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                foregroundColor: _recording ? Colors.redAccent : const Color(0xFFB89AFF),
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _queue.isEmpty ? _addSongs : _togglePlay,
              icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
              label: Text(
                _queue.isEmpty
                    ? 'ADD YOUR FIRST SONGS'
                    : (_playing ? 'PAUSE SET' : 'START DJ'),
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 17),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNowPlaying(String currentName, double progress) {
    final currentAnalysis = _current >= 0 && _current < _queue.length
        ? _trackAnalyses[_queue[_current].path]
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'NOW PLAYING',
          style: TextStyle(
            color: Colors.white.withOpacity(.55),
            letterSpacing: 2,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF141827),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                currentName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              _buildSpectrum(),
              const SizedBox(height: 6),
              Text(
                currentAnalysis == null
                    ? _tempoMessage
                    : 'BPM ${currentAnalysis.bpm.toStringAsFixed(1)} • ${(currentAnalysis.confidence * 100).round()}% confidence',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                  backgroundColor: Colors.white12,
                  color: const Color(0xFFB18AFF),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(_formatTime(_position)),
                  const Spacer(),
                  Text(_formatTime(_duration)),
                ],
              ),
              const SizedBox(height: 8),
              Slider(
                value: progress,
                onChanged: _duration.inMilliseconds == 0
                    ? null
                    : (value) => _engine.seekDeck(_activeDeck, Duration(
                          milliseconds: (value * _duration.inMilliseconds).round(),
                        )),
              ),
              Row(
                children: [
                  const Icon(Icons.volume_down, size: 18),
                  Expanded(
                    child: Slider(
                      value: _masterVolume,
                      min: 0,
                      max: 1,
                      onChanged: (value) async {
                        setState(() => _masterVolume = value);
                        if (_transitioning) {
                          _engine.setMasterVolume(value);
                        } else {
                          _engine.setMasterVolume(value);
                        }
                      },
                    ),
                  ),
                  const Icon(Icons.volume_up, size: 18),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: _skip,
                    iconSize: 34,
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                  const SizedBox(width: 16),
                  IconButton(
                    onPressed: _togglePlay,
                    iconSize: 48,
                    icon: Icon(
                      _playing ? Icons.pause_circle : Icons.play_circle,
                      color: const Color(0xFFB18AFF),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSpectrum() {
    final fft = _visualization?.fftData;
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0C1020),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(28, (index) {
          final sampleIndex = fft == null || fft.isEmpty
              ? 0
              : (index * fft.length ~/ 28).clamp(0, fft.length - 1);
          final level = fft == null || fft.isEmpty
              ? 0.05
              : fft[sampleIndex].clamp(0.04, 1.0).toDouble();
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                height: 5 + level * 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFB18AFF).withOpacity(0.45 + level * 0.5),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildQueue() {
    return Column(
      children: [
        Row(
          children: [
            const Text(
              'UP NEXT',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 2),
            ),
            const Spacer(),
            Text(
              '${_queue.length} TRACKS',
              style: TextStyle(color: Colors.white.withOpacity(.5), fontSize: 11),
            ),
            IconButton(
              onPressed: _addSongs,
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ),
        if (_queue.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Your queue is empty. Add audio files to begin.')),
          )
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _queue.length,
            onReorder: (oldIndex, newIndex) {
              setState(() {
                if (newIndex > oldIndex) newIndex--;
                final item = _queue.removeAt(oldIndex);
                _queue.insert(newIndex, item);
                if (oldIndex == _current) {
                  _current = newIndex;
                } else if (oldIndex < _current && newIndex >= _current) {
                  _current--;
                } else if (oldIndex > _current && newIndex <= _current) {
                  _current++;
                }
              });
            },
            itemBuilder: (context, index) {
              final track = _queue[index];
              final isCurrent = index == _current;
              return Container(
                key: ValueKey(track.path),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isCurrent ? const Color(0xFF29203F) : const Color(0xFF141827),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isCurrent
                        ? const Color(0xFF9B6CFF)
                        : Colors.white10,
                  ),
                ),
                child: ListTile(
                  leading: Icon(
                    isCurrent ? Icons.equalizer : Icons.music_note,
                    color: isCurrent
                        ? const Color(0xFFB89AFF)
                        : Colors.white54,
                  ),
                  title: Text(
                    track.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(isCurrent ? 'NOW PLAYING' : 'QUEUED'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: () => _startTrack(index),
                        tooltip: 'Play track',
                        icon: const Icon(Icons.play_arrow),
                      ),
                      IconButton(
                        onPressed: () => _removeTrack(index),
                        tooltip: 'Remove track',
                        icon: const Icon(Icons.close),
                      ),
                      const Icon(Icons.drag_handle, color: Colors.white38),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
