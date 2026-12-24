import 'dart:convert';
import 'package:http/http.dart' as http;
import '../persona.dart';
import 'arabic.dart';
import 'store.dart';
import 'tools.dart';

/// نتيجة خطوة واحدة من الموديل: يا إما كلام، يا إما طلب أداة، يا إما خطأ.
class AgentStep {
  final String? text;
  final ToolCall? call;
  final String? error;
  final int ms;
  const AgentStep({this.text, this.call, this.error, this.ms = 0});
}

/// حلقة الأدوات: النص بيروح للموديل مع قايمة الأدوات، والموديل بيرجع يا كلام
/// يا طلب أداة. التطبيق هو اللي بينفذ، وبعدين بيرجع النتيجة للموديل يقولها
/// بجملة. لو مفيش مفتاح، الدالة دي مش بتتنادى أصلاً.
class Agent {
  static const String endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';

  /// التعليمات بتتبني كل مرة عشان الموديل يعرف تاريخ النهارده ووقته؛
  /// من غير كده ما يقدرش يحسب "بكرة الساعة 6".
  static String get _system => '''
دلوقتي عند المستخدم: ${Ar.date(DateTime.now())} ${DateTime.now().year}،
والساعة ${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')} بالتوقيت المحلي بتاعه.
لو طلب تذكير أو منبه، استخدم أداة set_reminder فوراً وحدد when_iso بصيغة
YYYY-MM-DDTHH:MM:SS محسوبة من التاريخ والوقت اللي فوق. متقولش "هفكرك" من
غير ما تنادي الأداة، لأن كلامك لوحده مش بيعمل تذكير.
'''
      '''
${Persona.systemPrompt}
عندك أدوات محدودة، ودي الحقيقة الوحيدة عن إمكانياتك:
- open_app: يفتح تطبيق على الموبايل.
- search_notes و answer_from_notes: ملاحظات المستخدم اللي جوه التطبيق.
- find_file و open_file: مجلد واحد بس اللي المستخدم سمح بيه.
- set_reminder: تذكير بموعد.
لو الطلب محتاج حاجة مش في القايمة دي (تحكم في الكمبيوتر، مكالمات، رسايل،
فلوس، أو أي حاجة مش معلنة)، قول بصراحة إنك مش بتعملها من التطبيق ده.
لو الطلب ناقص تفصيلة مهمة (وقت التذكير، اسم الملف)، اسأل سؤال واحد قصير
ومتنفذش حاجة.
''';

  /// آخر موديل اتأكد إنه شغال. بيستخدمه باقي التطبيق بدل ما يخمّن.
  static String lastGoodModel = '';

  /// لو الموديل اللي المستخدم حاططه اتقال عليه 404، بنكتب اللي ردّ فعلاً
  /// مكانه في التخزين، عشان الإعدادات تعرض الحقيقة مش الرقم القديم.
  static void heal(String answered, String requested) {
    lastGoodModel = answered;
    if (answered.trim().isEmpty || answered.trim() == requested.trim()) return;
    Store.setSecret(Store.kModel, answered.trim());
  }

  /// بنسأل الـAPI نفسه عن الموديلات المتاحة للمفتاح ده بدل ما نفترض اسم.
  static Future<List<String>> listModels({required String apiKey}) async {
    try {
      final http.Response r = await http.get(
          Uri.parse('https://generativelanguage.googleapis.com/v1beta/models?pageSize=200'),
          headers: <String, String>{'x-goog-api-key': apiKey})
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return <String>[];
      final Map<String, dynamic> j =
          jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final List<dynamic>? models = j['models'] as List<dynamic>?;
      final List<String> out = <String>[];
      for (final dynamic m in models ?? <dynamic>[]) {
        if (m is! Map<String, dynamic>) continue;
        final List<dynamic>? methods =
            m['supportedGenerationMethods'] as List<dynamic>?;
        if (methods == null || !methods.contains('generateContent')) continue;
        final String name = (m['name'] ?? '').toString();
        if (name.isEmpty) continue;
        out.add(name.startsWith('models/') ? name.substring(7) : name);
      }
      return out;
    } catch (_) {
      return <String>[];
    }
  }

