// قياس: كام أمر من قايمة ثابتة جارفيس بيفهمه من غير مفتاح ومن غير نت.
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/intent.dart';

const List<String> arabic60 = <String>[
  'إزيك', 'صباح الخير', 'مساء الخير', 'أهلاً', 'مرحبا يا جارفيس', 'عامل إيه',
  'إيه الأخبار', 'إنت مين', 'اسمك إيه', 'بتعمل إيه', 'بتعرف تعمل إيه',
  'تقدر تساعدني في إيه', 'شكراً', 'متشكر جداً', 'تسلم', 'سلام', 'مع السلامة',
  'الساعة كام', 'الوقت دلوقتي إيه', 'كام ساعة', 'التاريخ النهارده',
  'النهارده كام', 'يوم إيه النهارده', 'نبهني الساعة 7', 'نبهني الساعة 6:30 الصبح',
  'صحيني 8 بالليل', 'ضبط منبه على 5', 'بعد 5 دقايق', 'بعد 10 ثواني',
  'مؤقت 3 دقايق', 'عد 20 ثانية', 'اكتب ملاحظة اشتري لبن',
  'سجل ملاحظة الاجتماع بكرة', 'احفظ ملاحظة رقم الأب 010', 'ملاحظاتي',
  'إيه الملاحظات', '5 + 7', 'كام 12 في 8', 'احسب 100 ناقص 25', '9 ضرب 9',
  'افتح واتساب', 'افتح يوتيوب', 'شغل الكاميرا', 'افتح الكشاف', 'اقفل الكشاف',
  'طفي الفلاش', 'علي الصوت', 'وطي الصوت', 'زود الصوت', 'قلل الصوت',
  'البطارية كام', 'الشاحن فيه', 'افتح الواي فاي', 'الواي فاي', 'افتح البلوتوث',
  'البلوتوث', 'كلم أحمد', 'اتصل ب 01012345678', 'ابعت رسالة لأحمد', 'الجو في الغردقة',
];

const List<String> english40 = <String>[
  'hello', 'hi', 'good morning', 'hey jarvis', 'how are you', 'who are you',
  "what's your name", 'what can you do', 'what do you do', 'thanks',
  'thank you', 'bye', 'goodbye', 'what time is it', 'the time',
  "what's the date", 'what day is it', 'set a timer for 5 minutes',
  'timer 30 seconds', 'in 10 minutes', 'set an alarm for 7', 'wake me at 6:30',
  'remind me at 8', 'take a note buy milk', 'note that the meeting is at 5',
  'write down call dad', 'my notes', 'show notes', '5 + 7',
  "what's 12 times 8", '100 minus 25', 'open whatsapp', 'launch youtube',
  'turn on the flashlight', 'turn off the torch', 'volume up',
  'turn down the sound', 'battery', 'open wifi', 'open bluetooth',
];

