import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';

import 'beat_analyzer.dart';

/// Two-deck audio core for AI DJ Studio.
///
/// The UI owns track order and DJ decisions; this class owns native audio
/// sources, playback handles, deck gain and master-bus effects.
enum DjDeck { a, b }

class DjAudioEngine {
  DjAudioEngine._();

  static final DjAudioEngine instance = DjAudioEngine._();

  final SoLoud _audio = SoLoud.instance;
  final Map<String, AudioSource> _sources = <String, AudioSource>{};

  SoundHandle? _deckA;
  SoundHandle? _deckB;
  bool _initialized = false;
  double _masterVolume = 1.0;
  bool _bassBoostHeld = false;
  bool _echoHeld = false;
  bool _lowPassHeld = false;
  RandomAccessFile? _recordingFile;
  StreamSubscription<Uint8List>? _recordingSubscription;
  Completer<void>? _recordingDone;
  Future<void> _recordingWriteQueue = Future<void>.value();
  String? _recordingPath;
  Object? _recordingError;

  bool get isRecording => _recordingSubscription != null;

  bool get isInitialized => _initialized && _audio.isInitialized;

  Future<void> initialize() async {
    if (isInitialized) return;
    await _audio.init(
      sampleRate: 44100,
      bufferSize: 1024,
      channels: Channels.stereo,
      lowLatency: true,
    );
    _audio.setVisualizationEnabled(
      true,
      windowSize: 1024,
      kind: VisualizationKind.waveAndFft,
      channel: VisualizationChannel.merged,
    );
    // Keep a safety limiter last in the global chain.
    _audio.filters.limiterFilter.activate();
    _initialized = true;
  }

  SoundHandle? handleFor(DjDeck deck) =>
      deck == DjDeck.a ? _deckA : _deckB;

  Future<AudioSource> _sourceFor(String path) async {
    final cached = _sources[path];
    if (cached != null && _audio.isValidAudioSource(cached)) return cached;
    final source = await _audio.loadFile(path, mode: LoadMode.disk);
    _sources[path] = source;
    return source;
  }

  Future<Duration> durationFor(String path) async =>
      _audio.getLength(await _sourceFor(path));

  Future<SoundHandle> playOnDeck(
    DjDeck deck,
    String path, {
    double volume = 1,
    bool paused = false,
    double speed = 1,
    bool preservePitch = false,
  }) async {
    await initialize();
    await stopDeck(deck);
    final source = await _sourceFor(path);
    final handle = _audio.play(
      source,
      volume: volume.clamp(0.0, 1.0).toDouble(),
      paused: paused,
      scale: speed.clamp(0.5, 2.0).toDouble(),
      preservePitch: preservePitch ? PreservePitchMode.music : null,
      fadeIn: const Duration(milliseconds: 15),
    );
    if (deck == DjDeck.a) {
      _deckA = handle;
    } else {
      _deckB = handle;
    }
    return handle;
  }

  Future<BeatAnalysis?> analyzeTrack(String path) async {
    await initialize();
    final duration = await durationFor(path);
    final seconds = math.min(30.0, duration.inMilliseconds / 1000.0);
    if (seconds < 8) return null;

    // Sample a bounded 30-second window at 11.025 kHz (~1.3 MB max).
    const analysisSampleRate = 11025;
    final sampleCount = (seconds * analysisSampleRate).round();
    final samples = await _audio.readSamplesFromFile(
      path,
      sampleCount,
      startTime: 0,
      endTime: seconds,
    );
    return BeatAnalyzer.analyze(
      samples,
      sampleRate: analysisSampleRate,
      hopSize: 256,
    );
  }

  Duration positionFor(DjDeck deck) {
    final handle = handleFor(deck);
    if (handle == null || !_audio.getIsValidVoiceHandle(handle)) {
      return Duration.zero;
    }
    return _audio.getPosition(handle);
  }

  bool isHandleValid(DjDeck deck) {
    final handle = handleFor(deck);
    return handle != null && _audio.getIsValidVoiceHandle(handle);
  }

  void setDeckVolume(DjDeck deck, double volume) {
    final handle = handleFor(deck);
    if (handle == null || !_audio.getIsValidVoiceHandle(handle)) return;
    _audio.setVolume(handle, volume.clamp(0.0, 1.0).toDouble());
  }

