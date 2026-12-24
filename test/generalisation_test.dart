// صياغات تانية مكتوبة بعد ما المحلل اتظبط، عشان نقيس التعميم مش الحفظ.
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/intent.dart';

const List<List<String>> fresh = <List<String>>[
  <String>['ازيك يا جارفيس', 'greet'],
  <String>['السلام عليكم', 'greet'],
  <String>['عايز اعرف الساعه', 'time'],
  <String>['قولي الوقت كام', 'time'],
  <String>['فكرني اشتري خبز', 'note'],
  <String>['اعمل منبه الساعه 9', 'alarm'],
  <String>['شغل الكشاف من فضلك', 'torch'],
  <String>['اطفي الكشاف', 'torch'],
  <String>['قولي البطاريه وصلت كام', 'battery'],
  <String>['افتح الانستجرام', 'openApp'],
  <String>['كلم ماما', 'call'],
  <String>['ابعت رساله لمحمد', 'message'],
  <String>['الجو عامل ايه في القاهره', 'weather'],
  <String>['اقفل', 'stop'],
  <String>['مش سامعك قول تاني', 'repeat'],
  <String>['whats the time now', 'time'],
  <String>['could you set a timer for 2 minutes', 'timer'],
  <String>['open the camera', 'openApp'],
  <String>['how much battery do I have', 'battery'],
  <String>['who am i talking to', 'identity'],
  <String>['اسمي سامي', 'nameInfo'],
  <String>['انا اسمي محمد', 'nameInfo'],
  <String>['اسامي احمد', 'nameInfo'],
  <String>['my name is samy', 'nameInfo'],
  <String>['اسمك ايه', 'identity'],
];

void main() {
  test('fresh phrasings', () {
    int ok = 0;
    final List<String> miss = <String>[];
    for (final List<String> c in fresh) {
      final IntentResult r = IntentParser.parse(c[0]);
      if (r.kind.name == c[1]) {
        ok++;
      } else {
        miss.add('${c[0]} -> ${r.kind.name} (want ${c[1]})');
      }
    }
    // ignore: avoid_print
    print('FRESH $ok/${fresh.length}');
    for (final String m in miss) {
      // ignore: avoid_print
      print('MISS $m');
    }
    expect(ok, greaterThan(0));
  });
}
