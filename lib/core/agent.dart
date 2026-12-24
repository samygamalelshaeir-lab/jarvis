import 'dart:convert';
import 'package:http/http.dart' as http;
import '../persona.dart';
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

  static const String _system = '''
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
              }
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
    try {
      final http.Response r = await http
          .post(Uri.parse('$endpoint/$model:generateContent'),
              headers: <String, String>{
                'Content-Type': 'application/json',
                'x-goog-api-key': apiKey,
              },
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 18));
      if (r.statusCode != 200) {
        return AgentStep(
            error: 'الموديل رفض الطلب (${r.statusCode}). اتأكد من المفتاح في الإعدادات.',
            ms: sw.elapsedMilliseconds);
      }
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
          return AgentStep(
              call: ToolCall(name, args), ms: sw.elapsedMilliseconds);
        }
        if (p['text'] is String) sb.write(p['text'] as String);
      }
      final String text = sb.toString().trim();
      if (text.isEmpty) {
        return AgentStep(error: 'الموديل مردش بحاجة.', ms: sw.elapsedMilliseconds);
      }
      return AgentStep(text: text, ms: sw.elapsedMilliseconds);
    } catch (e) {
      return AgentStep(
          error: 'مش قادر أوصل للموديل. اتأكد من النت.',
          ms: sw.elapsedMilliseconds);
    }
  }
}
