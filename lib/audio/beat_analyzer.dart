import 'dart:math' as math;
import 'dart:typed_data';

class BeatAnalysis {
  const BeatAnalysis({
    required this.bpm,
    required this.confidence,
    required this.sampleCount,
    required this.beatOffsetSeconds,
  });

  final double bpm;
  final double confidence;
  final int sampleCount;
  final double beatOffsetSeconds;
}

/// Estimates tempo from decoded mono/stereo-downmixed PCM samples.
///
/// This is an analysis estimate, not a guaranteed beat grid. Low-confidence
/// results should never be used to force a tempo match.
class BeatAnalyzer {
  const BeatAnalyzer._();

  static BeatAnalysis? analyze(
    Float32List samples, {
    required int sampleRate,
    int hopSize = 512,
    double minBpm = 70,
    double maxBpm = 180,
  }) {
    if (sampleRate <= 0 || hopSize <= 0 || samples.length < sampleRate * 8) {
      return null;
    }

    final frameCount = samples.length ~/ hopSize;
    if (frameCount < 100) return null;

    final rms = Float64List(frameCount);
    for (var frame = 0; frame < frameCount; frame++) {
      final start = frame * hopSize;
      var sum = 0.0;
      for (var i = 0; i < hopSize; i++) {
        final sample = samples[start + i].toDouble();
        sum += sample * sample;
      }
      rms[frame] = math.sqrt(sum / hopSize);
    }

    // Positive energy changes form a simple onset-strength envelope.
    final onset = Float64List(frameCount);
    for (var i = 1; i < frameCount; i++) {
      final rise = rms[i] - rms[i - 1];
      onset[i] = rise > 0 ? rise : 0;
    }

    // Smooth one-frame fluctuations without erasing beat transients.
    final smooth = Float64List(frameCount);
    for (var i = 1; i < frameCount - 1; i++) {
      smooth[i] = (onset[i - 1] + onset[i] * 2 + onset[i + 1]) / 4;
    }

    final framesPerSecond = sampleRate / hopSize;
    final minLag = (framesPerSecond * 60 / maxBpm).floor().clamp(1, frameCount - 2);
    final maxLag = (framesPerSecond * 60 / minBpm).ceil().clamp(minLag + 1, frameCount ~/ 2);

    var bestLag = 0;
    var bestScore = -1.0;
    var scoreTotal = 0.0;
    var scoreCount = 0;

    for (var lag = minLag; lag <= maxLag; lag++) {
      var cross = 0.0;
      var leftPower = 0.0;
      var rightPower = 0.0;
      for (var i = lag; i < frameCount; i++) {
        final a = smooth[i];
        final b = smooth[i - lag];
        cross += a * b;
        leftPower += a * a;
        rightPower += b * b;
      }
      final denominator = math.sqrt(leftPower * rightPower);
      final score = denominator > 0 ? cross / denominator : 0.0;
      scoreTotal += score;
      scoreCount++;

      // Prefer the faster tempo if two harmonic candidates are nearly tied.
      if (score > bestScore * 1.015 ||
          (score >= bestScore * 0.985 && (bestLag == 0 || lag < bestLag))) {
        bestScore = score;
        bestLag = lag;
      }
    }

    if (bestLag == 0 || bestScore <= 0) return null;
    final bpm = 60 * framesPerSecond / bestLag;
    if (!bpm.isFinite || bpm < minBpm || bpm > maxBpm) return null;

    final averageScore = scoreCount == 0 ? 0.0 : scoreTotal / scoreCount;
    final confidence = ((bestScore - averageScore) / (1 - averageScore))
        .clamp(0.0, 1.0)
        .toDouble();

    // Fold the onset envelope over the detected beat period to estimate phase.
    final phaseStrength = Float64List(bestLag);
    for (var i = 0; i < frameCount; i++) {
      phaseStrength[i % bestLag] += smooth[i];
    }
    var bestPhase = 0;
    for (var phase = 1; phase < bestLag; phase++) {
      if (phaseStrength[phase] > phaseStrength[bestPhase]) {
        bestPhase = phase;
      }
    }

    return BeatAnalysis(
      bpm: bpm,
      confidence: confidence,
      sampleCount: samples.length,
      beatOffsetSeconds: bestPhase * hopSize / sampleRate,
    );
  }
}
