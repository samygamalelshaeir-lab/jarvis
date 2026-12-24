import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../persona.dart';
import 'agent.dart';
import 'attach.dart';

/// نتيجة رد العقل: النص + هل جه من الموديل فعلاً.
class BrainReply {
  final String text;
  final bool fromModel;
  final int ms;
  const BrainReply(this.text, this.fromModel, this.ms);
}


/// صف واحد في كارت الصورة.
class VisionRow {
  final String label;
  final String value;
  const VisionRow(this.label, this.value);
}

/// نتيجة النظر في صورة: كارت منظم، مش فقرة كلام.
class VisionCard {
  final String kind; // food | thing | unknown
  final String name;
  final String verdict;
  final String calories;
  final String portion;
  final List<VisionRow> rows;
  final String line;
  final int ms;

  const VisionCard({
    required this.kind,
    required this.name,
    required this.verdict,
    required this.calories,
    required this.portion,
    required this.rows,
    required this.line,
    this.ms = 0,
  });

  bool get isFood => kind == 'food';
  bool get isUnknown => kind == 'unknown';
  bool get hasCalories => calories.trim().isNotEmpty;

  /// الجملة اللي تتقال بالصوت: قصيرة. التفاصيل على الشاشة.
  String get spoken {
    if (isUnknown) return 'مش شايفها واضحة. قرّبها مني شوية وأنا أقولك.';
    if (isFood) {
      final String v = verdict.trim().isEmpty ? '' : '${verdict.trim()}. ';
      final String c = hasCalories ? 'حوالي $calories.' : '';
      return '$name. $v$c'.trim();
    }
    return '$name. ${line.trim()}'.trim();
  }

  /// لو الرد اتقطع في النص (JSON ناقص)، بنستخرج اللي موجود بالحرف
  /// بدل ما نرميه كله. الصفوف اللي اتقطعت بتسقط، والباقي بيتعرض.
  static VisionCard fromLoose(String raw, int ms) {
    String pick(String k) {
      final RegExp re =
          RegExp('"' + k + '"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"');
      final RegExpMatch? m = re.firstMatch(raw);
      if (m == null) return '';
      return m
          .group(1)!
          .replaceAll(r'\"', '"')
          .replaceAll(r'\n', ' ')
          .trim();
    }

    final List<VisionRow> rows = <VisionRow>[];
    final RegExp rowRe = RegExp(
        '"label"\\s*:\\s*"([^"]*)"\\s*,\\s*"value"\\s*:\\s*"([^"]*)"');
    for (final RegExpMatch m in rowRe.allMatches(raw)) {
      if (m.group(1)!.trim().isEmpty) continue;
      rows.add(VisionRow(m.group(1)!.trim(), m.group(2)!.trim()));
      if (rows.length >= 5) break;
    }
    final String kind = pick('kind');
    return VisionCard(
      kind: kind.isEmpty ? 'thing' : kind,
      name: pick('name'),
      verdict: pick('verdict'),
      calories: pick('calories'),
      portion: pick('portion'),
      rows: rows,
      line: pick('line'),
      ms: ms,
    );
  }

  static VisionCard fromJson(Map<String, dynamic> j, int ms) {
    final List<VisionRow> rows = <VisionRow>[];
    final dynamic r = j['rows'];
    if (r is List) {
      for (final dynamic e in r) {
        if (e is Map && (e['label'] ?? '').toString().trim().isNotEmpty) {
          rows.add(VisionRow(
            e['label'].toString().trim(),
            (e['value'] ?? '').toString().trim(),
          ));
        }
        if (rows.length >= 5) break;
      }
    }
    return VisionCard(
      kind: (j['kind'] ?? 'thing').toString().trim().toLowerCase(),
      name: (j['name'] ?? '').toString().trim(),
      verdict: (j['verdict'] ?? '').toString().trim(),
      calories: (j['calories'] ?? '').toString().trim(),
      portion: (j['portion'] ?? '').toString().trim(),
      rows: rows,
      line: (j['line'] ?? '').toString().trim(),
      ms: ms,
    );
  }

  static const Map<String, dynamic> schema = <String, dynamic>{
    'type': 'OBJECT',
    'properties': <String, dynamic>{
      'kind': <String, dynamic>{
        'type': 'STRING',
        'enum': <String>['food', 'thing', 'unknown'],
      },
      'name': <String, dynamic>{'type': 'STRING'},
      'verdict': <String, dynamic>{'type': 'STRING'},
      'calories': <String, dynamic>{'type': 'STRING'},
      'portion': <String, dynamic>{'type': 'STRING'},
      'rows': <String, dynamic>{
        'type': 'ARRAY',
        'items': <String, dynamic>{
          'type': 'OBJECT',
          'properties': <String, dynamic>{
            'label': <String, dynamic>{'type': 'STRING'},
            'value': <String, dynamic>{'type': 'STRING'},
          },
          'required': <String>['label', 'value'],
        },
      },
      'line': <String, dynamic>{'type': 'STRING'},
    },
    'required': <String>['kind', 'name', 'verdict', 'calories', 'portion', 'rows', 'line'],
  };