  void pauseDeck(DjDeck deck, bool paused) {
    final handle = handleFor(deck);
    if (handle == null || !_audio.getIsValidVoiceHandle(handle)) return;
    _audio.setPause(handle, paused, fade: const Duration(milliseconds: 15));
  }

  Future<void> seekDeck(DjDeck deck, Duration position) async {
    final handle = handleFor(deck);
    if (handle == null || !_audio.getIsValidVoiceHandle(handle)) return;
    await _audio.seek(handle, position);
  }

  Future<void> stopDeck(DjDeck deck) async {
    final handle = handleFor(deck);
    if (handle != null && _audio.getIsValidVoiceHandle(handle)) {
      await _audio.stop(handle, fadeOut: const Duration(milliseconds: 15));
    }
    if (deck == DjDeck.a) {
      _deckA = null;
    } else {
      _deckB = null;
    }
  }

  void setMasterVolume(double volume) {
    _masterVolume = volume.clamp(0.0, 1.0).toDouble();
    if (!isInitialized) return;
    _audio.setGlobalVolume(_masterVolume);
  }

  void setEcho(bool enabled) {
    _echoHeld = enabled;
    if (!isInitialized) return;
    final filter = _audio.filters.echoFilter;
    if (enabled) {
      if (!filter.isActive) filter.activate();
      filter.delay.value = 0.32;
      filter.decay.value = 0.42;
      filter.wet.value = 0.28;
    } else if (filter.isActive) {
      filter.deactivate();
    }
  }

  void setReverb(bool enabled) {
    if (!isInitialized) return;
    final filter = _audio.filters.freeverbFilter;
    if (enabled) {
      if (!filter.isActive) filter.activate();
      filter.roomSize.value = 0.72;
      filter.damp.value = 0.35;
      filter.width.value = 0.85;
      filter.wet.value = 0.22;
    } else if (filter.isActive) {
      filter.deactivate();
    }
  }

  void setBassBoost(bool enabled) {
    if (!isInitialized) return;
    final filter = _audio.filters.bassBoostFilter;
    _bassBoostHeld = enabled;
    if (enabled) {
      if (!filter.isActive) filter.activate();
      filter.boost.value = 1.35;
      filter.wet.value = 0.45;
    } else if (filter.isActive) {
      filter.deactivate();
    }
  }

