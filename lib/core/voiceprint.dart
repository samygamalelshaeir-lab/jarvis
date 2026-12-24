import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';

/// بصمة الصوت — تتحسب على الجهاز من غير أي موديل خارجي أو نت.
///
/// الطريقة: MFCC (mel filterbank + DCT) على فريمات 25ms كل 10ms،
/// وبعدين إحصاءات (mean + std) على الفريمات الصوتية بس،
/// والنتيجة متجهة 40 رقم بتتطبع على طول 1.
/// المقارنة بـcosine similarity.
///
/// **دي مش أمان.** دي تحقق من المتحدث (speaker verification) وبتتقدر تتخطى
/// بتقليد كويس أو بتسجيل صوتك. PIN اختياري كعامل تاني.
class Voiceprint {
  static const int sampleRate = 16000;
  static const int frameLen = 400; // 25ms
  static const int hop = 160; // 10ms
  static const int nfft = 512;
  static const int nMel = 26;
  static const int nCep = 20;

  /// متجه الصوت من عينات PCM16 خام.
  static List<double> embed(Int16List pcm) {
    if (pcm.length < frameLen * 4) return <double>[];
    final List<List<double>> ceps = <List<double>>[];
    final List<double> energies = <double>[];
    for (int off = 0; off + frameLen <= pcm.length; off += hop) {
      final List<double> frame = List<double>.filled(nfft, 0);
      double e = 0;
      for (int i = 0; i < frameLen; i++) {
        final double v = pcm[off + i] / 32768.0;
        // Hamming window
        final double w = 0.54 - 0.46 * math.cos(2 * math.pi * i / (frameLen - 1));
        frame[i] = v * w;
        e += v * v;
      }
      energies.add(e / frameLen);
      ceps.add(_mfcc(frame));
    }
    if (ceps.isEmpty) return <double>[];

    // الفريمات الصوتية بس (فوق 15% من أعلى طاقة)
    final double maxE = energies.reduce(math.max);
    final double thr = maxE * 0.15;
    final List<List<double>> voiced = <List<double>>[];
    for (int i = 0; i < ceps.length; i++) {
      if (energies[i] >= thr) voiced.add(ceps[i]);
    }
    final List<List<double>> use = voiced.length >= 10 ? voiced : ceps;

    final List<double> mean = List<double>.filled(nCep, 0);
    for (final List<double> c in use) {
      for (int k = 0; k < nCep; k++) {
        mean[k] += c[k];
      }
    }
    for (int k = 0; k < nCep; k++) {
      mean[k] /= use.length;
    }
    final List<double> sd = List<double>.filled(nCep, 0);
    for (final List<double> c in use) {
      for (int k = 0; k < nCep; k++) {
        final double d = c[k] - mean[k];
        sd[k] += d * d;
      }
    }
    for (int k = 0; k < nCep; k++) {
      sd[k] = math.sqrt(sd[k] / use.length);
    }
    return _l2(<double>[...mean, ...sd]);
  }

  static double cosine(List<double> a, List<double> b) {
    if (a.isEmpty || b.length != a.length) return 0;
    double d = 0;
    for (int i = 0; i < a.length; i++) {
      d += a[i] * b[i];
    }
    return d; // الاتنين متطبعين على طول 1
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
    return _l2(out);
  }

  static List<double> _l2(List<double> v) {
    double n = 0;
    for (final double x in v) {
      n += x * x;
    }
    n = math.sqrt(n);
    if (n == 0) return v;
    return v.map((double x) => x / n).toList();
  }

  static List<double> _mfcc(List<double> frame) {
    final List<double> re = List<double>.from(frame);
    final List<double> im = List<double>.filled(nfft, 0);
    _fft(re, im);
    final List<double> power = List<double>.filled(nfft ~/ 2 + 1, 0);
    for (int k = 0; k <= nfft ~/ 2; k++) {
      power[k] = (re[k] * re[k] + im[k] * im[k]) / nfft;
    }
    final List<double> mel = _melEnergies(power);
    // DCT-II
    final List<double> out = List<double>.filled(nCep, 0);
    for (int c = 0; c < nCep; c++) {
      double s = 0;
      for (int m = 0; m < nMel; m++) {
        s += math.log(mel[m] + 1e-10) * math.cos(math.pi * c * (m + 0.5) / nMel);
      }
      out[c] = s;
    }
    return out;
  }

