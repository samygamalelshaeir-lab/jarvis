import 'arabic.dart';

enum IntentKind {
  time, date, alarm, timer, note, calculate, openApp, call, weather, battery,
  torch, volume, notesList, stop, help, vision, unknown
}

class IntentResult {
  final IntentKind kind;
  final double confidence;
  final Map<String, String> slots;
  final String? clarification;

  const IntentResult(this.kind, this.confidence,
      {this.slots = const <String, String>{}, this.clarification});

  /// أوامر بتحصل حاجة في العالم الحقيقي — دي اللي بتتأكد قبل التنفيذ.
  bool get isDestructive => const <IntentKind>{
        IntentKind.alarm,
        IntentKind.call,
        IntentKind.openApp,
        IntentKind.torch,
        IntentKind.volume,
        IntentKind.timer,
      }.contains(kind);
}

class IntentParser {
  static const double strongConfidence = 0.80;
  static const double minConfidence = 0.55;

  static IntentResult parse(String raw) {
    final String t = Ar.normalize(Ar.digitsToLatin(raw));
    if (t.isEmpty) {
      return const IntentResult(IntentKind.unknown, 0, clarification: 'مسمعتش حاجة');
    }

    if (RegExp(r'(اسكت|بطل|كفايه|شكرا|خلصنا|سلام)').hasMatch(t)) {
      return const IntentResult(IntentKind.stop, 0.95);
    }
    if (RegExp(r'(التاريخ|النهارده|انهارده|تاريخ اليوم|يوم ايه)').hasMatch(t)) {
      return const IntentResult(IntentKind.date, 0.93);
    }
    if (RegExp(r'(بطاري|الشاحن)').hasMatch(t)) {
      return const IntentResult(IntentKind.battery, 0.92);
    }
    if (RegExp(r'(كشاف|فلاش|flashlight)').hasMatch(t)) {
      final bool on = RegExp(r'(شغل|افتح|علي|فتح|on)').hasMatch(t);
      final bool off = RegExp(r'(اقفل|اطفي|طفي|off|قفل)').hasMatch(t);
      if (!on && !off) {
        return const IntentResult(IntentKind.torch, 0.5,
            clarification: 'أشغّل الكشاف ولا أطفيه؟');
      }
      return IntentResult(IntentKind.torch, 0.9,
          slots: <String, String>{'on': on ? '1' : '0'});
    }
    if (RegExp(r'(صوت|volume)').hasMatch(t) && RegExp(r'(اعلي|اوطي|زود|قلل)').hasMatch(t)) {
      final bool up = RegExp(r'(اعلي|زود|ارفع)').hasMatch(t);
      return IntentResult(IntentKind.volume, 0.85,
          slots: <String, String>{'delta': up ? '1' : '-1'});
    }

    final RegExpMatch? timer = RegExp(
            r'(بعد|موقت|تايمر|عد)\s*([0-9]+)\s*(ثانيه|ثواني|دقيقه|دقايق|دقيقتين|ساعه|ساعات)')
        .firstMatch(t);
    if (timer != null) {
      final int n = int.tryParse(timer.group(2)!) ?? 0;
      final String unit = timer.group(3)!;
      int secs = n;
      if (unit.startsWith('دقيق')) secs = n * 60;
      if (unit.startsWith('ساع')) secs = n * 3600;
      if (secs <= 0) {
        return const IntentResult(IntentKind.timer, 0.5,
            clarification: 'المؤقت كام دقيقة؟');
      }
      return IntentResult(IntentKind.timer, 0.92,
          slots: <String, String>{'seconds': '$secs'});
    }

    if (RegExp(r'(نبهني|منبه|صحيني|alarm)').hasMatch(t)) {
      final RegExpMatch? m =
          RegExp(r'(?:الساعه\s*)?([0-9]{1,2})(?::([0-9]{2}))?').firstMatch(t);
      if (m == null) {
        return const IntentResult(IntentKind.alarm, 0.5,
            clarification: 'أنبهك الساعة كام؟');
      }
      int h = int.tryParse(m.group(1)!) ?? -1;
      final int min = int.tryParse(m.group(2) ?? '0') ?? 0;
      if (h < 0 || h > 23 || min > 59) {
        return const IntentResult(IntentKind.alarm, 0.4,
            clarification: 'الساعة غريبة، قولها تاني.');
      }
      if (RegExp(r'(بالليل|بعد الظهر|العصر|المسا)').hasMatch(t) && h < 12) h += 12;
      if (RegExp(r'(الصبح|الفجر)').hasMatch(t) && h == 12) h = 0;
      return IntentResult(IntentKind.alarm, 0.9,
          slots: <String, String>{'hour': '$h', 'minute': '$min'});
    }

    if (RegExp(r'(الساعه|الوقت|كام ساعه)').hasMatch(t)) {
      return const IntentResult(IntentKind.time, 0.95);
    }
    if (RegExp(r'(ملاحظاتي|الملاحظات)').hasMatch(t)) {
      return const IntentResult(IntentKind.notesList, 0.9);
    }

    final RegExpMatch? note =
        RegExp(r'(?:اكتب|سجل|احفظ|ملاحظه|فكرني)\s*(?:ملاحظه)?\s*(.+)').firstMatch(t);
    if (note != null) {
      final String body = note.group(1)!.trim();
      if (body.length < 2) {
        return const IntentResult(IntentKind.note, 0.5,
            clarification: 'أكتب إيه بالظبط؟');
      }
      return IntentResult(IntentKind.note, 0.88,
          slots: <String, String>{'text': body});
    }

    if (RegExp(r'(كلم|اتصل|رن علي|call)').hasMatch(t)) {
      final RegExpMatch? num = RegExp(r'(\+?[0-9]{6,15})').firstMatch(t);
      if (num != null) {
        return IntentResult(IntentKind.call, 0.9,
            slots: <String, String>{'number': num.group(1)!});
      }
      final RegExpMatch? who =
          RegExp(r'(?:كلم|اتصل ب|اتصل|رن علي)\s*([\u0600-\u06FF ]{2,30})').firstMatch(t);
      final String name = (who?.group(1) ?? '').trim();
      if (name.isEmpty) {
        return const IntentResult(IntentKind.call, 0.45, clarification: 'أكلم مين؟');
      }
      return IntentResult(IntentKind.call, 0.75,
          slots: <String, String>{'contact': name});
    }

    if (RegExp(r'(افتح|شغل|open)\s').hasMatch(t)) {
      final RegExpMatch? m =
          RegExp(r'(?:افتح|شغل|open)\s+([\u0600-\u06FFa-z ]{2,30})').firstMatch(t);
      final String app = (m?.group(1) ?? '').trim();
      if (app.isEmpty) {
        return const IntentResult(IntentKind.openApp, 0.45,
            clarification: 'أفتح إيه؟');
      }
      return IntentResult(IntentKind.openApp, 0.85,
          slots: <String, String>{'app': app});
    }

    if (RegExp(r'(الجو|الطقس|مطره|درجه الحراره|weather)').hasMatch(t)) {
      final RegExpMatch? m =
          RegExp(r'(?:في|ف)\s+([\u0600-\u06FFa-z ]{3,25})').firstMatch(t);
      return IntentResult(IntentKind.weather, 0.85,
          slots: <String, String>{'city': (m?.group(1) ?? '').trim()});
    }

    final String? calc = _tryCalculate(t);
    if (calc != null) {
      return IntentResult(IntentKind.calculate, 0.9,
          slots: <String, String>{'expr': calc});
    }

    if (RegExp(r'(ايه دي|ايه ده|ايه دا|اللي في ايدي|اللي في ايدي ده|شوف دي|شوف ده|ايه الحاجه دي|what is this)').hasMatch(t)) {
      return const IntentResult(IntentKind.vision, 0.9);
    }

    if (RegExp(r'(الاوامر|بتعرف تعمل ايه|مساعده|help)').hasMatch(t)) {
      return const IntentResult(IntentKind.help, 0.85);
    }

    return const IntentResult(IntentKind.unknown, 0.2);
  }