final Map<String, IntentKind> expected = <String, IntentKind>{
  'إزيك': IntentKind.greet, 'صباح الخير': IntentKind.greet,
  'مساء الخير': IntentKind.greet, 'أهلاً': IntentKind.greet,
  'مرحبا يا جارفيس': IntentKind.greet, 'عامل إيه': IntentKind.greet,
  'إيه الأخبار': IntentKind.greet, 'إنت مين': IntentKind.identity,
  'اسمك إيه': IntentKind.identity, 'بتعمل إيه': IntentKind.capability,
  'بتعرف تعمل إيه': IntentKind.capability,
  'تقدر تساعدني في إيه': IntentKind.capability, 'شكراً': IntentKind.thanks,
  'متشكر جداً': IntentKind.thanks, 'تسلم': IntentKind.thanks,
  'سلام': IntentKind.bye, 'مع السلامة': IntentKind.bye,
  'الساعة كام': IntentKind.time, 'الوقت دلوقتي إيه': IntentKind.time,
  'كام ساعة': IntentKind.time, 'التاريخ النهارده': IntentKind.date,
  'النهارده كام': IntentKind.date, 'يوم إيه النهارده': IntentKind.date,
  'نبهني الساعة 7': IntentKind.alarm, 'نبهني الساعة 6:30 الصبح': IntentKind.alarm,
  'صحيني 8 بالليل': IntentKind.alarm, 'ضبط منبه على 5': IntentKind.alarm,
  'بعد 5 دقايق': IntentKind.timer, 'بعد 10 ثواني': IntentKind.timer,
  'مؤقت 3 دقايق': IntentKind.timer, 'عد 20 ثانية': IntentKind.timer,
  'اكتب ملاحظة اشتري لبن': IntentKind.note,
  'سجل ملاحظة الاجتماع بكرة': IntentKind.note,
  'احفظ ملاحظة رقم الأب 010': IntentKind.note, 'ملاحظاتي': IntentKind.notesList,
  'إيه الملاحظات': IntentKind.notesList, '5 + 7': IntentKind.calculate,
  'كام 12 في 8': IntentKind.calculate, 'احسب 100 ناقص 25': IntentKind.calculate,
  '9 ضرب 9': IntentKind.calculate, 'افتح واتساب': IntentKind.openApp,
  'افتح يوتيوب': IntentKind.openApp, 'شغل الكاميرا': IntentKind.openApp,
  'افتح الكشاف': IntentKind.torch, 'اقفل الكشاف': IntentKind.torch,
  'طفي الفلاش': IntentKind.torch, 'علي الصوت': IntentKind.volume,
  'وطي الصوت': IntentKind.volume, 'زود الصوت': IntentKind.volume,
  'قلل الصوت': IntentKind.volume, 'البطارية كام': IntentKind.battery,
  'الشاحن فيه': IntentKind.battery, 'افتح الواي فاي': IntentKind.wifi,
  'الواي فاي': IntentKind.wifi, 'افتح البلوتوث': IntentKind.bluetooth,
  'البلوتوث': IntentKind.bluetooth, 'كلم أحمد': IntentKind.call,
  'اتصل ب 01012345678': IntentKind.call, 'ابعت رسالة لأحمد': IntentKind.message,
  'الجو في الغردقة': IntentKind.weather,
  'hello': IntentKind.greet, 'hi': IntentKind.greet,
  'good morning': IntentKind.greet, 'hey jarvis': IntentKind.greet,
  'how are you': IntentKind.greet, 'who are you': IntentKind.identity,
  "what's your name": IntentKind.identity, 'what can you do': IntentKind.capability,
  'what do you do': IntentKind.capability, 'thanks': IntentKind.thanks,
  'thank you': IntentKind.thanks, 'bye': IntentKind.bye, 'goodbye': IntentKind.bye,
  'what time is it': IntentKind.time, 'the time': IntentKind.time,
  "what's the date": IntentKind.date, 'what day is it': IntentKind.date,
  'set a timer for 5 minutes': IntentKind.timer, 'timer 30 seconds': IntentKind.timer,
  'in 10 minutes': IntentKind.timer, 'set an alarm for 7': IntentKind.alarm,
  'wake me at 6:30': IntentKind.alarm, 'remind me at 8': IntentKind.alarm,
  'take a note buy milk': IntentKind.note,
  'note that the meeting is at 5': IntentKind.note,
  'write down call dad': IntentKind.note, 'my notes': IntentKind.notesList,
  'show notes': IntentKind.notesList, '5 + 7': IntentKind.calculate,
  "what's 12 times 8": IntentKind.calculate, '100 minus 25': IntentKind.calculate,
  'open whatsapp': IntentKind.openApp, 'launch youtube': IntentKind.openApp,
  'turn on the flashlight': IntentKind.torch, 'turn off the torch': IntentKind.torch,
  'volume up': IntentKind.volume, 'turn down the sound': IntentKind.volume,
  'battery': IntentKind.battery, 'open wifi': IntentKind.wifi,
  'open bluetooth': IntentKind.bluetooth,
};

void main() {
  test('offline command coverage', () {
    int okAr = 0, okEn = 0;
    final List<String> fails = <String>[];
    for (final String c in arabic60) {
      final IntentResult r = IntentParser.parse(c);
      final IntentKind? want = expected[c];
      if (want == r.kind) {
        okAr++;
      } else {
        fails.add('AR  $c -> ${r.kind.name} (want ${want?.name})');
      }
    }
    for (final String c in english40) {
      final IntentResult r = IntentParser.parse(c);
      final IntentKind? want = expected[c];
      if (want == r.kind) {
        okEn++;
      } else {
        fails.add('EN  $c -> ${r.kind.name} (want ${want?.name})');
      }
    }
    // ignore: avoid_print
    print('OFFLINE_AR $okAr/${arabic60.length}');
    // ignore: avoid_print
    print('OFFLINE_EN $okEn/${english40.length}');
    for (final String f in fails) {
      // ignore: avoid_print
      print('FAIL $f');
    }
    expect(okAr + okEn, greaterThan(0));
  });
}