  static int _version(String id) {
    final RegExpMatch? m = RegExp(r'gemini-(\d+)(?:\.(\d+))?').firstMatch(id);
    if (m == null) return 0;
    return (int.tryParse(m.group(1)!) ?? 0) * 10 +
        (int.tryParse(m.group(2) ?? '0') ?? 0);
  }

  /// أحسن موديل نصي من اللي الـAPI قال إنه موجود: flash الأول، وأحدث إصدار.
  static String? pickBest(List<String> ids) {
    final List<String> chat = ids
        .where((String i) =>
            !i.contains('image') &&
            !i.contains('tts') &&
            !i.contains('live') &&
            !i.contains('transcribe') &&
            !i.contains('embedding') &&
            !i.contains('audio'))
        .toList();
    if (chat.isEmpty) return null;
    final List<String> flash =
        chat.where((String i) => i.contains('flash')).toList();
    final List<String> pool = flash.isEmpty ? chat : flash;
    pool.sort((String a, String b) => _version(b).compareTo(_version(a)));
    return pool.first;
  }

  /// سلسلة المحاولات: اللي المستخدم كتبه، وبعده اللي الـAPI قال إنه موجود.
  static Future<List<String>> modelChain(
      {required String apiKey, required String preferred}) async {
    final List<String> chain = <String>[];
    if (preferred.trim().isNotEmpty) chain.add(preferred.trim());
    if (lastGoodModel.isNotEmpty) chain.add(lastGoodModel);
    // الموديل اللي اتجرب فعلاً وردّ: 3.5-flash-lite هو بديل 2.5-flash الرسمي.
    chain.add('gemini-3.5-flash-lite');
    final List<String> ids = await listModels(apiKey: apiKey);
    final String? best = pickBest(ids);
    if (best != null) chain.add(best);
    for (final String fallback in const <String>[
      'gemini-3.6-flash',
      'gemini-3.8-flash',
      'gemini-flash-latest',
      'gemini-3.1-flash-lite',
    ]) {
      chain.add(fallback);
    }
    final List<String> uniq = <String>[];
    for (final String c in chain) {
      if (!uniq.contains(c)) uniq.add(c);
    }
    return uniq;
  }

  static String errorFor(int status) {
    if (status == 400) return 'الموديل مش فاهم الطلب (400). جرّب تصيغها تاني.';
    if (status == 401 || status == 403) {
      return 'المفتاح مرفوض ($status). راجع المفتاح في الإعدادات.';
    }
    if (status == 404) return 'الموديل مش موجود على حسابك (404).';
    if (status == 429) return 'حد الطلبات خلص (429). استنى شوية وجرب تاني.';
    if (status >= 500) return 'خدمة الموديل واقعة دلوقتي ($status).';
    return 'رد غريب من الموديل ($status) وأنا مش عارف السبب.';
  }