  static const Map<String, String> _ops = <String, String>{
    'زائد': '+', 'زايد': '+', 'موجب': '+', 'ناقص': '-', 'سالب': '-',
    'مضروب': '*', 'ضرب': '*', 'في': '*', 'قسمه': '/', 'تقسيم': '/',
  };

  static String? _tryCalculate(String t) {
    String s = t;
    if (RegExp(r'(كام|احسب|الحسبه|يساوي|ناتج|زائد|زايد|ناقص|مضروب|ضرب|قسمه|تقسيم)').hasMatch(s) ||
        RegExp(r'[0-9]\s*[\+\-\*/]').hasMatch(s)) {
      _ops.forEach((String k, String v) => s = s.replaceAll(k, v));
      s = s.replaceAll(RegExp(r'[^\d\.\+\-\*/\(\)\^ ]'), ' ');
      s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
      final RegExpMatch? e =
          RegExp(r'([\d\.]+(?:\s*[\+\-\*/^]\s*[\d\.]+)+)').firstMatch(s);
      if (e != null) return e.group(1)!.replaceAll(' ', '');
    }
    return null;
  }
}

/// حاسبة آمنة (مش بتستخدم eval).
double? evalExpr(String e) {
  final _P p = _P(e);
  final double? v = p.expr();
  if (p.i != p.s.length || v == null || v.isNaN || v.isInfinite) return null;
  return v;
}

class _P {
  final String s;
  int i = 0;
  _P(this.s);

  void ws() {
    while (i < s.length && s[i] == ' ') {
      i++;
    }
  }

  double? expr() {
    double? v = term();
    if (v == null) return null;
    ws();
    while (i < s.length && (s[i] == '+' || s[i] == '-')) {
      final String op = s[i++];
      final double? r = term();
      if (r == null) return null;
      v = op == '+' ? v! + r : v! - r;
      ws();
    }
    return v;
  }

  double? term() {
    double? v = pow2();
    if (v == null) return null;
    ws();
    while (i < s.length && (s[i] == '*' || s[i] == '/')) {
      final String op = s[i++];
      final double? r = pow2();
      if (r == null) return null;
      if (op == '/' && r == 0) return null;
      v = op == '*' ? v! * r : v! / r;
      ws();
    }
    return v;
  }

  double? pow2() {
    final double? b = unary();
    if (b == null) return null;
    ws();
    if (i < s.length && s[i] == '^') {
      i++;
      final double? e = pow2();
      if (e == null) return null;
      double r = 1;
      for (var k = 0; k < e.round().abs(); k++) {
        r *= b;
      }
      return r;
    }
    return b;
  }

  double? unary() {
    ws();
    if (i < s.length && s[i] == '-') {
      i++;
      final double? v = unary();
      return v == null ? null : -v;
    }
    if (i < s.length && s[i] == '(') {
      i++;
      final double? v = expr();
      ws();
      if (i < s.length && s[i] == ')') i++;
      return v;
    }
    final int st = i;
    while (i < s.length && RegExp(r'[0-9\.]').hasMatch(s[i])) {
      i++;
    }
    if (st == i) return null;
    return double.tryParse(s.substring(st, i));
  }
}
