import 'dart:math';
import 'arabic.dart';

/// كل اللي جارفيس بيفهمه من غير نت ومن غير مفتاح.
enum IntentKind {
  greet, identity, capability, thanks, bye, repeat, nameInfo,
  time, date, alarm, timer, note, notesList, calculate,
  openApp, call, message, weather, battery, torch, volume,
  wifi, bluetooth, stop, help, vision, unknown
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
        IntentKind.timer,
        IntentKind.call,
        IntentKind.message,
        IntentKind.openApp,
        IntentKind.torch,
        IntentKind.volume,
        IntentKind.wifi,
        IntentKind.bluetooth,
      }.contains(kind);
}

/// محلل الأوامر المحلي: عربي مصري وإنجليزي، من غير أي موديل.
/// الهدف إنه يفهم كلام عادي واسع، ويقول بصراحة لما الأمر بره اللي يعرفه.
class IntentParser {
  static const double strongConfidence = 0.80;
  static const double minConfidence = 0.55;

  static final Random _rnd = Random();

  static RegExp _re(String p) => RegExp(p);

  static bool _has(String t, String p) => _re(p).hasMatch(t);

  static IntentResult parse(String raw) {
    final String t = Ar.normalize(Ar.digitsToLatin(raw));
    if (t.isEmpty) {
      return const IntentResult(IntentKind.unknown, 0, clarification: 'مسمعتش حاجة');
    }

    // 1) شوف الصورة
    if (_has(t, r'(ايه دي|ايه ده|ايه دا|اللي في ايدي|شوف دي|شوف ده|ايه الحاجه دي|what is this|whats this)')) {
      return const IntentResult(IntentKind.vision, 0.9);
    }

    // 2) الكشاف
    if (_has(t, r'(كشاف|فلاش|flashlight|torch)')) {
      final bool on = _has(t, r'(شغل|افتح|علي|فتح|on|turn on)');
      final bool off = _has(t, r'(اقفل|اطفي|طفي|off|turn off)');
      if (!on && !off) {
        return const IntentResult(IntentKind.torch, 0.5,
            clarification: 'أشغّل الكشاف ولا أطفيه؟');
      }
      return IntentResult(IntentKind.torch, 0.92,
          slots: <String, String>{'on': on ? '1' : '0'});
    }

    // 3) واي فاي وبلوتوث
    if (_has(t, r'(واي فاي|وايفاي|wifi|wi fi|wireless)')) {
      return const IntentResult(IntentKind.wifi, 0.9);
    }
    if (_has(t, r'(بلوتوث|bluetooth)')) {
      return const IntentResult(IntentKind.bluetooth, 0.9);
    }

    // 4) الصوت
    if (_has(t, r'(صوت|volume|sound)') &&
        _has(t, r'(اعلي|زود|ارفع|علي الصوت|up|louder|higher)')) {
      return const IntentResult(IntentKind.volume, 0.88,
          slots: <String, String>{'delta': '1'});
    }
    if (_has(t, r'(صوت|volume|sound)') &&
        _has(t, r'(اوطي|قلل|وطي|down|quieter|lower)')) {
      return const IntentResult(IntentKind.volume, 0.88,
          slots: <String, String>{'delta': '-1'});
    }

    // 5) البطارية
    if (_has(t, r'(بطاري|الشاحن|battery|charge)')) {
      return const IntentResult(IntentKind.battery, 0.92);
    }

    // 6) مؤقت: بعد ٥ دقايق / in 5 minutes
    final RegExpMatch? timerAr = _re(
            r'(?:بعد|موقت|تايمر|عد)\s*([0-9]+)\s*(ثانيه|ثواني|دقيقه|دقايق|دقيقتين|ساعه|ساعات|ساعتين)')
        .firstMatch(t);
    if (timerAr != null) {
      final int secs = _secs(timerAr.group(1)!, timerAr.group(2)!);
      if (secs > 0) {
        return IntentResult(IntentKind.timer, 0.92,
            slots: <String, String>{'seconds': '$secs'});
      }
    }
    final RegExpMatch? timerEn = _re(
            r'(?:timer|in)(?:\s+(?:for|a|an))?\s*([0-9]+)\s*(second|seconds|sec|secs|minute|minutes|min|mins|hour|hours|hr|hrs)')
        .firstMatch(t);
    if (timerEn != null) {
      final int secs = _secs(timerEn.group(1)!, timerEn.group(2)!);
      if (secs > 0) {
        return IntentResult(IntentKind.timer, 0.92,
            slots: <String, String>{'seconds': '$secs'});
      }
    }

    // 7) منبه/تذكير بمعاد
    if (_has(t, r'(نبهني|منبه|صحيني|فكرني الساعه|alarm|wake me|remind me at)')) {
      final RegExpMatch? m =
          _re(r'(?:الساعه\s*)?([0-9]{1,2})(?::([0-9]{2}))?').firstMatch(t);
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
      if (_has(t, r'(بالليل|بعد الظهر|العصر|المسا|pm|evening)') && h < 12) h += 12;
      if (_has(t, r'(الصبح|الفجر|am)') && h == 12) h = 0;
      return IntentResult(IntentKind.alarm, 0.9,
          slots: <String, String>{'hour': '$h', 'minute': '$min'});
    }

    // 7.5) اسمه: لازم يتعرف قبل الملاحظات
    if (_has(t, r'(اسمي|انا اسمي|اسامي|my name is|call me)')) {
      final RegExpMatch? m = _re(
              r'(?:انا اسمي|اسمي|اسامي|my name is|call me)\s*([\u0600-\u06FFa-z ]{0,30})')
          .firstMatch(t);
      final String nm = (m?.group(1) ?? '').trim();
      return IntentResult(IntentKind.nameInfo, 0.95,
          slots: <String, String>{'name': nm});
    }

    // 8) الملاحظات
    if (_has(t, r'(ملاحظاتي|الملاحظات|my notes|show notes|list notes)')) {
      return const IntentResult(IntentKind.notesList, 0.9);
    }
    final RegExpMatch? note = _re(
            r'(?:اكتب|سجل|احفظ|ملاحظه|فكرني|write down|note that|remember that|note)\s*(?:ملاحظه)?\s*(.+)')
        .firstMatch(t);
    if (note != null) {
      final String body = note.group(1)!.trim();
      if (body.length >= 2) {
        return IntentResult(IntentKind.note, 0.88,
            slots: <String, String>{'text': body});
      }
    }

    // 9) رسالة
    final RegExpMatch? msg = _re(
            r'(?:ابعت|بعت)\s*رساله\s*(?:ل)?\s*([\u0600-\u06FFa-z ]{2,30})|(?:رساله ل|قول ل|ابعت ل|message|text|send a message to)\s+([\u0600-\u06FFa-z ]{2,30})')
        .firstMatch(t);
    if (msg != null) {
      final String who = (msg.group(1) ?? msg.group(2) ?? '').trim();
      return IntentResult(IntentKind.message, 0.85,
          slots: <String, String>{'contact': who});
    }

    // 10) مكالمة
    if (_has(t, r'(كلم|اتصل|رن علي|call)')) {
      final RegExpMatch? num = _re(r'(\+?[0-9]{6,15})').firstMatch(t);
      if (num != null) {
        return IntentResult(IntentKind.call, 0.9,
            slots: <String, String>{'number': num.group(1)!});
      }
      final RegExpMatch? who =
          _re(r'(?:كلم|اتصل ب|اتصل|رن علي|call)\s*([\u0600-\u06FFa-z ]{2,30})').firstMatch(t);
      final String name = (who?.group(1) ?? '').trim();
      if (name.isEmpty) {
        return const IntentResult(IntentKind.call, 0.45, clarification: 'أكلم مين؟');
      }
      return IntentResult(IntentKind.call, 0.8,
          slots: <String, String>{'contact': name});
    }

    // 11) فتح تطبيق (بعد واي فاي/بلوتوث/كشاف عشان "افتح الواي فاي" يروح للواي فاي)
    if (_has(t, r'(افتح|شغل|open|launch|start)\s+')) {
      final RegExpMatch? m =
          _re(r'(?:افتح|شغل|open|launch|start)\s+([\u0600-\u06FFa-z ]{2,30})').firstMatch(t);
      final String app = (m?.group(1) ?? '').trim();
      if (app.isNotEmpty) {
        return IntentResult(IntentKind.openApp, 0.85,
            slots: <String, String>{'app': app});
      }
      return const IntentResult(IntentKind.openApp, 0.45, clarification: 'أفتح إيه؟');
    }

    // 12) الطقس
    if (_has(t, r'(الجو|الطقس|مطره|درجه الحراره|weather|temperature)')) {
      final RegExpMatch? m =
          _re(r'(?:في|ف|in)\s+([\u0600-\u06FFa-z ]{3,25})').firstMatch(t);
      return IntentResult(IntentKind.weather, 0.85,
          slots: <String, String>{'city': (m?.group(1) ?? '').trim()});
    }

    // 13) حسابات (قبل الوقت: "what's 12 times 8" مش سؤال عن الساعة)
    final String? calc = _tryCalculate(t);
    if (calc != null) {
      return IntentResult(IntentKind.calculate, 0.9,
          slots: <String, String>{'expr': calc});
    }

    // 14) الوقت والتاريخ
    if (_has(t, r'(الساعه|الوقت|كام ساعه|what.*time|the time|time now)')) {
      return const IntentResult(IntentKind.time, 0.95);
    }
    if (_has(t, r'(التاريخ|النهارده كام|تاريخ اليوم|يوم ايه|what.*date|today.*date|what day)')) {
      return const IntentResult(IntentKind.date, 0.93);
    }

    // 15) كلام عادي
    if (_has(t, r'^(اهلا|مرحبا|هاي|هالو|السلام عليكم|ازيك|ازاي حالك|عامل ايه|اخبارك|ايه الاخبار|صباح الخير|صباحو|مساء الخير|hello|hi|hey|good morning|good evening|how are you)')) {
      return const IntentResult(IntentKind.greet, 0.95);
    }
    if (_has(t, r'(انت مين|مين انت|اسمك ايه|who are you|who am i talking to|who is this|what.*your name)')) {
      return const IntentResult(IntentKind.identity, 0.95);
    }
    if (_has(t, r'(بتعمل ايه|بتعرف تعمل ايه|تقدر تعمل ايه|تقدر تساعدني في ايه|what can you do|what do you do)')) {
      return const IntentResult(IntentKind.capability, 0.95);
    }
    if (_has(t, r'(شكرا|متشكر|تسلم|ميرسي|thanks|thank you|thx)')) {
      return const IntentResult(IntentKind.thanks, 0.95);
    }
    if (_has(t, r'(سلام عليكم|^سلام$|مع السلامه|تصبح علي خير|باي|bye|goodbye|see you)')) {
      return const IntentResult(IntentKind.bye, 0.9);
    }

    // 16) أوامر التحكم في الجلسة
    if (_has(t, r'^(اسكت|بطل|كفايه|خلصنا|اقفل|stop|enough|shut up|be quiet)')) {
      return const IntentResult(IntentKind.stop, 0.95);
    }
    if (_has(t, r'(قول تاني|كرر|مسمعتش|repeat|say (that )?again|pardon)')) {
      return const IntentResult(IntentKind.repeat, 0.9);
    }
    if (_has(t, r'(الاوامر|بتعرف تعمل ايه|مساعده|help)')) {
      return const IntentResult(IntentKind.help, 0.85);
    }

    return const IntentResult(IntentKind.unknown, 0.2);
  }

