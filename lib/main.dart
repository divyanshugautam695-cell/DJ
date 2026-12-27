import 'dart:async';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

void main() => runApp(const AiDjApp());

class Track {
  Track(this.path, this.name);
  final String path;
  final String name;
}

class AiDjApp extends StatelessWidget {
  const AiDjApp({super.key});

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
        home: const DjHome(),
      );
}

class DjHome extends StatefulWidget {
  const DjHome({super.key});

  @override
  State<DjHome> createState() => _DjHomeState();
}

class _DjHomeState extends State<DjHome> {
  final AudioPlayer _deckA = AudioPlayer(playerId: 'deck-a');
  final AudioPlayer _deckB = AudioPlayer(playerId: 'deck-b');
  final List<Track> _queue = [];

  int _current = -1;
  bool _autoDj = false;
  bool _playing = false;
  bool _transitioning = false;
  bool _manualMixActive = false;
  bool _incomingIsB = true;
  double _crossfade = 0;
  double _masterVolume = 1.0;
  double _transitionSeconds = 6.0;
  bool _fadeTickRunning = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<void>? _completeSubscription;
  Timer? _fadeTimer;
  String _status = 'Add music to build your queue';

  AudioPlayer get _active => _incomingIsB ? _deckA : _deckB;
  AudioPlayer get _standby => _incomingIsB ? _deckB : _deckA;

  @override
  void initState() {
    super.initState();
    _bindActiveStreams();
  }

  void _bindActiveStreams() {
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _completeSubscription?.cancel();

    _positionSubscription = _active.onPositionChanged.listen((position) {
      if (!mounted) return;
      setState(() => _position = position);
      if (_autoDj &&
          !_transitioning &&
          _duration.inSeconds > 0 &&
          (_duration - position).inSeconds <= _transitionSeconds.ceil() + 2) {
        _prepareAndCrossfade();
      }
    });

    _durationSubscription = _active.onDurationChanged.listen((duration) {
      if (!mounted) return;
      setState(() => _duration = duration);
    });

    _completeSubscription = _active.onPlayerComplete.listen((_) {
      _onTrackEnded();
    });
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

    _fadeTimer?.cancel();
    _fadeTickRunning = false;
    _transitioning = false;
    _manualMixActive = false;
    await _deckA.stop();
    await _deckB.stop();
    await _deckA.setVolume(_masterVolume);
    await _deckB.setVolume(0);

    _incomingIsB = true;
    _crossfade = 0;
    _current = index;

    await _deckA.play(DeviceFileSource(_queue[index].path));
    if (!mounted) return;

    setState(() {
      _playing = true;
      _position = Duration.zero;
      _duration = Duration.zero;
      _status = 'Playing • ${_queue[index].name}';
    });
    _bindActiveStreams();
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
      final incoming = _standby;
      final outgoing = _active;
      await incoming.setVolume(0);
      await incoming.play(DeviceFileSource(nextTrack.path));

      var step = 0;
      final steps = (_transitionSeconds * 10).round().clamp(10, 120);
      _fadeTimer?.cancel();
      _fadeTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) async {
        if (_fadeTickRunning || !_playing) return;
        _fadeTickRunning = true;
        step++;
        final amount = (step / steps).clamp(0.0, 1.0).toDouble();
        _crossfade = amount;
        final angle = amount * (math.pi / 2);
        final incomingGain = math.sin(angle) * _masterVolume;
        final outgoingGain = math.cos(angle) * _masterVolume;
        await incoming.setVolume(incomingGain);
        await outgoing.setVolume(outgoingGain);

        if (mounted) {
          setState(() => _status = 'Equal-power mix • ${(amount * 100).round()}%');
        }

        if (step >= steps) {
          timer.cancel();
          await outgoing.stop();
          _current++;
          _incomingIsB = !_incomingIsB;
          _crossfade = 0;
          _transitioning = false;

          if (mounted) {
            setState(() {
              _playing = true;
              _position = Duration.zero;
              _duration = Duration.zero;
              _status = 'Playing • ${_queue[_current].name}';
            });
          }
          _bindActiveStreams();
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
    final incoming = _standby;
    try {
      await incoming.setVolume(0);
      await incoming.play(DeviceFileSource(_queue[_current + 1].path));
      if (!mounted) return;
      setState(() {
        _crossfade = 0;
        _status = 'Manual crossfade ready • move the crossfader to blend';
      });
    } catch (error) {
      _transitioning = false;
      _manualMixActive = false;
      if (mounted) setState(() => _status = 'Could not load next deck: $error');
    }
  }

  Future<void> _setManualCrossfade(double amount) async {
    if (!_manualMixActive) return;
    final value = amount.clamp(0.0, 1.0).toDouble();
    final angle = value * (math.pi / 2);
    _crossfade = value;
    await _active.setVolume(math.cos(angle) * _masterVolume);
    await _standby.setVolume(math.sin(angle) * _masterVolume);
    if (mounted) {
      setState(() => _status = 'Manual crossfade • ${(value * 100).round()}%');
    }
    if (value >= 0.999) {
      final outgoing = _active;
      await outgoing.stop();
      _current++;
      _incomingIsB = !_incomingIsB;
      _crossfade = 0;
      _manualMixActive = false;
      _transitioning = false;
      if (mounted) {
        setState(() {
          _playing = true;
          _position = Duration.zero;
          _duration = Duration.zero;
          _status = 'Playing • ${_queue[_current].name}';
        });
      }
      _bindActiveStreams();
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
      await _active.pause();
      if (_transitioning) await _standby.pause();
      if (mounted) {
        setState(() {
          _playing = false;
          _status = 'Paused';
        });
      }
    } else {
      await _active.resume();
      if (_transitioning) await _standby.resume();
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

  void _removeTrack(int index) {
    if (index < 0 || index >= _queue.length) return;
    setState(() {
      _queue.removeAt(index);
      if (index < _current) _current--;
      if (_queue.isEmpty) {
        _current = -1;
        _playing = false;
      } else if (index == _current) {
        _current = -1;
        _playing = false;
        _status = 'Track removed • choose another track to play';
      }
    });
  }

  String _formatTime(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _fadeTimer?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _completeSubscription?.cancel();
    _deckA.dispose();
    _deckB.dispose();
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
                      'DEVELOPMENT BUILD: Local playback, queue control and a basic volume crossfade are available. Beat analysis, beat matching, generated effects and mix export are not implemented yet.',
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
                ? 'Auto DJ starts the next queued track near the end and fades between decks.'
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
                    : (value) => _active.seek(Duration(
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
                          final angle = _crossfade * (math.pi / 2);
                          await _active.setVolume(math.cos(angle) * value);
                          await _standby.setVolume(math.sin(angle) * value);
                        } else {
                          await _active.setVolume(value);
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
