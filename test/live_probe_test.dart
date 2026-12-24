// اختبار حقيقي على الـAPI بمفتاح المستخدم: بيتشغل بس لما GEMINI_KEY_FILE متظبط.
// الهدف: نتأكد إن حلقة الأدوات بتاعتنا بترد فعلاً، مش إن الكود بيكومپايل.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/agent.dart';
import 'package:jarvis/core/brain.dart';
import 'package:jarvis/core/tools.dart';

void main() {
  final String path = Platform.environment['GEMINI_KEY_FILE'] ?? '';
  test('live: models, plan, tool round trip', () async {
    if (path.isEmpty || !File(path).existsSync()) {
      // ignore: avoid_print
      print('LIVE SKIP (no key file)');
      return;
    }
    final String key = File(path).readAsStringSync().trim();

    final List<String> models = await Agent.listModels(apiKey: key);
    // ignore: avoid_print
    print('MODELS_COUNT ${models.length}');
    // ignore: avoid_print
    print('PICKED_BEST ${Agent.pickBest(models)}');

    final AgentStep plan =
        await Agent.plan(text: 'افتح واتساب', apiKey: key, model: '');
    // ignore: avoid_print
    print('PLAN call=${plan.call?.name} args=${plan.call?.args} '
        'sig_len=${plan.call?.signature.length} err=${plan.error}');
    // ignore: avoid_print
    print('MODEL_USED ${Agent.lastGoodModel}');

    if (plan.call == null) {
      fail('no tool call: ${plan.error}');
    }

    final AgentStep fin = await Agent.finish(
      text: 'افتح واتساب',
      call: plan.call!,
      outcome: const ToolOutcome(true, 'فتحت واتساب.',
          data: <String, dynamic>{'app': 'واتساب'}),
      apiKey: key,
      model: '',
    );
    // ignore: avoid_print
    print('FINISH text=${fin.text} err=${fin.error}');
    expect(fin.text, isNotNull);

    // أداة تانية: تذكير، عشان نتأكد إن الـschema بيمشي
    final AgentStep plan2 = await Agent.plan(
        text: 'فكرني أشتري لبن بكرة الساعة 6 بالليل',
        apiKey: key,
        model: '');
    // ignore: avoid_print
    print('PLAN2 call=${plan2.call?.name} args=${plan2.call?.args} text=${plan2.text} err=${plan2.error}');

    // المسار العادي بدون أدوات
    final BrainReply? plain = await Brain.ask(
        question: 'قوللي في جملة واحدة إنت بتعمل إيه',
        apiKey: key,
        model: '');
    // ignore: avoid_print
    print('PLAIN fromModel=${plain?.fromModel} text=${plain?.text}');
  }, timeout: const Timeout(Duration(seconds: 120)));
}
