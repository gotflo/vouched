/// Sensor readings that say what they are worth.
///
/// Start with [Audit.of] for data you already have, or [Gate] for a live
/// stream. Both learn their settings from the data and explain each one.
library;

export 'src/audit.dart' show Audit, Episode;
export 'src/gate.dart' show Gate;
export 'src/impact.dart' show Impact;
export 'src/method.dart' show Method, methods;
export 'src/reading.dart' show Quality, Reading, Reason, Sample;
export 'src/rules.dart' show Decided, Question, Rules, Setting, SpikeRule;
export 'src/summary.dart' show Summary;
