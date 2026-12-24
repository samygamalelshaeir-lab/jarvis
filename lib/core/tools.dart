import 'package:flutter/services.dart';
import 'arabic.dart';
import 'store.dart';

/// أداة واحدة بيعرضها التطبيق على الموديل. الموديل بيختار الأداة،
/// والتطبيق هو اللي بينفذها. مفيش أداة بتتنفذ من غير مراجعة هنا.
class JarvisTool {
  final String name;
  final String description;
  final Map<String, dynamic> properties;
  final List<String> required;
  const JarvisTool(this.name, this.description, this.properties, this.required);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'description': description,
        'parameters': <String, dynamic>{
          'type': 'OBJECT',
          'properties': properties,
          'required': required,
        },
      };
}

/// طلب أداة جاي من الموديل.
class ToolCall {
  final String name;
  final Map<String, dynamic> args;

  /// توقيع التفكير اللي بييجي مع طلب الأداة. Gemini 3 بيرفض الجولة اللي
  /// بعده لو التوقيع ده مش راجع معاه (400: missing thought_signature).
  final String signature;

  const ToolCall(this.name, this.args, {this.signature = ''});
  String get summary => '$name ${args.toString()}';
}

/// نتيجة التنفيذ. ok=false معناه فشل حقيقي، والكلام بيقول السبب للمستخدم.
class ToolOutcome {
  final bool ok;
  final String speak;
  final Map<String, dynamic> data;
  const ToolOutcome(this.ok, this.speak,
      {this.data = const <String, dynamic>{}});

  Map<String, dynamic> toResponse() => <String, dynamic>{
        'ok': ok,
        'message': speak,
        'data': data,
      };
}

/// الأدوات المعلنة. خمس أدوات بس، وكل واحدة بتتنفذ على الجهاز فعلاً.
/// اللي مش بيتنفذ بصدق مش معلن أصلاً.
class JarvisTools {
  static const MethodChannel _ch = MethodChannel('jarvis/native');

  static const String kOpenApp = 'open_app';
  static const String kSearchNotes = 'search_notes';
  static const String kAnswerNotes = 'answer_from_notes';
  static const String kFindFile = 'find_file';
  static const String kOpenFile = 'open_file';
  static const String kReminder = 'set_reminder';

  static const List<JarvisTool> all = <JarvisTool>[
    JarvisTool(
      kOpenApp,
      'يفتح تطبيق متسطّب على الموبايل باسمه. استخدمها لما المستخدم يقول افتح كذا.',
      <String, dynamic>{
        'app_name': <String, dynamic>{
          'type': 'STRING',
          'description': 'اسم التطبيق زي ما المستخدم قاله، عربي أو إنجليزي.'
        }
      },
      <String>['app_name'],
    ),
    JarvisTool(
      kSearchNotes,
      'يدوّر في ملاحظات المستخدم اللي جوه التطبيق ويرجع اللي فيه الكلمة.',
      <String, dynamic>{
        'query': <String, dynamic>{
          'type': 'STRING',
          'description': 'كلمة أو جملة قصيرة تدور عليها في الملاحظات.'
        }
      },
      <String>['query'],
    ),
    JarvisTool(
      kAnswerNotes,
      'يرجع نص ملاحظات المستخدم اللي ليها علاقة بالسؤال، عشان تجاوب منه من غير اختراع.',
      <String, dynamic>{
        'question': <String, dynamic>{
          'type': 'STRING',
          'description': 'السؤال اللي المستخدم سأله عن ملاحظاته.'
        }
      },
      <String>['question'],
    ),
    JarvisTool(
      kFindFile,
      'يدوّر على ملف بالاسم جوه المجلد الوحيد اللي المستخدم سمح بيه. '
          'مش بيشوف أي ملف تاني على الموبايل.',
      <String, dynamic>{
        'query': <String, dynamic>{
          'type': 'STRING',
          'description': 'جزء من اسم الملف.'
        }
      },
      <String>['query'],
    ),
    JarvisTool(
      kOpenFile,
      'يفتح ملف من المجلد المسموح بيه على الموبايل.',
      <String, dynamic>{
        'file_name': <String, dynamic>{
          'type': 'STRING',
          'description': 'اسم الملف اللي هيتفتح.'
        }
      },
      <String>['file_name'],
    ),
    JarvisTool(
      kReminder,
      'يحط فكّرني بموعد: نص التذكير + الوقت.',
      <String, dynamic>{
        'text': <String, dynamic>{
          'type': 'STRING',
          'description': 'نص التذكير بكلام المستخدم.'
        },
        'when_iso': <String, dynamic>{
          'type': 'STRING',
          'description': 'الوقت بصيغة ISO 8601 بالتوقيت المحلي، مثال 2026-12-24T18:30:00.'
        }
      },
      <String>['text', 'when_iso'],
    ),
  ];

  /// الأدوات اللي بتغيّر حاجة في الجهاز: دي اللي بتتأكد قبل التنفيذ.
  static bool changesState(String name) =>
      name == kOpenApp || name == kOpenFile || name == kReminder;

  static JarvisTool? byName(String n) {
    for (final JarvisTool t in all) {
      if (t.name == n) return t;
    }
    return null;
  }