  static List<double> _melEnergies(List<double> power) {
    const double fMin = 60, fMax = 7600;
    final List<double> melPts = List<double>.generate(
        nMel + 2, (int i) => _mel(fMin + (fMax - fMin) * i / (nMel + 1)));
    final List<int> bins = melPts
        .map((double m) => (_hz(m) / (sampleRate / 2) * (nfft ~/ 2)).floor())
        .map((int b) => b.clamp(0, nfft ~/ 2))
        .toList();
    final List<double> out = List<double>.filled(nMel, 0);
    for (int m = 1; m <= nMel; m++) {
      final int l = bins[m - 1], c = bins[m], r = bins[m + 1];
      double sum = 0;
      for (int k = l; k < c; k++) {
        if (c == l) break;
        sum += power[k] * (k - l) / (c - l);
      }
      for (int k = c; k < r; k++) {
        if (r == c) break;
        sum += power[k] * (r - k) / (r - c);
      }
      out[m - 1] = sum;
    }
    return out;
  }

  static double _mel(double hz) => 2595 * (math.log(hz / 700 + 1) / math.ln10);
  static double _hz(double mel) => 700 * (math.pow(10, mel / 2595) - 1);

  /// FFT radix-2 in place.
  static void _fft(List<double> re, List<double> im) {
    final int n = re.length;
    int j = 0;
    for (int i = 1; i < n; i++) {
      int bit = n >> 1;
      while ((j & bit) != 0) {
        j ^= bit;
        bit >>= 1;
      }
      j ^= bit;
      if (i < j) {
        final double tr = re[i]; re[i] = re[j]; re[j] = tr;
        final double ti = im[i]; im[i] = im[j]; im[j] = ti;
      }
    }
    for (int len = 2; len <= n; len <<= 1) {
      final double ang = -2 * math.pi / len;
      for (int i = 0; i < n; i += len) {
        for (int k = 0; k < len ~/ 2; k++) {
          final double wr = math.cos(ang * k), wi = math.sin(ang * k);
          final int a = i + k, b = i + k + len ~/ 2;
          final double xr = re[b] * wr - im[b] * wi;
          final double xi = re[b] * wi + im[b] * wr;
          re[b] = re[a] - xr;
          im[b] = im[a] - xi;
          re[a] += xr;
          im[a] += xi;
        }
      }
    }
  }
}

/// تسجيل خام من الميكروفون لاستخدامه في البصمة.
/// التسجيل نفسه بيحصل في الكود الأصلي (Android AudioRecord) عن طريق channel،
/// عشان مفيش بلجن زيادة تتحمل مع التطبيق.
class VoiceCapture {
  static const MethodChannel _ch = MethodChannel('jarvis/native');
  static const EventChannel _level = EventChannel('jarvis/level');

  /// مستوى الصوت الحقيقي (0 لـ1) أثناء التسجيل — من نفس الميكروفون اللي بيسجل.
  static Stream<double> levels() =>
      _level.receiveBroadcastStream().map((dynamic e) => (e as num).toDouble());

  static Future<Int16List> record(Duration d) async {
    try {
      final Uint8List? bytes = await _ch.invokeMethod<Uint8List>(
          'recordPcm', <String, dynamic>{'ms': d.inMilliseconds});
      if (bytes == null || bytes.isEmpty) return Int16List(0);
      final int n = bytes.length ~/ 2;
      final Int16List out = Int16List(n);
      for (int i = 0; i < n; i++) {
        int v = bytes[i * 2] | (bytes[i * 2 + 1] << 8);
        if (v > 32767) v -= 65536;
        out[i] = v;
      }
      return out;
    } catch (_) {
      return Int16List(0);
    }
  }
}
