import 'dart:math' as math;

class BeatSyncPlan {
  const BeatSyncPlan({
    required this.incomingStart,
    required this.tempoScale,
    required this.phaseAligned,
  });

  final Duration incomingStart;
  final double tempoScale;
  final bool phaseAligned;
}

/// Aligns the incoming deck's beat phase to the outgoing deck at mix start.
/// The incoming tempo scale is outgoing BPM / incoming BPM.
class BeatSyncPlanner {
  const BeatSyncPlanner._();

  static BeatSyncPlan plan({
    required double outgoingBpm,
    required double incomingBpm,
    required double outgoingOffsetSeconds,
    required double incomingOffsetSeconds,
    required Duration outgoingPosition,
    required Duration incomingDuration,
    double minConfidence = 0.25,
    double outgoingConfidence = 1,
    double incomingConfidence = 1,
    double maxTempoAdjustment = 0.08,
  }) {
    final ratio = outgoingBpm / incomingBpm;
    final tempoUsable = outgoingBpm.isFinite &&
        incomingBpm.isFinite &&
        outgoingBpm > 0 &&
        incomingBpm > 0 &&
        ratio >= 1 - maxTempoAdjustment &&
        ratio <= 1 + maxTempoAdjustment;
    final confidenceUsable = outgoingConfidence >= minConfidence &&
        incomingConfidence >= minConfidence;
    if (!tempoUsable || !confidenceUsable) {
      return BeatSyncPlan(
        incomingStart: Duration.zero,
        tempoScale: 1,
        phaseAligned: false,
      );
    }

    final outgoingPeriod = 60 / outgoingBpm;
    final incomingPeriod = 60 / incomingBpm;
    final outgoingSeconds = outgoingPosition.inMicroseconds / 1000000;
    final outgoingPhase = ((outgoingSeconds - outgoingOffsetSeconds) %
            outgoingPeriod +
        outgoingPeriod) %
        outgoingPeriod;
    final phaseFraction = outgoingPhase / outgoingPeriod;
    final incomingSeconds = incomingOffsetSeconds + phaseFraction * incomingPeriod;
    final maxSeconds = incomingDuration.inMicroseconds / 1000000;
    final safeStart = incomingSeconds.clamp(0.0, math.max(0.0, maxSeconds - 0.05));

    return BeatSyncPlan(
      incomingStart: Duration(microseconds: (safeStart * 1000000).round()),
      tempoScale: ratio,
      phaseAligned: true,
    );
  }
}