  /// جملة عربية بكلام عادي بتقول للمستخدم هو على وشك يعمل إيه بالظبط.
  static String describe(String name, Map<String, dynamic> args) {
    String s(String k) => (args[k] ?? '').toString().trim();
    switch (name) {
      case kOpenApp:
        return 'هفتح تطبيق "${s('app_name')}" على الموبايل.';
      case kOpenFile:
        return 'هفتح الملف "${s('file_name')}".';
      case kReminder:
        final DateTime? d = DateTime.tryParse(s('when_iso'));
        final String when =
            d == null ? s('when_iso') : '${Ar.date(d)} الساعة ${Ar.clock(d)}';
        return 'هحط تذكير: "${s('text')}" — $when.';
      case kSearchNotes:
        return 'هدوّر في ملاحظاتك على "${s('query')}".';
      case kAnswerNotes:
        return 'هجاوب من ملاحظاتك.';
      case kFindFile:
        return 'هدوّر على ملف فيه "${s('query')}" في المجلد المسموح.';
      default:
        return 'هنفذ "$name".';
    }
  }

  static Future<ToolOutcome> run(ToolCall c) async {
    try {
      switch (c.name) {
        case kOpenApp:
          final String app = (c.args['app_name'] ?? '').toString().trim();
          if (app.isEmpty) {
            return const ToolOutcome(false, 'اسم التطبيق مش واضح.');
          }
          final bool? ok =
              await _ch.invokeMethod<bool>('openApp', <String, dynamic>{'name': app});
          if (ok != true) {
            return ToolOutcome(
                false, 'مش لاقي تطبيق اسمه "$app" على الجهاز، فمفتحتش حاجة.');
          }
          return ToolOutcome(true, 'فتحت $app.', data: <String, dynamic>{'app': app});

        case kSearchNotes:
          final String q = Ar.normalize((c.args['query'] ?? '').toString());
          if (q.isEmpty) return const ToolOutcome(false, 'مفيش كلمة أدور عليها.');
          final List<String> notes = await Store.notes();
          final List<String> hits = notes
              .where((String n) => Ar.normalize(n).contains(q))
              .take(5)
              .toList();
          if (hits.isEmpty) {
            return ToolOutcome(false, 'مفيش ملاحظة فيها "$q".',
                data: <String, dynamic>{'count': 0});
          }
          return ToolOutcome(
            true,
            'لقيت ${hits.length} ملاحظة. أولها: ${hits.first}',
            data: <String, dynamic>{'count': hits.length, 'notes': hits},
          );

        case kAnswerNotes:
          final String q = Ar.normalize((c.args['question'] ?? '').toString());
          final List<String> notes = await Store.notes();
          if (notes.isEmpty) {
            return const ToolOutcome(false, 'مفيش ملاحظات محفوظة أصلاً.');
          }
          final List<String> words = q
              .split(' ')
              .where((String w) => w.length > 2)
              .toList();
          final List<String> scored = notes.where((String n) {
            final String nn = Ar.normalize(n);
            return words.any((String w) => nn.contains(w));
          }).take(5).toList();
          final List<String> pick = scored.isEmpty ? notes.take(3).toList() : scored;
          return ToolOutcome(
            true,
            'عندك ${notes.length} ملاحظة، دي الأقرب للسؤال.',
            data: <String, dynamic>{'count': notes.length, 'notes': pick},
          );

        case kFindFile:
          final String q = (c.args['query'] ?? '').toString().trim();
          if (q.isEmpty) return const ToolOutcome(false, 'مفيش اسم ملف أدور عليه.');
          final List<dynamic>? res = await _ch
              .invokeMethod<List<dynamic>>('findFile', <String, dynamic>{'query': q});
          if (res == null || res.isEmpty) {
            final String folder = await Store.str(Store.kFolderName, '');
            if (folder.isEmpty) {
              return const ToolOutcome(
                  false,
                  'مفيش مجلد مسموح بيه. افتح الإعدادات واختار مجلد، وبعدها أقدر أدوّر فيه.');
            }
            return ToolOutcome(false, 'مفيش ملف فيه "$q" جوه "$folder".');
          }
          final List<String> names = res
              .map((dynamic e) => (e as Map<dynamic, dynamic>)['name'].toString())
              .toList();
          return ToolOutcome(true, 'لقيت ${names.length} ملف: ${names.take(3).join('، ')}',
              data: <String, dynamic>{'files': names});

        case kOpenFile:
          final String n = (c.args['file_name'] ?? '').toString().trim();
          if (n.isEmpty) return const ToolOutcome(false, 'اسم الملف مش واضح.');
          final bool? ok = await _ch
              .invokeMethod<bool>('openFile', <String, dynamic>{'name': n});
          if (ok != true) {
            return ToolOutcome(false, 'مش لاقي ملف "$n" في المجلد المسموح، فمفتحتش حاجة.');
          }
          return ToolOutcome(true, 'فتحت $n.', data: <String, dynamic>{'file': n});

        case kReminder:
          final String text = (c.args['text'] ?? '').toString().trim();
          final DateTime? at = DateTime.tryParse((c.args['when_iso'] ?? '').toString());
          if (text.isEmpty || at == null) {
            return const ToolOutcome(false, 'التذكير ناقص: محتاج نص ووقت واضحين.');
          }
          if (!at.isAfter(DateTime.now())) {
            return const ToolOutcome(false, 'الوقت ده عدّى. قول وقت جاي.');
          }
          final bool? ok = await _ch.invokeMethod<bool>('setReminder', <String, dynamic>{
            'text': text,
            'at': at.millisecondsSinceEpoch,
          });
          if (ok != true) {
            return const ToolOutcome(false,
                'النظام رفض التذكير. غالباً محتاج إذن الإشعارات — وافق عليه وجرب تاني.');
          }
          return ToolOutcome(true, 'حطيت التذكير: $text — ${Ar.clock(at)}.',
              data: <String, dynamic>{'at': at.toIso8601String()});

        default:
          return ToolOutcome(false, 'الأداة "${c.name}" مش موجودة في التطبيق.');
      }
    } catch (e) {
      return ToolOutcome(false, 'حصل خطأ وأنا بنفذ: $e');
    }
  }
}
