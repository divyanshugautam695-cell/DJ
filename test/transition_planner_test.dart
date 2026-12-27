import 'package:ai_dj_studio/audio/transition_planner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses a nearby eight-bar phrase boundary', () {
    final plan = TransitionPlanner.plan(
      trackDuration: const Duration(milliseconds: 182100),
      currentPosition: const Duration(seconds: 150),
      bpm: 120,
      beatOffsetSeconds: 0.1,
      transitionSeconds: 6,
    );

    expect(plan.phraseAligned, isTrue);
    expect(plan.startAt.inMilliseconds, closeTo(176100, 2));
  });

  test('falls back to the configured timed transition when phrase is far away', () {
    final plan = TransitionPlanner.plan(
      trackDuration: const Duration(seconds: 180),
      currentPosition: const Duration(seconds: 160),
      bpm: 120,
      beatOffsetSeconds: 0.1,
      transitionSeconds: 6,
    );

    expect(plan.phraseAligned, isFalse);
    expect(plan.startAt, const Duration(seconds: 174));
  });

  test('does not schedule a phrase boundary already passed', () {
    final plan = TransitionPlanner.plan(
      trackDuration: const Duration(seconds: 180),
      currentPosition: const Duration(seconds: 175),
      bpm: 120,
      beatOffsetSeconds: 0.1,
      transitionSeconds: 6,
    );

    expect(plan.startAt, const Duration(seconds: 174));
    expect(plan.phraseAligned, isFalse);
  });
}
