import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'arabic.dart';
import 'intent.dart';
import 'store.dart';

/// نتيجة تنفيذ أمر: النص اللي بيتقال + هل اتنفذ فعلاً.
class ActionResult {
  final bool ok;
  final String speak;
  final String? detail;
  const ActionResult(this.ok, this.speak, {this.detail});
}

class Actions {
  static const MethodChannel _ch = MethodChannel('jarvis/native');

  static Future<ActionResult> run(IntentResult r) async {
    switch (r.kind) {
      case IntentKind.time:
        final DateTime now = DateTime.now();
        return ActionResult(true, 'الساعة دلوقتي ${Ar.clock(now)}.');
      case IntentKind.date:
        return ActionResult(true, 'النهارده ${Ar.date(DateTime.now())}.');
      case IntentKind.battery:
        final int? lvl = await _int('battery');
        if (lvl == null) {
          return const ActionResult(false, 'مش قادر أقرا البطارية.');
        }
        return ActionResult(true, 'البطارية ${lvl}%.');
      case IntentKind.torch:
        final bool on = r.slots['on'] == '1';
        final bool? ok = await _bool('torch', <String, dynamic>{'on': on});
        if (ok != true) {
          return const ActionResult(false, 'الكشاف مش متاح على الجهاز ده.');
        }
        return ActionResult(true, on ? 'شغلت الكشاف.' : 'طفيته.');
      case IntentKind.volume:
        final bool? ok = await _bool('volume',
            <String, dynamic>{'delta': int.tryParse(r.slots['delta'] ?? '0') ?? 0});
        if (ok != true) return const ActionResult(false, 'مش عرفت أظبط الصوت.');
        return ActionResult(true,
            (int.tryParse(r.slots['delta'] ?? '0') ?? 0) > 0 ? 'علّيت الصوت.' : 'وطّيت الصوت.');
      case IntentKind.alarm:
        final int h = int.tryParse(r.slots['hour'] ?? '') ?? -1;
        final int m = int.tryParse(r.slots['minute'] ?? '') ?? 0;
        if (h < 0) return const ActionResult(false, 'الساعة مش واضحة.');
        final bool? ok = await _bool('setAlarm',
            <String, dynamic>{'hour': h, 'minute': m, 'label': 'منبه من جارفيس'});
        if (ok != true) return const ActionResult(false, 'المنبه اترفض من النظام.');
        final int h12 = h % 12 == 0 ? 12 : h % 12;
        return ActionResult(true,
            'ضبطت المنبه على $h12:${m.toString().padLeft(2, '0')}.',
            detail: 'alarm $h:$m');
      case IntentKind.timer:
        final int secs = int.tryParse(r.slots['seconds'] ?? '') ?? 0;
        if (secs <= 0) return const ActionResult(false, 'المؤقت مش واضح.');
        final bool? ok = await _bool('setTimer',
            <String, dynamic>{'seconds': secs, 'label': 'مؤقت جارفيس'});
        if (ok != true) return const ActionResult(false, 'المؤقت اترفض من النظام.');
        return ActionResult(true, 'ظبطت مؤقت $secs ثانية.',
            detail: 'timer $secs');
      case IntentKind.note:
        final String text = (r.slots['text'] ?? '').trim();
        if (text.isEmpty) return const ActionResult(false, 'الملاحظة فاضية.');
        await Store.addNote(text);
        return ActionResult(true, 'كتبت الملاحظة.', detail: text);
      case IntentKind.notesList:
        final List<String> n = await Store.notes();
        if (n.isEmpty) return const ActionResult(true, 'مفيش ملاحظات.');
        final String head = n.take(3).map((String e) => e).join('، ');
        return ActionResult(true, 'عندك ${n.length} ملاحظة. آخرهم: $head');
      case IntentKind.calculate:
        final String expr = r.slots['expr'] ?? '';
        final double? v = evalExpr(expr);
        if (v == null) return const ActionResult(false, 'الحسبة مش واضحة.');
        return ActionResult(true, 'النتيجة ${Ar.num(v)}.', detail: '$expr = $v');
      case IntentKind.openApp:
        final String app = (r.slots['app'] ?? '').trim();
        final bool? ok = await _bool('openApp', <String, dynamic>{'name': app});
        if (ok != true) {
          return ActionResult(false, 'مش لاقي تطبيق اسمه $app على الجهاز.');
        }
        return ActionResult(true, 'بفتح $app.', detail: app);
      case IntentKind.call:
        String? number = r.slots['number'];
        final String who = (r.slots['contact'] ?? '').trim();
        if (number == null && who.isNotEmpty) {
          number = await _findContact(who);
          if (number == null) {
            return ActionResult(false,
                'مش لاقي "$who" في جهات الاتصال. قول الاسم تاني أو الرقم وأنا أفتح الاتصال.');
          }
        }
        if (number == null) {
          return const ActionResult(false, 'مش عارف أكلم مين. قول الاسم أو الرقم.');
        }
        final bool? ok = await _bool('dial', <String, dynamic>{'number': number});
        if (ok != true) return const ActionResult(false, 'مش عرفت أفتح الاتصال.');
        return ActionResult(true, 'فتحت الاتصال بـ$number.', detail: number);
      case IntentKind.weather:
        return _weather((r.slots['city'] ?? '').trim());
      case IntentKind.greet:
        final int hour = DateTime.now().hour;
        return ActionResult(
            true,
            hour < 12
                ? IntentParser.pick(<String>[
                    'صباح الخير يا سامي',
                    'صباح الفل يا سامي، إيه أخبارك؟',
                    'صباح الخير، أنا سامعك'
                  ])
                : IntentParser.pick(<String>[
                    'أهلاً يا سامي',
                    'إزيك يا سامي، تحت أمرك',
                    'أهلاً بيك، إيه اللي تحتاجه؟'
                  ]));
      case IntentKind.nameInfo:
        final String nm = (r.slots['name'] ?? '').trim();
        if (nm.isEmpty) {
          await Store.setStr(Store.kPendingName, '1');
          return const ActionResult(true, 'اسمك إيه؟');
        }
        await Store.setStr(Store.kOwnerName, nm);
        await Store.setStr(Store.kPendingName, '');
        return ActionResult(true,
            IntentParser.pick(<String>['أهلاً يا $nm', 'تشرفنا يا $nm', 'عرفت، $nm']));
      case IntentKind.identity:
        return const ActionResult(
            true,
            'أنا جارفيس، مساعدك على الموبايل. بشتغل من غير نت في حاجات كتير: '
            'الوقت، المنبه، الملاحظات، الحساب، فتح التطبيقات، والكشاف.');
      case IntentKind.capability:
        return const ActionResult(
            true,
            'أقدر أقولك الوقت والتاريخ، أضبط منبه أو مؤقت، أكتب وأقرا ملاحظاتك، '
            'أحسب، أفتح تطبيق، أشغل الكشاف، أظبط الصوت، أفتح الواي فاي والبلوتوث، '
            'أقولك البطارية، وأكلم أو أبعت رسالة لحد من جهات الاتصال.');
      case IntentKind.thanks:
        return ActionResult(
            true, IntentParser.pick(<String>['العفو يا سامي', 'تحت أمرك', 'أي وقت']));
      case IntentKind.bye:
        return ActionResult(
            true,
            IntentParser.pick(<String>[
              'سلام يا سامي، أنا هنا لو احتاجتني',
              'مع السلامة، تحت أمرك في أي وقت'
            ]));
      case IntentKind.wifi:
        final bool? wifiOk = await _bool('openWifiSettings');
        if (wifiOk != true) {
          return const ActionResult(false, 'مش عرفت أفتح إعدادات الواي فاي على الجهاز ده.');
        }
        return const ActionResult(true, 'فتحت إعدادات الواي فاي.');
      case IntentKind.bluetooth:
        final bool? btOk = await _bool('openBluetoothSettings');
        if (btOk != true) {
          return const ActionResult(false, 'مش عرفت أفتح إعدادات البلوتوث على الجهاز ده.');
        }
        return const ActionResult(true, 'فتحت إعدادات البلوتوث.');
      case IntentKind.message:
        final String who = (r.slots['contact'] ?? '').trim();
        final String? num = await _findContact(who);
        if (num == null) {
          return ActionResult(false,
              'مش لاقي "$who" في جهات الاتصال. قول الاسم تاني أو الرقم.');
        }
        final bool? smsOk = await _bool('sms', <String, dynamic>{'number': num});
        if (smsOk != true) {
          return const ActionResult(false, 'مش عرفت أفتح الرسائل.');
        }
        return ActionResult(true, 'فتحت رسالة لـ$who.', detail: num);
      case IntentKind.help:
        return const ActionResult(
            true,
            'أقدر أقولك الوقت والتاريخ، أضبط منبه أو مؤقت، أكتب ملاحظة، أحسب، '
            'أفتح تطبيق، أفتح الاتصال، أقولك البطارية، أشغل الكشاف، أظبط الصوت، '
            'وأفتح الواي فاي والبلوتوث.');
      case IntentKind.stop:
        return const ActionResult(true, 'تحت أمرك.');
      case IntentKind.repeat:
        // بيتعامل معاه المساعد نفسه لأنه محتاج آخر رد.
        return const ActionResult(true, '');
      case IntentKind.vision:
        return const ActionResult(false, '');
      case IntentKind.unknown:
        return const ActionResult(false, '');
    }
  }

