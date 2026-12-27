class TransitionPlan {
  const TransitionPlan({
    required this.startAt,
    required this.phraseAligned,
  });

  final Duration startAt;
  final bool phraseAligned;
}

/// Selects a safe transition start near a musical phrase boundary.
///
/// If the previous phrase boundary is too far from the preferred end-of-track
/// transition point, the planner falls back to the configured timed position.
class TransitionPlanner {
  const TransitionPlanner._();

  static TransitionPlan plan({
    required Duration trackDuration,
    required Duration currentPosition,
    required double bpm,
    required double beatOffsetSeconds,
    required double transitionSeconds,
    int phraseBeats = 32,
    double toleranceSeconds = 6,
  }) {
    final durationSeconds = trackDuration.inMilliseconds / 1000.0;
    final currentSeconds = currentPosition.inMilliseconds / 1000.0;
    final fallbackSeconds =
        (durationSeconds - transitionSeconds).clamp(0.0, durationSeconds);

    if (!bpm.isFinite || bpm <= 0 || phraseBeats <= 0) {
      return TransitionPlan(
        startAt: Duration(milliseconds: (fallbackSeconds * 1000).round()),
        phraseAligned: false,
      );
    }

    final phraseSeconds = 60.0 / bpm * phraseBeats;
    if (phraseSeconds <= 0 || !phraseSeconds.isFinite) {
      return TransitionPlan(
        startAt: Duration(milliseconds: (fallbackSeconds * 1000).round()),
        phraseAligned: false,
      );
    }

    final elapsedFromOffset = fallbackSeconds - beatOffsetSeconds;
    final completedPhrases = (elapsedFromOffset / phraseSeconds).floor();
    final candidate = beatOffsetSeconds + completedPhrases * phraseSeconds;
    final gap = fallbackSeconds - candidate;

    final canUsePhrase = candidate > currentSeconds &&
        candidate >= 0 &&
        candidate < durationSeconds &&
        gap >= 0 &&
        gap <= toleranceSeconds;

    final startSeconds = canUsePhrase ? candidate : fallbackSeconds;
    return TransitionPlan(
      startAt: Duration(milliseconds: (startSeconds * 1000).round()),
      phraseAligned: canUsePhrase,
    );
  }
}
