/// A chart that shows what a sensor really measured.
///
/// Give [VouchedChart] an `Audit` for data you already have, or use
/// [VouchedChart.live] with a [LiveGate] to follow a sensor. [VouchedRibbon]
/// sums up a whole signal in one band. [VouchedStyle] and [VouchedLabels] hold
/// the look and the words, which you can change.
library;

export 'package:vouched/vouched.dart';

export 'src/chart.dart' show VouchedChart;
export 'src/fault.dart' show Fault;
export 'src/labels.dart' show VouchedEnglish, VouchedFrench, VouchedLabels;
export 'src/live.dart' show LiveGate;
export 'src/ribbon.dart' show VouchedRibbon;
export 'src/style.dart'
    show VouchedBand, VouchedMarker, VouchedPart, VouchedStyle, VouchedTrace;
