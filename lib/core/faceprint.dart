import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';

/// نتيجة كشف الوش: مكانه في الصورة (0..1) + صورة مصغرة 16x16 رمادي.
class FaceDetection {
  final bool found;
  final double cx, cy, w, h, confidence;
  final Uint8List? thumb;
  const FaceDetection({
    required this.found,
    this.cx = 0,
    this.cy = 0,
    this.w = 0,
    this.h = 0,
    this.confidence = 0,
    this.thumb,
  });
}

/// تعرف على الوش — ده تسهيل، مش أمان.
///
/// الكشف بيحصل بنظام أندرويد المدمج (android.media.FaceDetector) في الكود الأصلي،
/// والبصمة بتتحسب هنا: الصورة المصغرة 16x16 بتتطبع إحصائياً (نطرح المتوسط
/// ونقسم على الانحراف) عشان الإضاءة ما تفرقش، وبعدين بتتقارن بـcosine.
/// ده وصف شكل خام، مش موديل تعرف حقيقي: بيتبهدل مع تغيّر الإضاءة والنظارة والزاوية.
/// وبيتقدر يتخطى بصورة. عشان كده التطبيق بيقول ده صريح في شاشة التسجيل.
class FacePrint {
  static const MethodChannel _ch = MethodChannel('jarvis/native');
  static const int size = 16;

  static Future<FaceDetection> detect() async {
    try {
      final Map<dynamic, dynamic>? m =
          await _ch.invokeMethod<Map<dynamic, dynamic>>('detectFace');
      if (m == null || m['found'] != true) return const FaceDetection(found: false);
      return FaceDetection(
        found: true,
        cx: (m['cx'] as num).toDouble(),
        cy: (m['cy'] as num).toDouble(),
        w: (m['w'] as num).toDouble(),
        h: (m['h'] as num).toDouble(),
        confidence: (m['confidence'] as num?)?.toDouble() ?? 0,
        thumb: m['thumb'] as Uint8List?,
      );
    } catch (_) {
      return const FaceDetection(found: false);
    }
  }

  /// بصمة الوش من الصورة المصغرة. متجهة 256 رقم مطبوعة على طول 1.
  static List<double> embed(FaceDetection d) {
    final Uint8List? t = d.thumb;
    if (t == null || t.length != size * size) return <double>[];
    double mean = 0;
    for (final int v in t) {
      mean += v;
    }
    mean /= t.length;
    double sd = 0;
    for (final int v in t) {
      final double diff = v - mean;
      sd += diff * diff;
    }
    sd = math.sqrt(sd / t.length);
    if (sd < 1e-3) return <double>[];
    final List<double> out = List<double>.filled(t.length, 0);
    double norm = 0;
    for (int i = 0; i < t.length; i++) {
      out[i] = (t[i] - mean) / sd;
      norm += out[i] * out[i];
    }
    norm = math.sqrt(norm);
    if (norm == 0) return <double>[];
    for (int i = 0; i < out.length; i++) {
      out[i] /= norm;
    }
    return out;
  }

  static double cosine(List<double> a, List<double> b) {
    if (a.isEmpty || b.length != a.length) return 0;
    double d = 0;
    for (int i = 0; i < a.length; i++) {
      d += a[i] * b[i];
    }
    return d;
  }

  static List<double> average(List<List<double>> vs) {
    if (vs.isEmpty) return <double>[];
    final List<double> out = List<double>.filled(vs.first.length, 0);
    for (final List<double> v in vs) {
      if (v.length != out.length) continue;
      for (int i = 0; i < out.length; i++) {
        out[i] += v[i];
      }
    }
    for (int i = 0; i < out.length; i++) {
      out[i] /= vs.length;
    }
    double n = 0;
    for (final double x in out) {
      n += x * x;
    }
    n = math.sqrt(n);
    if (n == 0) return out;
    return out.map((double x) => x / n).toList();
  }
}