  /// كلام عشوائي بسيط: عشان الردود متبقاش قالب واحد مكرر.
  static String pick(List<String> options) => options[_rnd.nextInt(options.length)];

  static int _secs(String n, String unit) {
    final int v = int.tryParse(n) ?? 0;
    final String u = unit.toLowerCase();
    if (u.startsWith('ث') || u.startsWith('sec')) return v;
    if (u.startsWith('د') || u.startsWith('min')) return v * 60;
    if (u.startsWith('س') || u.startsWith('hour') || u.startsWith('hr')) return v * 3600;
    return v;
  }

  static const Map<String, String> _ops = <String, String>{
    'زائد': '+', 'زايد': '+', 'موجب': '+', 'ناقص': '-', 'سالب': '-',
    'مضروب': '*', 'ضرب': '*', 'في': '*', 'قسمه': '/', 'تقسيم': '/',
    'plus': '+', 'minus': '-', 'times': '*', 'multiplied': '*', 'divided': '/',
  };

  static String? _tryCalculate(String t) {
    String s = t;
    if (_has(s, r'(كام|احسب|الحسبه|يساوي|ناتج|زائد|زايد|ناقص|مضروب|ضرب|قسمه|تقسيم|plus|minus|times|divided|calculate|whats)') ||
        _has(s, r'[0-9]\s*[\+\-\*/]')) {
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
