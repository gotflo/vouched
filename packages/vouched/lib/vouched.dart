/// Catches bad sensor readings, and gives the reason for each one.
///
/// Start with [Audit.of] for data you already have, or [Gate] for a live
/// stream. Both learn their settings from the data and explain each one.
library;

export 'src/audit.dart' show Audit, Episode, Excursion;
export 'src/gate.dart' show Gate;
export 'src/impact.dart' show Impact, Review;
export 'src/method.dart' show Method, methods;
export 'src/reading.dart' show Quality, Reading, Reason, Sample;
export 'src/rules.dart'
    show Decided, LeaveOut, Question, Rules, Setting, SpikeRule;
export 'src/sight.dart' show Sight;
export 'src/summary.dart' show Summary;