  static const String instruction = """
بتشوف صورة من كاميرا الموبايل وترد بمعلومات منظمة عنها، بالعربي المصري وبس.
قواعد صارمة:
- لو مش واضح إيه اللي في الصورة، kind = unknown، وname = مش واضح، وكل الباقي فاضي. ماتخمنش.
- لو أكل أو شراب: kind = food، وverdict واحدة من: مفيد أو مش مفيد أو حسب الكمية.
  calories: رقم تقريبي بالسعرات للكمية اللي افترضتها، مكتوب زي 105 سعرة.
  portion: الكمية اللي افترضتها، زي موزة وسط حوالي 120 جرام.
  rows: من 3 لـ 5 صفوف مفيدة: أهم المكونات، فيتامينات أو معادن، أحسن وقت ياكلها، حاجة يخد باله منها.
- لو مش أكل: kind = thing، وverdict وcalories وportion فاضيين.
  rows: من 3 لـ 5 صفوف: هو إيه، بيستخدم في إيه، حاجة تستاهل تعرفها.
- line: سطر عملي واحد قصير.
- الأرقام تقديرية من صورة، فماتدعيش دقة. مفيش أرقام مخترعة.
""";
}

/// عقل الذكاء الاصطناعي. المفتاح بيتحط وقت التشغيل في secure storage،
/// مش في الريبو ولا في البيلد. الموديل قابل للتغيير من الإعدادات.
class Brain {
  static const String endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';

