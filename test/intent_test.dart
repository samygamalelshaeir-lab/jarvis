import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/intent.dart';

/// مجموعة جمل عربية بنفس الطريقة اللي سامي بيتكلم بيها.
/// الغرض: نقيس دقة فهم الأوامر (مش دقة التعرف على الكلام).
const List<List<String>> corpus = <List<String>>[
  <String>['الساعة كام', 'time'],
  <String>['الوقت دلوقتي ايه', 'time'],
  <String>['كام الساعة', 'time'],
  <String>['التاريخ النهارده', 'date'],
  <String>['النهارده كام', 'date'],
  <String>['نبهني الساعة 7 الصبح', 'alarm'],
  <String>['منبه 6:30 بالليل', 'alarm'],
  <String>['صحيني ٥', 'alarm'],
  <String>['بعد 10 دقايق', 'timer'],
  <String>['مؤقت 5 دقايق', 'timer'],
  <String>['اكتب ملاحظة اشتري شاحن', 'note'],
  <String>['سجل ملاحظة اجتماع بكرة', 'note'],
  <String>['ملاحظاتي', 'notesList'],
  <String>['٢٢ زائد ٥', 'calculate'],
  <String>['احسب 12 في 3', 'calculate'],
  <String>['كام 100 ناقص 25', 'calculate'],
  <String>['افتح واتساب', 'openApp'],
  <String>['شغل يوتيوب', 'openApp'],
  <String>['كلم 01012345678', 'call'],
  <String>['البطارية كام', 'battery'],
  <String>['شغل الكشاف', 'torch'],
  <String>['اطفي الكشاف', 'torch'],
  <String>['الجو في اسكندرية', 'weather'],
  <String>['إيه دي', 'vision'],
  <String>['إيه اللي في إيدي ده', 'vision'],
  <String>['شوف دي', 'vision'],
  <String>['اسكت', 'stop'],
];

void main() {
  test('دقة فهم الأوامر على جمل عربية', () {
    int correct = 0;
    final List<String> misses = <String>[];
    final Stopwatch sw = Stopwatch()..start();
    for (final List<String> row in corpus) {
      final IntentResult r = IntentParser.parse(row[0]);
      if (r.kind.name == row[1]) {
        correct++;
      } else {
        misses.add('"${row[0]}" -> ${r.kind.name} (متوقع ${row[1]}, ثقة ${r.confidence})');
      }
    }
    sw.stop();
    final double acc = correct / corpus.length;
    // ignore: avoid_print
    print('PARSER_ACCURACY ${correct}/${corpus.length} = '
        '${(acc * 100).toStringAsFixed(1)}%  في ${sw.elapsedMicroseconds / 1000} ms '
        '(${(sw.elapsedMicroseconds / 1000 / corpus.length).toStringAsFixed(2)} ms/جملة)');
    for (final String m in misses) {
      // ignore: avoid_print
      print('MISS $m');
    }
    expect(acc, greaterThan(0.7));
  });

  test('الحاسبة', () {
    expect(evalExpr('22+5'), 27);
    expect(evalExpr('12*3'), 36);
    expect(evalExpr('100-25'), 75);
    expect(evalExpr('(2+3)*4'), 20);
  });
}
