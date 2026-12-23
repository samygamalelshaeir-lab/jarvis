import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';

/// ٢١ نقطة إيد من MediaPipe: x,y مطبعة 0..1 وz عمق نسبي.
class HandFrame {
  final bool found;
  final Float64List pts;
  final String label;
  final double fps;
  HandFrame({required this.found, Float64List? pts, this.label = '', this.fps = 0})
      : pts = pts ?? Float64List(0);

  bool get hasData => found && pts.length >= 63;

  double x(int i) => pts[i * 3];
  double y(int i) => pts[i * 3 + 1];

  /// زاوية الإيد في المستوى (من الرسغ لوسط السلاميات) بالراديان.
  double get roll => _angle(0, 9);

  /// المسافة بين الإبهام والسبابة (قفشة) مطبعة.
  double get pinch => _dist(4, 8);

  /// المسافة بين السلامية الوسطى والصغيرة = فتح الإيد.
  double get spread => _dist(5, 17);

  double _dist(int a, int b) {
    final double dx = x(a) - x(b);
    final double dy = y(a) - y(b);
    return math.sqrt(dx * dx + dy * dy);
  }

  double _angle(int a, int b) {
    final double dx = x(b) - x(a);
    final double dy = y(b) - y(a);
    return math.atan2(dy, dx);
  }
}

/// تتبع الإيد على كاميرا الموبايل، من غير أي سينسور زيادة.
///
/// الكشف نفسه بـMediaPipe HandLandmarker (موديل ٧.٥ ميجا جوه الـAPK، بيشتغل
/// على الجهاز من غير نت). التطبيق بياخد فريم ثابت كل مرة، فالمعدل اللي بيطلع
/// في الحقيقة هو حوالي فريم لاتنين في الثانية، مش ٣٠: ده مش تتبع فيديو سلس،
/// ده لقطات متتابعة. عشان كده الحركة بتتقرأ من آخر فريم بسلاسة بينهم.
class HandTracking {
  static const MethodChannel _ch = MethodChannel('jarvis/native');
  static const EventChannel _events = EventChannel('jarvis/hand');

  /// ستريم متصل: كل فريم كاميرا بيروح للموديل، والنتيجة بتوصل هنا.
  /// المعدل اللي بيوصل هو المعدل الحقيقي اللي الجهاز قدر عليه.
  static Stream<HandFrame> stream() => _events.receiveBroadcastStream().map((dynamic e) {
        if (e is! Map) return HandFrame(found: false);
        final bool found = e['found'] == true;
        final Float64List pts = (e['pts'] as Float64List?) ?? Float64List(0);
        return HandFrame(
          found: found,
          pts: pts,
          label: (e['label'] as String?) ?? '',
          fps: (e['fps'] as num?)?.toDouble() ?? 0,
        );
      });

  static Future<void> startStream() async {
    try {
      await _ch.invokeMethod<bool>('startHandStream');
    } catch (_) {}
  }

  static Future<void> stopStream() async {
    try {
      await _ch.invokeMethod<bool>('stopHandStream');
    } catch (_) {}
  }

  static Future<HandFrame> detect() async {
    try {
      final Map<dynamic, dynamic>? m =
          await _ch.invokeMethod<Map<dynamic, dynamic>>('detectHand');
      if (m == null || m['found'] != true) return HandFrame(found: false);
      final Float64List pts = (m['pts'] as Float64List?) ?? Float64List(0);
      return HandFrame(
        found: true,
        pts: pts,
        label: (m['label'] as String?) ?? '',
        fps: (m['fps'] as num?)?.toDouble() ?? 0,
      );
    } catch (_) {
      return HandFrame(found: false);
    }
  }
}
