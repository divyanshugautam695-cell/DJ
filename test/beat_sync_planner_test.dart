import 'package:ai_dj_studio/audio/beat_sync_planner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches tempo and aligns incoming beat phase to outgoing deck', () {
    final plan = BeatSyncPlanner.plan(
      outgoingBpm: 120,
      incomingBpm: 124,
      outgoingOffsetSeconds: 0.1,
      incomingOffsetSeconds: 0.2,
      outgoingPosition: const Duration(milliseconds: 10350),
      incomingDuration: const Duration(minutes: 4),
      outgoingConfidence: 0.8,
      incomingConfidence: 0.7,
    );

    expect(plan.phaseAligned, isTrue);
    expect(plan.tempoScale, closeTo(120 / 124, 0.0001));
    expect(plan.incomingStart.inMicroseconds / 1000000, closeTo(0.441935, 0.002));
  });

  test('falls back safely when BPM gap is outside the allowed range', () {
    final plan = BeatSyncPlanner.plan(
      outgoingBpm: 140,
      incomingBpm: 100,
      outgoingOffsetSeconds: 0,
      incomingOffsetSeconds: 0,
      outgoingPosition: const Duration(seconds: 30),
      incomingDuration: const Duration(minutes: 3),
    );

    expect(plan.phaseAligned, isFalse);
    expect(plan.tempoScale, 1);
    expect(plan.incomingStart, Duration.zero);
  });

  test('falls back when beat analysis confidence is low', () {
    final plan = BeatSyncPlanner.plan(
      outgoingBpm: 120,
      incomingBpm: 122,
      outgoingOffsetSeconds: 0,
      incomingOffsetSeconds: 0,
      outgoingPosition: const Duration(seconds: 30),
      incomingDuration: const Duration(minutes: 3),
      incomingConfidence: 0.1,
    );

    expect(plan.phaseAligned, isFalse);
  });
}