  /// آخر سبب فشل في الاتصال، للتشخيص. مش بيتعرض للمستخدم.
  static String lastSendError = '';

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
          Agent.heal(id, model);
          return r;
        }
        lastSendError = 'status ${r.statusCode} on $id: '
            '${utf8.decode(r.bodyBytes, allowMalformed: true)}';
        // 404 = الموديل مش موجود، 429/5xx = مشغول أو وقع: نجرب اللي بعده.
        // 400/401/403 = مشكلة حقيقية: نوقف ونرجّع الرد عشان السبب يتقال.
        final bool retryable = r.statusCode == 404 ||
            r.statusCode == 429 ||
            r.statusCode >= 500;
        if (!retryable) return r;
      } catch (e) {
        lastSendError = 'exc on $id: $e';
        return null;
      }
    }
    return null;
  }

  /// النظر في صورة: بيرجع كارت منظم. لو الموديل رفض الـschema بنجرب مرة
  /// تانية بطلب JSON نصي، ولو ده فشل كمان بنعرض اللي اتقال زي ما هو.
  static Future<VisionCard?> lookAtImage({
    required String question,
    required Uint8List jpeg,
    required String apiKey,
    required String model,
  }) async {
    final Stopwatch sw = Stopwatch()..start();
    Map<String, dynamic> body({required bool structured}) => <String, dynamic>{
          'systemInstruction': <String, dynamic>{
            'parts': <Map<String, String>>[
              <String, String>{
                'text': '${Persona.systemPrompt}\n${VisionCard.instruction}'
                    '${structured ? '' : '\nرد بـ JSON بس، من غير أي كلام حواليه.'}',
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
          'generationConfig': <String, dynamic>{
            'temperature': 0.3,
            'maxOutputTokens': 1200,
            if (structured) 'responseMimeType': 'application/json',
            if (structured) 'responseSchema': VisionCard.schema,
          }
        };

    Future<String?> call(bool structured) async {
      try {
        final http.Response? r = await _send(
            ':generateContent', body(structured: structured), apiKey, model,
            timeout: const Duration(seconds: 25));
        if (r == null || r.statusCode != 200) return null;
        final Map<String, dynamic> j =
            jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        final List<dynamic>? c = j['candidates'] as List<dynamic>?;
        if (c == null || c.isEmpty) return null;
        final Map<String, dynamic>? content =
            (c.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?;
        final List<dynamic>? parts = content?['parts'] as List<dynamic>?;
        final StringBuffer sb = StringBuffer();
        if (parts != null) {
          for (final dynamic p in parts) {
            if (p is Map<String, dynamic> && p['text'] is String) {
              sb.write(p['text'] as String);
            }
          }
        }
        final String t = sb.toString().trim();
        return t.isEmpty ? null : t;
      } catch (_) {
        return null;
      }
    }

    String? raw = await call(true);
    if (raw == null) raw = await call(false);
    if (raw == null) {
      return VisionCard(
        kind: 'unknown',
        name: 'مش واضح',
        verdict: '',
        calories: '',
        portion: '',
        rows: const <VisionRow>[],
        line: 'مش قادر أوصل. اتأكد من النت وجرب تاني.',
        ms: sw.elapsedMilliseconds,
      );
    }
    final int ms = sw.elapsedMilliseconds;
    String json = raw;
    if (json.contains('{')) {
      final int a = json.indexOf('{');
      final int b = json.lastIndexOf('}');
      if (b > a) json = json.substring(a, b + 1);
    }
    try {
      final Map<String, dynamic> j = jsonDecode(json) as Map<String, dynamic>;
      return VisionCard.fromJson(j, ms);
    } catch (_) {
      final VisionCard loose = VisionCard.fromLoose(raw, ms);
      if (loose.name.trim().isNotEmpty) return loose;
      return VisionCard(
        kind: 'thing',
        name: 'اللي في الصورة',
        verdict: '',
        calories: '',
        portion: '',
        rows: const <VisionRow>[],
        line: raw.length > 240 ? raw.substring(0, 240) : raw,
        ms: ms,
      );
    }
  }

  /// سؤال عن ملفات: صورة أو PDF أو تسجيل أو فيديو، كلهم inline في نفس الطلب.
  /// الملفات بتتبعت هنا بس، يعني لما المستخدم يبعت بنفسه.
  static Future<BrainReply?> askWithFiles({
    required String question,
    required List<Attachment> files,
    required String apiKey,
    required String model,
  }) async {
    final Stopwatch sw = Stopwatch()..start();
    final List<Map<String, dynamic>> parts = <Map<String, dynamic>>[
      <String, String>{'text': question},
    ];
    for (final Attachment a in files) {
      try {
        final Uint8List bytes = File(a.path).readAsBytesSync();
        parts.add(<String, dynamic>{
          'inline_data': <String, String>{
            'mime_type': a.mime.isEmpty ? 'application/octet-stream' : a.mime,
            'data': base64Encode(bytes),
          }
        });
      } catch (_) {
        return BrainReply('مش قادر أقرا الملف «${a.name}» من التليفون.', false,
            sw.elapsedMilliseconds);
      }
    }
    final Map<String, dynamic> body = <String, dynamic>{
      'systemInstruction': <String, dynamic>{
        'parts': <Map<String, String>>[
          <String, String>{
            'text': '${Persona.systemPrompt}\n'
                'المستخدم بعتلك ملف (أو أكتر) مع سؤاله. اقرا الملف وجاوب على سؤاله '
                'بالعربي المصري في جمل قصيرة ومفيدة. لو الملف مش مقروء أو مش واضح، '
                'قول كده بصراحة وما تخترعش محتوى. لو طلب تلخيص، لخّص في نقاط قصيرة.',
          }
        ]
      },
      'contents': <Map<String, dynamic>>[
        <String, dynamic>{'role': 'user', 'parts': parts}
      ],
      'generationConfig': <String, dynamic>{'temperature': 0.3, 'maxOutputTokens': 900},
    };
    try {
      final http.Response? r = await _send(':generateContent', body, apiKey, model,
          timeout: const Duration(seconds: 60));
      if (r == null) {
        return BrainReply('مش قادر أوصل. اتأكد من النت.', false, sw.elapsedMilliseconds);
      }
      if (r.statusCode != 200) {
        return BrainReply(Agent.errorFor(r.statusCode), false, sw.elapsedMilliseconds);
      }
      final Map<String, dynamic> j =
          jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final List<dynamic>? c = j['candidates'] as List<dynamic>?;
      if (c == null || c.isEmpty) {
        return BrainReply('مفيش رد على الملف.', false, sw.elapsedMilliseconds);
      }
      final Map<String, dynamic>? content =
          (c.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?;
      final List<dynamic>? ps = content?['parts'] as List<dynamic>?;
      final StringBuffer sb = StringBuffer();
      if (ps != null) {
        for (final dynamic p in ps) {
          if (p is Map<String, dynamic> && p['text'] is String) {
            sb.write(p['text'] as String);
          }
        }
      }
      final String t = sb.toString().trim();
      return BrainReply(t.isEmpty ? 'مفيش رد على الملف.' : t, t.isNotEmpty,
          sw.elapsedMilliseconds);
    } catch (_) {
      return BrainReply('مش قادر أوصل. جرّب تاني.', false, sw.elapsedMilliseconds);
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