  void triggerBassDrop() {
    if (!isInitialized) return;
    final filter = _audio.filters.bassBoostFilter;
    if (!filter.isActive) filter.activate();
    filter.boost.value = 1.9;
    filter.wet.value = 0.72;
    _audio.fadeGlobalVolume(
      _masterVolume * 0.72,
      const Duration(milliseconds: 90),
    );
    Future<void>.delayed(const Duration(milliseconds: 160), () {
      if (isInitialized) {
        _audio.fadeGlobalVolume(_masterVolume, const Duration(milliseconds: 420));
      }
    });
    filter.boost.fadeFilterParameter(
      to: 1.0,
      time: const Duration(milliseconds: 650),
    );
    filter.wet.fadeFilterParameter(
      to: 0.0,
      time: const Duration(milliseconds: 650),
    );
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (isInitialized && filter.isActive && !_bassBoostHeld) {
        filter.deactivate();
      }
    });
  }

  void setLowPass(bool enabled, {double cutoffHz = 1200}) {
    _lowPassHeld = enabled;
    if (!isInitialized) return;
    final filter = _audio.filters.biquadResonantFilter;
    if (enabled) {
      if (!filter.isActive) filter.activate();
      filter.type.value = 0;
      filter.frequency.value = cutoffHz.clamp(80.0, 18000.0);
      filter.resonance.value = 1.0;
      filter.wet.value = 1.0;
    } else if (filter.isActive) {
      filter.deactivate();
    }
  }

  void runAutoTransitionEffects({
    Duration duration = const Duration(seconds: 2),
  }) {
    if (!isInitialized) return;

    final echo = _audio.filters.echoFilter;
    if (!echo.isActive) echo.activate();
    echo.delay.value = 0.24;
    echo.decay.value = 0.38;
    echo.wet.value = 0.2;

    final filter = _audio.filters.biquadResonantFilter;
    if (!filter.isActive) filter.activate();
    filter.type.value = 0;
    filter.frequency.value = 700;
    filter.resonance.value = 1.0;
    filter.wet.value = 0.9;
    filter.frequency.fadeFilterParameter(
      to: 18000,
      time: duration,
    );

    Future<void>.delayed(duration + const Duration(milliseconds: 350), () {
      if (!isInitialized) return;
      if (!_echoHeld && echo.isActive) echo.deactivate();
      if (!_lowPassHeld && filter.isActive) filter.deactivate();
    });
  }

  void sweepLowPass({Duration duration = const Duration(seconds: 2)}) {
    if (!isInitialized) return;
    final filter = _audio.filters.biquadResonantFilter;
    if (!filter.isActive) {
      filter.activate();
      filter.type.value = 0;
      filter.frequency.value = 350;
      filter.resonance.value = 1.0;
      filter.wet.value = 1.0;
    }
    filter.frequency.fadeFilterParameter(to: 16000, time: duration);
    Future<void>.delayed(duration + const Duration(milliseconds: 250), () {
      if (isInitialized && !_lowPassHeld && filter.isActive) {
        filter.deactivate();
      }
    });
  }

  Future<String> startRecording() async {
    await initialize();
    if (isRecording) throw StateError('A mix recording is already running.');

    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final path = '${directory.path}/ai-dj-mix-$stamp.wav';
    final fileHandle = await File(path).open(mode: FileMode.write);

    _recordingFile = fileHandle;
    _recordingPath = path;
    _recordingDone = Completer<void>();
    _recordingWriteQueue = Future<void>.value();
    _recordingError = null;

    final stream = _audio.startMixerOutputStream(
      format: MixerOutputFormat.wav,
      sampleRate: 44100,
      channels: 2,
      bufferSizeBytes: 32 * 1024 * 1024,
      notificationThresholdBytes: 16384,
    );
    _recordingSubscription = stream.listen(
      (chunk) {
        _recordingWriteQueue = _recordingWriteQueue.then((_) async {
          await fileHandle.writeFrom(chunk);
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        _recordingError = error;
        if (!(_recordingDone?.isCompleted ?? true)) {
          _recordingDone!.complete();
        }
      },
      onDone: () {
        if (!(_recordingDone?.isCompleted ?? true)) {
          _recordingDone!.complete();
        }
      },
    );
    return path;
  }

  Future<File> stopRecording() async {
    final subscription = _recordingSubscription;
    final fileHandle = _recordingFile;
    final path = _recordingPath;
    if (subscription == null || fileHandle == null || path == null) {
      throw StateError('No mix recording is active.');
    }

    _audio.stopMixerOutputStream();
    await _recordingDone?.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () {},
    );
    await _recordingWriteQueue;

    final header = _audio.getMixerOutputWavHeader();
    if (header.length == 44) {
      await fileHandle.setPosition(0);
      await fileHandle.writeFrom(header);
    }
    await fileHandle.close();
    await subscription.cancel();

    _recordingSubscription = null;
    _recordingFile = null;
    _recordingDone = null;
    _recordingPath = null;

    final error = _recordingError;
    _recordingError = null;
    if (error != null) throw StateError('Mix recording failed: $error');
    return File(path);
  }

  Future<String?> exportRecording(File file) async {
    if (Platform.isAndroid || Platform.isIOS) {
      return FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(sourceFilePath: file.path),
      );
    }

    final outputPath = await FilePicker.platform.saveFile(
      dialogTitle: 'Export DJ mix',
      fileName: 'AI-DJ-Mix.wav',
      type: FileType.custom,
      allowedExtensions: ['wav'],
    );
    if (outputPath == null) return null;
    await file.copy(outputPath);
    return outputPath;
  }

  Stream<AudioVisualizationData> get visualizationStream =>
      _audio.audioVisualizationEvents;

  Future<void> dispose() async {
    if (!_initialized || !_audio.isInitialized) return;
    if (isRecording) {
      try {
        await stopRecording();
      } catch (_) {
        // Continue engine teardown even if an unfinished recording failed.
      }
    }
    await stopDeck(DjDeck.a);
    await stopDeck(DjDeck.b);
    await _audio.disposeAllSources();
    _sources.clear();
    _audio.deinit();
    _initialized = false;
  }
}
