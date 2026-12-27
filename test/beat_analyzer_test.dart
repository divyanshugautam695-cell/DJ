import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ai_dj_studio/audio/beat_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('estimates 120 BPM from a synthetic pulse track', () {
    const sampleRate = 8000;
    final samples = Float32List(sampleRate * 20);

    for (var beat = 0; beat < 40; beat++) {
      final start = beat * sampleRate ~/ 2;
      for (var i = 0; i < sampleRate ~/ 12; i++) {
        final envelope = 1 - i / (sampleRate / 12);
        samples[start + i] =
            (0.85 * envelope * math.sin(2 * math.pi * 220 * i / sampleRate));
      }
    }

    final result = BeatAnalyzer.analyze(
      samples,
      sampleRate: sampleRate,
      hopSize: 128,
    );

    expect(result, isNotNull);
    expect(result!.bpm, closeTo(120, 5));
  });

  test('does not invent a BPM for silence', () {
    final samples = Float32List(8000 * 12);
    expect(
      BeatAnalyzer.analyze(samples, sampleRate: 8000, hopSize: 128),
      isNull,
    );
  });
}