  static Future<AgentStep> plan({
    required String text,
    required String apiKey,
    required String model,
  }) async {
    final Stopwatch sw = Stopwatch()..start();
    final Map<String, dynamic> body = <String, dynamic>{
      'systemInstruction': <String, dynamic>{
        'parts': <Map<String, String>>[
          <String, String>{'text': _system}
        ]
      },
      'contents': <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'parts': <Map<String, dynamic>>[
            <String, String>{'text': text}
          ]
        }
      ],
      'tools': <Map<String, dynamic>>[
        <String, dynamic>{
          'functionDeclarations':
              JarvisTools.all.map((JarvisTool t) => t.toJson()).toList(),
        }
      ],
      'generationConfig': <String, dynamic>{'temperature': 0.3, 'maxOutputTokens': 300},
    };
    return _post(body: body, apiKey: apiKey, model: model, sw: sw);
  }

  /// بعد التنفيذ: بنبعت للموديل اللي طلبه + النتيجة الحقيقية، وهو بيصيغ الجملة.
  static Future<AgentStep> finish({
    required String text,
    required ToolCall call,
    required ToolOutcome outcome,
    required String apiKey,
    required String model,
  }) async {
    final Stopwatch sw = Stopwatch()..start();
    final Map<String, dynamic> body = <String, dynamic>{
      'systemInstruction': <String, dynamic>{
        'parts': <Map<String, String>>[
          <String, String>{'text': _system}
        ]
      },
      'contents': <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'parts': <Map<String, dynamic>>[
            <String, String>{'text': text}
          ]
        },
        <String, dynamic>{
          'role': 'model',
          'parts': <Map<String, dynamic>>[
            <String, dynamic>{
              'functionCall': <String, dynamic>{
                'name': call.name,
                'args': call.args,
              },
              if (call.signature.isNotEmpty) 'thoughtSignature': call.signature,
            }
          ]
        },
        <String, dynamic>{
          'role': 'user',
          'parts': <Map<String, dynamic>>[
            <String, dynamic>{
              'functionResponse': <String, dynamic>{
                'name': call.name,
                'response': outcome.toResponse(),
              }
            }
          ]
        },
      ],
      'generationConfig': <String, dynamic>{'temperature': 0.4, 'maxOutputTokens': 220},
    };
    return _post(body: body, apiKey: apiKey, model: model, sw: sw);
  }

  static Future<AgentStep> _post({
    required Map<String, dynamic> body,
    required String apiKey,
    required String model,
    required Stopwatch sw,
  }) async {
    final List<String> chain = await modelChain(apiKey: apiKey, preferred: model);
    http.Response? ok;
    int lastStatus = 0;
    String lastModel = model;
    for (final String id in chain) {
      try {
        final http.Response r = await http
            .post(Uri.parse('$endpoint/$id:generateContent'),
                headers: <String, String>{
                  'Content-Type': 'application/json',
                  'x-goog-api-key': apiKey,
                },
                body: jsonEncode(body))
            .timeout(const Duration(seconds: 18));
        if (r.statusCode == 200) {
          ok = r;
          heal(id, model);
          break;
        }
        lastStatus = r.statusCode;
        lastModel = id;
        // 404 = الموديل مش موجود، 429/5xx = مشغول أو وقع دلوقتي: نجرب اللي بعده.
        // 400/401/403 = مشكلة حقيقية في الطلب أو المفتاح: نوقف ونقول السبب.
        final bool retryable = r.statusCode == 404 ||
            r.statusCode == 429 ||
            r.statusCode >= 500;
        if (!retryable) {
          return AgentStep(error: errorFor(r.statusCode), ms: sw.elapsedMilliseconds);
        }
      } catch (e) {
        return AgentStep(
            error: 'مش قادر أوصل للموديل. اتأكد من النت.',
            ms: sw.elapsedMilliseconds);
      }
    }
    final http.Response? r = ok;
    if (r == null) {
      return AgentStep(
          error: 'جربت ${chain.length} موديل وكلهم مش موجودين على الحساب '
              '(آخر واحد $lastModel: $lastStatus).',
          ms: sw.elapsedMilliseconds);
    }
    {
      final Map<String, dynamic> j =
          jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final List<dynamic>? cands = j['candidates'] as List<dynamic>?;
      if (cands == null || cands.isEmpty) {
        return AgentStep(error: 'الموديل مردش بحاجة.', ms: sw.elapsedMilliseconds);
      }
      final Map<String, dynamic>? content =
          (cands.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?;
      final List<dynamic>? parts = content?['parts'] as List<dynamic>?;
      if (parts == null) {
        return AgentStep(error: 'الموديل مردش بحاجة.', ms: sw.elapsedMilliseconds);
      }
      final StringBuffer sb = StringBuffer();
      for (final dynamic p in parts) {
        if (p is! Map<String, dynamic>) continue;
        final dynamic fc = p['functionCall'];
        if (fc is Map<String, dynamic>) {
          final String name = (fc['name'] ?? '').toString();
          final Map<String, dynamic> args = (fc['args'] is Map)
              ? Map<String, dynamic>.from(fc['args'] as Map)
              : <String, dynamic>{};
          if (JarvisTools.byName(name) == null) {
            return AgentStep(
                error: 'الموديل طلب أداة مش موجودة ($name)، ومانفذتش حاجة.',
                ms: sw.elapsedMilliseconds);
          }
          final String sig = (p['thoughtSignature'] ?? '').toString();
          return AgentStep(
              call: ToolCall(name, args, signature: sig),
              ms: sw.elapsedMilliseconds);
        }
        if (p['text'] is String) sb.write(p['text'] as String);
      }
      final String text = sb.toString().trim();
      if (text.isEmpty) {
        return AgentStep(error: 'الموديل مردش بحاجة.', ms: sw.elapsedMilliseconds);
      }
      return AgentStep(text: text, ms: sw.elapsedMilliseconds);
    }
  }
}
