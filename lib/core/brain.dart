import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../persona.dart';
import 'agent.dart';

/// نتيجة رد العقل: النص + هل جه من الموديل فعلاً.
class BrainReply {
  final String text;
  final bool fromModel;
  final int ms;
  const BrainReply(this.text, this.fromModel, this.ms);
}

/// عقل الذكاء الاصطناعي. المفتاح بيتحط وقت التشغيل في secure storage،
/// مش في الريبو ولا في البيلد. الموديل قابل للتغيير من الإعدادات.
class Brain {
  static const String endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';

  /// أسئلة مفتوحة. لو مفيش مفتاح بيرجع null والتطبيق بيرد محلياً.

  /// سؤال عن صورة: بيبعت فريم واحد للموديل ويرجع الوصف.
  /// الموديل هو اللي بيجاوب، فالتطبيق بيقول ده صراحة للمستخدم.
  /// نفس سلسلة الموديلات بتاعة حلقة الأدوات: بنجرب اللي المستخدم كتبه،
  /// وبعده اللي الـAPI قال إنه موجود. 404 مش خطأ في المفتاح.
  static Future<http.Response?> _send(
    String suffix,
    Map<String, dynamic> body,
    String apiKey,
    String model, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final List<String> chain =
        await Agent.modelChain(apiKey: apiKey, preferred: model);
    for (final String id in chain) {
      try {
        final http.Response r = await http
            .post(Uri.parse('$endpoint/$id$suffix'),
                headers: <String, String>{
                  'Content-Type': 'application/json',
                  'x-goog-api-key': apiKey,
                },
                body: jsonEncode(body))
            .timeout(timeout);
        if (r.statusCode == 200) {
          Agent.lastGoodModel = id;
          return r;
        }
        if (r.statusCode != 404) return r;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static Future<BrainReply?> askAboutImage({
    required String question,
    required Uint8List jpeg,
    required String apiKey,
    required String model,
  }) async {
    final Stopwatch sw = Stopwatch()..start();
    final Uri uri = Uri.parse('$endpoint/$model:generateContent');
    final Map<String, dynamic> body = <String, dynamic>{
      'systemInstruction': <String, dynamic>{
        'parts': <Map<String, String>>[
          <String, String>{
            'text': '${Persona.systemPrompt}\n'
                'لو المستخدم باعت صورة، قول اللي فيها بجملة قصيرة. '
                'لو أكل أو فاكهة أو سناك: قول اسمه والسعرات التقريبية والكمية اللي بتفترضها، '
                'ولو مش متأكد من السعرات قول إنك مش متأكد وماتخترعش رقم. '
                'لو حاجة تانية: قول هي إيه وأهم تفصيلة عنها.'
          }
        ]
      },
      'contents': <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'parts': <Map<String, dynamic>>[
            <String, String>{'text': question},
            <String, dynamic>{
              'inline_data': <String, String>{
                'mime_type': 'image/jpeg',
                'data': base64Encode(jpeg),
              }
            }
          ]
        }
      ],
      'generationConfig': <String, dynamic>{'temperature': 0.4, 'maxOutputTokens': 200}
    };
    try {
      final http.Response? r = await _send(':generateContent', body, apiKey, model,
          timeout: const Duration(seconds: 20));
      if (r == null) {
        return BrainReply('مش قادر أوصل للموديل. اتأكد من النت.', false,
            sw.elapsedMilliseconds);
      }
      if (r.statusCode != 200) {
        return BrainReply(Agent.errorFor(r.statusCode), false, sw.elapsedMilliseconds);
      }
      final Map<String, dynamic> j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final List<dynamic>? c = j['candidates'] as List<dynamic>?;
      if (c == null || c.isEmpty) return BrainReply('مفيش رد على الصورة.', false, sw.elapsedMilliseconds);
      final Map<String, dynamic>? content =
          (c.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?;
      final List<dynamic>? parts = content?['parts'] as List<dynamic>?;
      final StringBuffer sb = StringBuffer();
      if (parts != null) {
        for (final dynamic p in parts) {
          if (p is Map<String, dynamic> && p['text'] is String) sb.write(p['text'] as String);
        }
      }
      final String text = sb.toString().trim();
      return BrainReply(text.isEmpty ? 'مفيش رد على الصورة.' : text, text.isNotEmpty,
          sw.elapsedMilliseconds);
    } catch (_) {
      return BrainReply('مش قادر أوصل للموديل. محتاج نت.', false, sw.elapsedMilliseconds);
    }
  }

  static Future<BrainReply?> ask({
    required String question,
    required String apiKey,
    required String model,
    String? extraContext,
  }) async {
    final Stopwatch sw = Stopwatch()..start();
    final Uri uri = Uri.parse('$endpoint/$model:generateContent');
    final Map<String, dynamic> body = <String, dynamic>{
      'systemInstruction': <String, dynamic>{
        'parts': <Map<String, String>>[
          <String, String>{'text': Persona.systemPrompt}
        ]
      },
      'contents': <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'parts': <Map<String, String>>[
            <String, String>{
              'text': (extraContext == null || extraContext.isEmpty)
                  ? question
                  : '$question\n\n(معلومات من التطبيق: $extraContext)'
            }
          ]
        }
      ],
      'generationConfig': <String, dynamic>{
        'temperature': 0.6,
        'maxOutputTokens': 220,
        'topP': 0.9,
      }
    };
    try {
      final http.Response? r = await _send(':generateContent', body, apiKey, model);
      if (r == null) {
        return BrainReply('مش قادر أوصل للموديل. اتأكد من النت.', false,
            sw.elapsedMilliseconds);
      }
      if (r.statusCode != 200) {
        return BrainReply(Agent.errorFor(r.statusCode), false, sw.elapsedMilliseconds);
      }
      final Map<String, dynamic> j =
          jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final List<dynamic>? cands = j['candidates'] as List<dynamic>?;
      if (cands == null || cands.isEmpty) {
        return BrainReply('الموديل مردش بحاجة.', false, sw.elapsedMilliseconds);
      }
      final Map<String, dynamic> c = cands.first as Map<String, dynamic>;
      final Map<String, dynamic>? content = c['content'] as Map<String, dynamic>?;
      final List<dynamic>? parts = content?['parts'] as List<dynamic>?;
      final StringBuffer sb = StringBuffer();
      if (parts != null) {
        for (final dynamic p in parts) {
          if (p is Map<String, dynamic> && p['text'] is String) {
            sb.write(p['text'] as String);
          }
        }
      }
      final String text = sb.toString().trim();
      if (text.isEmpty) {
        return BrainReply('الموديل مردش بحاجة.', false, sw.elapsedMilliseconds);
      }
      return BrainReply(text, true, sw.elapsedMilliseconds);
    } catch (e) {
      return BrainReply('مش قادر أوصل للموديل. اتأكد من النت.',
          false, sw.elapsedMilliseconds);
    }
  }
}