  static Future<ActionResult> _weather(String cityRaw) async {
    final String city = cityRaw.isEmpty ? await Store.str(Store.kCity, 'Hurghada') : cityRaw;
    try {
      final http.Response g = await http
          .get(Uri.parse(
              'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(city)}&count=1&language=ar'))
          .timeout(const Duration(seconds: 8));
      final Map<String, dynamic> gj = jsonDecode(g.body) as Map<String, dynamic>;
      final List<dynamic>? res = gj['results'] as List<dynamic>?;
      if (res == null || res.isEmpty) {
        return ActionResult(false, 'مش لاقي مدينة اسمها $city.');
      }
      final Map<String, dynamic> loc = res.first as Map<String, dynamic>;
      final double lat = (loc['latitude'] as num).toDouble();
      final double lon = (loc['longitude'] as num).toDouble();
      final String name = (loc['name'] as String?) ?? city;
      final http.Response w = await http
          .get(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$lat'
              '&longitude=$lon&current=temperature_2m,relative_humidity_2m,weather_code&timezone=auto'))
          .timeout(const Duration(seconds: 8));
      final Map<String, dynamic> wj = jsonDecode(w.body) as Map<String, dynamic>;
      final Map<String, dynamic> cur = wj['current'] as Map<String, dynamic>;
      final num temp = (cur['temperature_2m'] as num?) ?? 0;
      final num hum = (cur['relative_humidity_2m'] as num?) ?? 0;
      final int code = (cur['weather_code'] as num?)?.toInt() ?? 0;
      return ActionResult(true,
          'في $name دلوقتي ${temp.round()} درجة، والرطوبة $hum%، ${_codeText(code)}.',
          detail: 'open-meteo $name $temp');
    } catch (_) {
      return const ActionResult(false, 'محتاج نت عشان أجيب الطقس.');
    }
  }

  static String _codeText(int c) {
    if (c == 0) return 'الدنيا صافية';
    if (c <= 3) return 'فيه سحب خفيفة';
    if (c <= 48) return 'فيه شبورة';
    if (c <= 67) return 'فيه مطر';
    if (c <= 77) return 'فيه تلج';
    if (c <= 82) return 'فيه مطر متقطع';
    if (c <= 99) return 'فيه عاصفة';
    return '';
  }

  static Future<String?> _findContact(String name) async {
    if (name.trim().isEmpty) return null;
    try {
      return await _ch.invokeMethod<String>('findContact', <String, dynamic>{'name': name});
    } catch (_) {
      return null;
    }
  }

  static Future<int?> _int(String method) async {
    try {
      return await _ch.invokeMethod<int>(method);
    } catch (_) {
      return null;
    }
  }

  static Future<bool?> _bool(String method, [Map<String, dynamic>? args]) async {
    try {
      return await _ch.invokeMethod<bool>(method, args);
    } catch (_) {
      return null;
    }
  }
}
