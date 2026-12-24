import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' hide Actions;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../persona.dart';
import 'actions.dart';
import 'agent.dart';
import 'tools.dart';
import 'arabic.dart';
import 'attach.dart';
import 'brain.dart';
import 'faceprint.dart';
import 'hand.dart';
import 'intent.dart';
import 'latency.dart';
import 'store.dart';
import 'voiceprint.dart';

enum Phase { boot, idle, verifying, listening, thinking, speaking, error }

/// حالة المساعد: idle -> (كلمة التنبيه) -> verifying -> listening -> thinking -> speaking
class Assistant extends ChangeNotifier with WidgetsBindingObserver {
  Phase phase = Phase.idle;
  String statusAr = 'جاهز';
  String heard = '';
  String reply = '';
  String? pendingQuestion;
  IntentResult? pendingIntent;
  ToolCall? pendingTool;
  String pendingActionText = '';
  bool awaitingConfirm = false;
  bool voiceprintEnrolled = false;
  bool brainReady = false;
  double micLevel = 0;
  Uint8List? lastFrame;

  /// كارت آخر صورة اتبصت عليها. بيتعرض على الشاشة وبيتمسح مع أول سؤال جديد.
  VisionCard? visionCard;

  /// ملفات اختارها ولسه ما بعتهاش. بتفضل على التليفون لحد ما يبعت.
  final List<Attachment> attachments = <Attachment>[];

  /// آخر سبب رفض لملف، بيتعرض في الشريط.
  String attachNote = '';
  FaceDetection? faceBox;
  bool faceRecognized = false;
  Timer? _faceTimer;
  bool _greetedThisSession = false;
  HandFrame? hand;
  StreamSubscription<HandFrame>? _handSub;
  double handFps = 0;
  bool _disposed = false;
  bool offline = false;
  /// مفيش صوت عربي على الجهاز: الرد بيتكتب على الشاشة بس، وبنقول ده صريح.
  bool ttsMissing = false;
  int _sttErrors = 0;
  /// الأصوات العربية اللي المحرك بيعرضها على الجهاز ده.
  List<Map<String, String>> arabicVoices = <Map<String, String>>[];
  String activeVoiceName = '';
  Timer? _netTimer;
  final List<String> log = <String>[];

  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _sttReady = false;
  bool _busy = false;
  String _lastPartial = '';
  bool _wakeMatched = false;
  final Stopwatch _turn = Stopwatch();
  final Stopwatch _speechClock = Stopwatch();
  Timer? _idleTimer;

  Future<void> init() async {
    phase = Phase.boot;
    notifyListeners();
    try {
      final dynamic av = await _tts.isLanguageAvailable('ar-EG');
      ttsMissing = !(av == true || av == 1);
      await _tts.setLanguage('ar-EG');
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {
      ttsMissing = true;
    }
    try {
      _sttReady = await _stt.initialize(
        onError: (dynamic e) {
          _note('stt error: ${e.errorMsg}');
          _sttErrors++;
          if (_sttErrors == 3) {
            statusAr = 'الميكروفون مش راضي يشتغل. لو «الاستماع في الخلفية» شغال، اقفله من الإعدادات وجرب تاني.';
            reply = statusAr;
            notifyListeners();
          }
          _rearmIdle();
        },
        onStatus: (String s) {
          if (s == 'done' || s == 'notListening') {
            if (phase == Phase.listening) {
              _finishListening();
            } else {
              _rearmIdle();
            }
          }
        },
      );
    } catch (e) {
      _sttReady = false;
    }
    await loadVoices();
    await _migrateVoiceOnce();
    await applyVoiceSettings();
    voiceprintEnrolled = await Store.hasVoiceprint();
    brainReady = await Store.hasBrain();
    phase = Phase.idle;
    statusAr = _sttReady ? 'قول "${Persona.wakePhrases.first}"' : 'الميكروفون مش متاح';
    notifyListeners();
    if (_sttReady) _startIdleListening();
    WidgetsBinding.instance.addObserver(this);
    await startFaceWatch();
    await startHandWatch();
    await _checkNetwork();
    // فحص النت كل دقيقة ونص بدل كل ٣٠ ثانية: كل فحص بيفتح راديو الشبكة.
    _netTimer = Timer.periodic(const Duration(seconds: 90), (Timer _) {
      if (_busy || phase != Phase.idle) return;
      _checkNetwork();
    });
  }

  /// بنسأل المحرك نفسه عن الأصوات العربية المتسطبة، مش بنفترض.
  Future<void> loadVoices() async {
    try {
      final List<dynamic>? raw =
          await _cam.invokeMethod<List<dynamic>>('listVoices');
      final List<Map<String, String>> out = <Map<String, String>>[];
      for (final dynamic v in raw ?? <dynamic>[]) {
        if (v is Map) {
          final String name = (v['name'] ?? '').toString();
          final String locale = (v['locale'] ?? '').toString();
          final String gender = (v['gender'] ?? '').toString();
          if (name.isNotEmpty && locale.startsWith('ar')) {
            out.add(<String, String>{
              'name': name,
              'locale': locale,
              'gender': gender,
            });
          }
        }
      }
      arabicVoices = out;
      notifyListeners();
    } catch (_) {
      arabicVoices = <Map<String, String>>[];
    }
  }

  static const List<String> _femaleHints = <String>[
    'female', 'f00', 'smtf', 'sana', 'laila', 'layla', 'hala', 'salma',
    'maryam', 'nour', 'nora', 'sara', 'amina', 'zariyah', 'hoda', 'soha',
    'zeina', 'yasmin', 'rana',
  ];
  static const List<String> _maleHints = <String>[
    'male', 'm00', 'smtm', 'shakir', 'hamed', 'naayf', 'omar', 'ali',
    'khaled', 'youssef', 'maged',
  ];

  /// اختيار الصوت بالاسم مش بالترتيب: بنطابق الاسم/الخصائص اللي المحرك بيقولها.
  Map<String, String>? pickVoice(String gender, {String name = ''}) {
    if (arabicVoices.isEmpty) return null;
    if (name.isNotEmpty) {
      for (final Map<String, String> v in arabicVoices) {
        if (v['name'] == name) return v;
      }
    }
    final bool wantFemale = gender != 'male';
    for (final Map<String, String> v in arabicVoices) {
      final String g = (v['gender'] ?? '').toLowerCase();
      if (wantFemale && g == 'female') return v;
      if (!wantFemale && g == 'male') return v;
    }
    for (final Map<String, String> v in arabicVoices) {
      final String n = (v['name'] ?? '').toLowerCase();
      final bool fem = _femaleHints.any(n.contains);
      final bool masc = _maleHints.any(n.contains);
      if (wantFemale && fem && !masc) return v;
      if (!wantFemale && masc && !fem) return v;
    }
    return null;
  }

  /// بيطبّق الصوت والسرعة والنبرة المحفوظين. لو مفيش صوت مطابق بيسيب الافتراضي.
  /// مرة واحدة: الافتراضي القديم كان ذكر واتخزن على الجهاز، فبقى ذكر
  /// حتى بعد ما الافتراضي اتغيّر. سامي طلب صوت أنثى، فبنصلّحه مرة واحدة
  /// وبعدها اختياره في الإعدادات هو اللي بيمشي.
  Future<void> _migrateVoiceOnce() async {
    try {
      if (await Store.flag('voice_female_fix_118', false)) return;
      final String gender = await Store.str(Store.kVoiceGender, 'female');
      final String name = await Store.str(Store.kVoiceName, '');
      if (gender == 'male' && name.trim().isEmpty) {
        await Store.setStr(Store.kVoiceGender, 'female');
      }
      await Store.setFlag('voice_female_fix_118', true);
    } catch (_) {}
  }

  Future<void> applyVoiceSettings() async {
    final String gender = await Store.str(Store.kVoiceGender, 'female');
    final String name = await Store.str(Store.kVoiceName, '');
    final double rate = await Store.dbl(Store.kRate, 0.5);
    final double pitch = await Store.dbl(Store.kPitch, 1.0);
    try {
      await _tts.setSpeechRate(rate);
      await _tts.setPitch(pitch);
      final Map<String, String>? v = pickVoice(gender, name: name);
      if (v != null) {
        await _tts.setVoice(<String, String>{
          'name': v['name'] ?? '',
          'locale': v['locale'] ?? 'ar-EG',
        });
        activeVoiceName = v['name'] ?? '';
      } else {
        await _tts.setLanguage('ar-EG');
        activeVoiceName = '';
      }
    } catch (_) {}
    notifyListeners();
  }

  /// تجربة صوت قبل ما يختاره.
  Future<void> previewVoice(String name, String locale) async {
    try {
      final String gender = await Store.str(Store.kVoiceGender, 'female');
      final double rate = await Store.dbl(Store.kRate, 0.5);
      final double pitch = await Store.dbl(Store.kPitch, 1.0);
      await _tts.setSpeechRate(rate);
      await _tts.setPitch(pitch);
      await _tts.setVoice(<String, String>{'name': name, 'locale': locale});
      await _tts.speak('أهلاً يا سامي، أنا جارفيس. الصوت ده شكله إيه؟');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await applyVoiceSettings();
      if (gender.isEmpty) return;
    } catch (_) {}
  }

  /// فحص النت: لو مفيش نت، التعرف على الكلام محتاج حزمة عربي على الجهاز.
  Future<void> _checkNetwork() async {
    bool ok = false;
    try {
      final http.Response r = await http
          .head(Uri.parse('https://clients3.google.com/generate_204'))
          .timeout(const Duration(seconds: 3));
      ok = r.statusCode < 500;
    } catch (_) {
      ok = false;
    }
    if (_disposed) return;
    final bool nowOffline = !ok;
    if (nowOffline != offline) {
      offline = nowOffline;
      if (offline) {
        statusAr = 'مفيش نت. لو الكلام مش شغال، نزّل حزمة العربي من إعدادات الكلام.';
      }
      notifyListeners();
    }
  }

  /// التشغيل التلقائي مع التليفون: خدمة أمامية + إشعار ظاهر دايمًا.
  Future<bool> autostartEnabled() async {
    try {
      return await _cam.invokeMethod<bool>('autostartEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setAutostart(bool on) async {
    try {
      await _cam.invokeMethod<bool>('setAutostart', <String, dynamic>{'on': on});
    } catch (_) {}
  }

  Future<bool> batteryExempt() async {
    try {
      return await _cam.invokeMethod<bool>('batteryExempt') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestBatteryExempt() async {
    try {
      await _cam.invokeMethod<bool>('requestBatteryExempt');
    } catch (_) {}
  }

  /// بيرجع اسم الشركة المصنّعة عشان نقول للمستخدم يعمل إيه بالظبط.
  Future<String> openAutostartSettings() async {
    try {
      return await _cam.invokeMethod<String>('openAutostartSettings') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// فتح إعدادات الصوت في النظام عشان ينزّل صوت عربي (لو مفيش صوت).
  Future<void> openTtsSettings() async {
    try {
      await _cam.invokeMethod<bool>('openTtsSettings');
    } catch (_) {}
  }

  /// فتح إعدادات الكلام في أندرويد عشان ينزّل حزمة العربي الأوفلاين.
  Future<void> openSpeechSettings() async {
    try {
      await _cam.invokeMethod<bool>('openSpeechSettings');
    } catch (_) {}
  }

  void _note(String s) {
    log.insert(0, '${DateTime.now().toIso8601String().substring(11, 19)} $s');
    if (log.length > 120) log.removeLast();
  }

  /// المستمع بيقف لوحده بعد مهلة أو بعد خطأ. من غير إعادة التسليح دي التطبيق
  /// بيفضل ساكت خالص لحد ما يتقفل ويتفتح — وده بالظبط شكل "مش بيرد".
  void _rearmIdle() {
    if (_disposed || _busy) return;
    if (phase != Phase.idle) return;
    // لو المستمع فشل كذا مرة ورا بعض، يبقى في حاجة واخدة الميكروفون
    // (زي الاستماع في الخلفية). بنقولها للمستخدم بدل ما نلف في حلقة صامتة.
    final int waitMs = _sttErrors >= 3 ? 3000 : 500;
    Future<void>.delayed(Duration(milliseconds: waitMs), () {
      if (_disposed || _busy || phase != Phase.idle) return;
      _startIdleListening();
    });
  }

  Future<void> _pauseBgLoop() async {
    try {
      await _cam.invokeMethod<bool>('pauseBgLoop');
    } catch (_) {}
  }

  Future<void> _resumeBgLoop() async {
    try {
      await _cam.invokeMethod<bool>('resumeBgLoop');
    } catch (_) {}
  }

  /// زرار الميكروفون: المستخدم بيبص للتطبيق وبيكلمه، فمفيش داعي لكلمة التنبيه.
  Future<void> armCommand() async {
    visionCard = null;
    if (_busy) return;
    if (!_sttReady) {
      statusAr = 'الميكروفون مش متاح — اسمح للميكروفون من إعدادات النظام.';
      reply = statusAr;
      notifyListeners();
      return;
    }
    _busy = true;
    _turn
      ..reset()
      ..start();
    phase = Phase.verifying;
    statusAr = 'بصمات صوتك...';
    notifyListeners();
    final bool gate = await Store.flag(Store.kVoiceGate, true);
    if (gate && voiceprintEnrolled) {
      final bool ok = await _verifyVoice();
      if (!ok) {
        _busy = false;
        phase = Phase.idle;
        statusAr = Persona.voiceRejected;
        reply = Persona.voiceRejected;
        notifyListeners();
        await _speak(Persona.voiceRejected);
        _startIdleListening();
        return;
      }
    }
    phase = Phase.listening;
    statusAr = 'سامعك — اتكلم';
    notifyListeners();
    _listenCommand();
  }

  Future<void> _startIdleListening() async {
    if (!_sttReady || _busy) return;
    _wakeMatched = false;
    _lastPartial = '';
    try {
      await _stt.listen(
        onResult: _onIdleResult,
        localeId: 'ar_EG',
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          onDevice: false,
        ),
      );
      statusAr = 'سامع... قول "${Persona.wakePhrases.first}"';
      phase = Phase.idle;
      notifyListeners();
    } catch (e) {
      _note('listen fail $e');
    }
  }

  void _onIdleResult(SpeechRecognitionResult r) {
    final String text = Ar.normalize(Ar.digitsToLatin(r.recognizedWords));
    if (text.isEmpty) return;
    if (text != _lastPartial) {
      _lastPartial = text;
      micLevel = (r.hasConfidenceRating ? r.confidence : 0.5).clamp(0.0, 1.0);
    }
    final bool hit = Persona.wakePhrases
        .any((String w) => text.contains(Ar.normalize(w)));
    if (hit && !_wakeMatched && !_busy) {
      _wakeMatched = true;
      _speechClock
        ..reset()
        ..start();
      _onWake(text);
    }
    _sttErrors = 0;
    if (r.finalResult && !_wakeMatched) {
      // مفيش كلمة تنبيه: نرجع نسمع
      _startIdleListening();
    }
  }

  Future<void> _onWake(String text) async {
    _busy = true;
    _turn
      ..reset()
      ..start();
    phase = Phase.verifying;
    statusAr = 'بصمات صوتك...';
    notifyListeners();
    LatencyLog.i.add(Stage.wake, 0); // بيتحسب من partial timestamp لو متاح

    // تحقق بصمة الصوت (لو متسجلة ومفعّلة)
    final bool gate = await Store.flag(Store.kVoiceGate, true);
    if (gate && voiceprintEnrolled) {
      final Stopwatch sw = Stopwatch()..start();
      final bool ok = await _verifyVoice();
      LatencyLog.i.add(Stage.verify, sw.elapsedMilliseconds);
      if (!ok) {
        _busy = false;
        phase = Phase.idle;
        statusAr = Persona.voiceRejected;
        reply = Persona.voiceRejected;
        notifyListeners();
        await _speak(Persona.voiceRejected);
        _startIdleListening();
        return;
      }
    }

    // نسمع الأمر
    phase = Phase.listening;
    statusAr = 'اتفضل يا سامي';
    notifyListeners();
    await _speak(Persona.greeting);
    _listenCommand();
  }

  Future<bool> _verifyVoice() async {
    try {
      final Int16List pcm = await VoiceCapture.record(const Duration(milliseconds: 1600));
      if (pcm.isEmpty) return true; // مفيش صوت: مانرفضش بسبب عطل تقني
      final List<double> emb = Voiceprint.embed(pcm);
      final List<double>? stored = await Store.voiceprint();
      if (stored == null) return true;
      final double sim = Voiceprint.cosine(emb, stored);
      _note('voiceprint similarity ${sim.toStringAsFixed(3)}');
      final double thr = await Store.dbl(Store.kThreshold, 0.80);
      return sim >= thr;
    } catch (e) {
      _note('verify fail $e');
      return true;
    }
  }

  void _listenCommand() {
    _lastPartial = '';
    try {
      _stt.listen(
        onResult: _onCommandResult,
        localeId: 'ar_EG',
        listenFor: const Duration(seconds: 15),
        pauseFor: const Duration(seconds: 3),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
        ),
      );
    } catch (e) {
      _note('cmd listen fail $e');
    }
  }

  void _onCommandResult(SpeechRecognitionResult r) {
    if (r.recognizedWords.isNotEmpty) {
      heard = r.recognizedWords;
      micLevel = (r.hasConfidenceRating ? r.confidence : 0.5).clamp(0.0, 1.0);
      notifyListeners();
    }
    if (r.finalResult) {
      _finishListening();
    }
  }

  Future<void> _finishListening() async {
    if (phase != Phase.listening) return;
    phase = Phase.thinking;
    statusAr = 'بفكر...';
    notifyListeners();
    LatencyLog.i.add(Stage.stt, _turn.elapsedMilliseconds);
    await handleText(heard, spoken: true);
  }

  /// كل النص بيعدي من هنا — سواء جه من الميكروفون أو من الكتابة.
  Future<void> handleText(String text, {bool spoken = false}) async {
    visionCard = null;
    if (attachments.isNotEmpty) {
      final bool handled = await _sendAttachments(text);
      if (handled) return;
    }
    final String t = text.trim();
    if (t.isEmpty) {
      _busy = false;
      phase = Phase.idle;
      statusAr = 'مسمعتش حاجة';
      notifyListeners();
      _startIdleListening();
      return;
    }
    final Stopwatch sw = Stopwatch()..start();
    // لو سألناه اسمه: أول كلمة قصيرة بعد السؤال هي الاسم.
    final bool askedName = (await Store.str(Store.kPendingName, '')) == '1';
    if (askedName && t.split(' ').length <= 3) {
      await Store.setStr(Store.kOwnerName, t.trim());
      await Store.setStr(Store.kPendingName, '');
      final String say = 'أهلاً يا ${t.trim()}';
      reply = say;
      statusAr = say;
      phase = Phase.speaking;
      notifyListeners();
      await _speak(say);
      _busy = false;
      phase = Phase.idle;
      notifyListeners();
      _startIdleListening();
      return;
    }
    final IntentResult r = IntentParser.parse(t);
    if (r.kind == IntentKind.repeat) {
      final String last = reply.trim();
      final String say = last.isEmpty ? 'مفيش حاجة قلتها قبل كده.' : last;
      reply = say;
      statusAr = say;
      phase = Phase.speaking;
      notifyListeners();
      await _speak(say);
      _busy = false;
      phase = Phase.idle;
      notifyListeners();
      _startIdleListening();
      return;
    }
    LatencyLog.i.add(Stage.intent, sw.elapsedMilliseconds);
    _note('heard="$t" intent=${r.kind.name} conf=${r.confidence}');

    // 0) الأمر مش محلي أو مش واضح: بيتبعت للموديل مع الأدوات المعلنة.
    //    الموديل بيختار أداة، والتطبيق هو اللي بينفذ — وبعد تأكيد لو بتغيّر حاجة.
    if (r.kind == IntentKind.unknown || r.confidence < IntentParser.minConfidence) {
      final bool handled = await planWithAgent(t, unknown: r.kind == IntentKind.unknown);
      if (handled) return;
    }

    // 1) مش واثق => سؤال واحد بدل التنفيذ
    if (r.confidence < IntentParser.minConfidence) {
      await _askFor(r.clarification ?? Persona.askAgain, t);
      return;
    }

    // 2) أمر حساس => تأكيد بالنص اللي سمعته
    final bool needConfirm = r.isDestructive &&
        r.confidence < 0.95 &&
        await Store.flag(Store.kConfirm, true);
    if (needConfirm) {
      pendingIntent = r;
      awaitingConfirm = true;
      phase = Phase.listening;
      statusAr = 'قلت: "$t" — أنفذ؟';
      notifyListeners();
      await _speak('قلت $t. أنفذ؟');
      return;
    }
    await execute(r, t);
  }

  Future<void> _askFor(String question, String heardText) async {
    reply = question;
    statusAr = question;
    pendingQuestion = question;
    phase = Phase.speaking;
    notifyListeners();
    await _speak(question);
    _busy = false;
    phase = Phase.idle;
    notifyListeners();
    _startIdleListening();
  }

  Future<void> confirmYes() async {
    final ToolCall? tc = pendingTool;
    final IntentResult? r = pendingIntent;
    awaitingConfirm = false;
    pendingTool = null;
    pendingIntent = null;
    pendingActionText = '';
    if (tc != null) {
      await runTool(tc, heard);
      return;
    }
    if (r == null) return;
    await execute(r, heard);
  }

  /// الموديل بيختار أداة من القايمة، والتطبيق بينفذها. لو الأداة بتغيّر حاجة
  /// في الجهاز بنوقف ونعرض عليه بالعربي هو هيعمل إيه، ونستنى تأكيده.
  Future<bool> planWithAgent(String text, {bool unknown = false}) async {
    final String? key = await Store.secret(Store.kGeminiKey);
    if (key == null || key.trim().isEmpty) {
      // من غير مفتاح: لو الأمر مش من الأوامر المحلية، بنقول الحقيقة بالعربي
      // بدل ما نقول "مش فهمت" ونسيبه يفتكر إن التطبيق باظ.
      if (unknown) {
        const String msg = 'محتاج المفتاح مرة واحدة وأنا أرد على أي حاجة.';
        reply = msg;
        statusAr = msg;
        phase = Phase.speaking;
        notifyListeners();
        await _speak(msg);
        _busy = false;
        phase = Phase.idle;
        notifyListeners();
        _startIdleListening();
        return true;
      }
      return false;
    }
    phase = Phase.thinking;
    statusAr = 'بفكر...';
    notifyListeners();
    final AgentStep step =
        await Agent.plan(text: text, apiKey: key, model: await Store.model());
    LatencyLog.i.add(Stage.brain, step.ms);
    if (step.error != null) {
      _note('agent error: ${step.error}');
      final String msg = step.error!;
      reply = msg;
      statusAr = msg;
      phase = Phase.speaking;
      notifyListeners();
      await _speak(msg);
      _busy = false;
      phase = Phase.idle;
      notifyListeners();
      _startIdleListening();
      return true;
    }
    final ToolCall? call = step.call;
    if (call != null) {
      final String desc = JarvisTools.describe(call.name, call.args);
      _note('agent tool: ${call.summary}');
      if (JarvisTools.changesState(call.name)) {
        pendingTool = call;
        pendingActionText = desc;
        awaitingConfirm = true;
        reply = desc;
        statusAr = desc;
        phase = Phase.listening;
        notifyListeners();
        await _speak('$desc أنفذ؟');
        return true;
      }
      await runTool(call, text);
      return true;
    }
    final String? answer = step.text;
    if (answer == null) return false;
    reply = answer;
    statusAr = answer;
    phase = Phase.speaking;
    notifyListeners();
    await _speak(answer);
    _busy = false;
    phase = Phase.idle;
    notifyListeners();
    _startIdleListening();
    return true;
  }

  /// تنفيذ أداة واحدة. النتيجة الحقيقية بترجع للموديل يصيغ الجملة،
  /// والفشل بيفضل فشل — مفيش نجاح صامت.
  Future<void> runTool(ToolCall call, String text) async {
    phase = Phase.thinking;
    statusAr = 'بنفذ...';
    notifyListeners();
    final ToolOutcome out = await JarvisTools.run(call);
    _note('tool ${call.name} ok=${out.ok} :: ${out.speak}');
    String answer = out.speak;
    final String? key = await Store.secret(Store.kGeminiKey);
    if (key != null && key.trim().isNotEmpty) {
      final AgentStep step = await Agent.finish(
          text: text,
          call: call,
          outcome: out,
          apiKey: key,
          model: await Store.model());
      if (step.text != null) answer = step.text!;
    }
    reply = answer;
    statusAr = answer;
    phase = Phase.speaking;
    notifyListeners();
    await _speak(answer);
    _busy = false;
    phase = Phase.idle;
    notifyListeners();
    _startIdleListening();
  }

  Future<void> confirmNo() async {
    awaitingConfirm = false;
    pendingIntent = null;
    pendingTool = null;
    pendingActionText = '';
    reply = 'تمام، مش هنفذ.';
    statusAr = reply;
    phase = Phase.speaking;
    notifyListeners();
    await _speak(reply);
    _busy = false;
    phase = Phase.idle;
    notifyListeners();
    _startIdleListening();
  }


  static const MethodChannel _cam = MethodChannel('jarvis/native');

  /// "إيه دي؟" — فريم واحد من الكاميرا للموديل، والرد بيتقال.
  /// من غير مفتاح الميزة دي مقفولة والتطبيق بيقول كده صريح.
  Future<void> describeScene(String question) async {
    phase = Phase.thinking;
    statusAr = 'ببص...';
    reply = '';
    notifyListeners();
    final String? key = await Store.secret(Store.kGeminiKey);
    if (key == null || key.trim().isEmpty) {
      reply = 'محتاج المفتاح مرة واحدة وأنا أقولك اللي في الصورة.';
      statusAr = reply;
      phase = Phase.speaking;
      notifyListeners();
      await _speak(reply);
      _busy = false;
      phase = Phase.idle;
      notifyListeners();
      _startIdleListening();
      return;
    }
    Uint8List? frame;
    try {
      frame = await _cam.invokeMethod<Uint8List>('captureFrame');
    } catch (e) {
      _note('camera fail $e');
    }
    if (frame == null || frame.isEmpty) {
      reply = 'مش عرفت أفتح الكاميرا. اتأكد إن الإذن متاح.';
      statusAr = reply;
      phase = Phase.speaking;
      notifyListeners();
      await _speak(reply);
      _busy = false;
      phase = Phase.idle;
      notifyListeners();
      _startIdleListening();
      return;
    }
    lastFrame = frame;
    final String model = await Store.model();
    final VisionCard? card = await Brain.lookAtImage(
        question: question.isEmpty ? 'إيه ده؟' : question,
        jpeg: frame,
        apiKey: key,
        model: model);
    LatencyLog.i.add(Stage.brain, card?.ms ?? 0);
    visionCard = card;
    // اللي بيتقال قصير: الحكم والسعرات. التفاصيل على الشاشة في الكارت.
    reply = card?.spoken ?? 'مفيش رد.';
    statusAr = card == null
        ? 'مفيش رد'
        : (card.isUnknown ? 'مش شايفها واضحة' : card.name);
    phase = Phase.speaking;
    notifyListeners();
    await _speak(reply);
    _busy = false;
    phase = Phase.idle;
    notifyListeners();
    _startIdleListening();
  }


  /// بيختار ملفات من تليفون. بيتنسخوا في مساحة التطبيق بس، مفيش رفع هنا.
  Future<void> pickFiles() async {
    List<dynamic>? raw;
    try {
      raw = await _cam.invokeMethod<List<dynamic>>('pickFiles');
    } catch (e) {
      attachNote = 'منتقي الملفات مش راضي يفتح.';
      notifyListeners();
      return;
    }
    if (raw == null || raw.isEmpty) return;
    final List<String> rejects = <String>[];
    for (final dynamic e in raw) {
      if (e is! Map) continue;
      final Attachment a = Attachment.fromMap(e);
      final String? why = a.rejectReason();
      if (why != null) {
        rejects.add(why);
        continue;
      }
      final int total = attachments.fold<int>(0, (int s, Attachment x) => s + x.size);
      if (total + a.size > Attachment.maxTotal) {
        rejects.add('مجموع الملفات أكبر من ١٨ ميجا، فمش هينفع أبعتهم كلهم مرة واحدة.');
        break;
      }
      attachments.add(a);
    }
    attachNote = rejects.join('\n');
    if (rejects.isNotEmpty) {
      reply = rejects.first;
      statusAr = 'مش هبعت الملف ده';
    } else if (attachments.isNotEmpty) {
      statusAr = 'الملف جاهز. اسأل وأنا أبعته.';
    }
    notifyListeners();
  }

  void removeAttachment(Attachment a) {
    attachments.remove(a);
    attachNote = '';
    notifyListeners();
  }

  void clearAttachments() {
    attachments.clear();
    attachNote = '';
    notifyListeners();
  }

  /// بيتبعت لما المستخدم يبعت بنفسه، ومش قبل كده.
  Future<bool> _sendAttachments(String text) async {
    final String q = text.trim().isEmpty ? 'إيه ده؟' : text.trim();
    final String? key = await Store.secret(Store.kGeminiKey);
    if (key == null || key.trim().isEmpty) {
      reply = 'الملف ده محتاج المفتاح عشان أقراه. سايبه على تليفونك.';
      statusAr = reply;
      phase = Phase.speaking;
      notifyListeners();
      await _speak(reply);
      phase = Phase.idle;
      notifyListeners();
      _startIdleListening();
      return true;
    }
    phase = Phase.thinking;
    statusAr = 'بقرا الملف...';
    notifyListeners();
    final String model = await Store.model();
    if (attachments.length == 1 && attachments.first.isImage) {
      try {
        final Uint8List bytes = File(attachments.first.path).readAsBytesSync();
        final VisionCard? card = await Brain.lookAtImage(
            question: q, jpeg: bytes, apiKey: key, model: model);
        LatencyLog.i.add(Stage.brain, card?.ms ?? 0);
        visionCard = card;
        reply = card?.spoken ?? 'مفيش رد.';
        statusAr = card == null
            ? 'مفيش رد'
            : (card.isUnknown ? 'مش شايفها واضحة' : card.name);
      } catch (_) {
        reply = 'مش قادر أقرا الصورة دي.';
        statusAr = reply;
      }
    } else {
      final BrainReply? b = await Brain.askWithFiles(
          question: q, files: attachments, apiKey: key, model: model);
      LatencyLog.i.add(Stage.brain, b?.ms ?? 0);
      reply = b?.text ?? 'مفيش رد.';
      statusAr = 'الملف';
    }
    attachments.clear();
    attachNote = '';
    phase = Phase.speaking;
    notifyListeners();
    await _speak(reply);
    _busy = false;
    phase = Phase.idle;
    notifyListeners();
    _startIdleListening();
    return true;
  }

  /// زرار الكاميرا: نفس المسار من غير كلام.
  Future<void> describeByTap() async {
    _busy = true;
    await describeScene('إيه ده؟');
  }

  Future<void> execute(IntentResult r, String text) async {
    phase = Phase.thinking;
    statusAr = 'بنفذ...';
    notifyListeners();

    String answer = '';
    bool ok = false;

    if (r.kind == IntentKind.vision) {
      await describeScene(text);
      return;
    }
    if (r.kind != IntentKind.unknown) {
      final ActionResult a = await Actions.run(r);
      ok = a.ok;
      answer = a.speak;
      if (a.detail != null) _note('action detail: ${a.detail}');
    }

    if (!ok && answer.isEmpty) {
      // مفيش أمر محلي واضح: نجرب العقل لو فيه مفتاح، وإلا نقول الحقيقة
      final String? key = await Store.secret(Store.kGeminiKey);
      if (key != null && key.trim().isNotEmpty) {
        final String model = await Store.model();
        final BrainReply? b = await Brain.ask(question: text, apiKey: key, model: model);
        if (b != null) {
          LatencyLog.i.add(Stage.brain, b.ms);
          answer = b.text;
          ok = true;
        }
      } else {
        answer = 'محتاج المفتاح مرة واحدة وأنا أرد على أي حاجة.';
      }
    } else if (!ok && answer.isNotEmpty) {
      // فشل التنفيذ: بنقول الحقيقة
      _note('action failed: $answer');
    }

    reply = answer;
    statusAr = answer;
    phase = Phase.speaking;
    notifyListeners();
    LatencyLog.i.add(Stage.total, _turn.elapsedMilliseconds);
    await _speak(answer);
    _busy = false;
    phase = Phase.idle;
    notifyListeners();
    _startIdleListening();
  }

  Future<void> _speak(String text) async {
    if (text.trim().isEmpty) return;
    final Stopwatch sw = Stopwatch()..start();
    try {
      await _tts.speak(text);
    } catch (e) {
      _note('tts fail $e');
    }
    LatencyLog.i.add(Stage.tts, sw.elapsedMilliseconds);
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  /// مراقبة الوش: كشف كل ١.٥ ثانية، وترحيب مرة واحدة أول ما يتعرف عليه.
  Future<void> startFaceWatch() async {
    _faceTimer?.cancel();
    _handSub?.cancel();
    _netTimer?.cancel();
    // مفيش تعرف على الوش قبل ما يسجل وشه: مفيش كاميرا شغالة من غير اختياره.
    final bool enrolled = await Store.hasFaceprint();
    final bool on = enrolled && await Store.flag(Store.kFaceMode, true);
    if (!on) {
      faceBox = null;
      notifyListeners();
      return;
    }
    _faceTimer = Timer.periodic(const Duration(milliseconds: 3000), (Timer _) async {
      if (_busy || phase == Phase.speaking) return;
      final FaceDetection d = await FacePrint.detect();
      if (_disposed) return;
      faceBox = d.found ? d : null;
      if (d.found) {
        final List<double>? stored = await Store.faceprint();
        if (stored != null) {
          final double sim = FacePrint.cosine(FacePrint.embed(d), stored);
          faceRecognized = sim >= 0.72;
          if (faceRecognized && !_greetedThisSession) {
            _greetedThisSession = true;
            _note('face matched ${sim.toStringAsFixed(3)}');
            reply = Persona.greeting;
            statusAr = Persona.greeting;
            notifyListeners();
            await _speak(Persona.greeting);
          }
        }
      } else {
        faceRecognized = false;
        _greetedThisSession = false;
      }
      notifyListeners();
    });
  }

  /// تتبع الإيد: لقطة كل ٨٠٠ مللي. ده مش فيديو سلس، ده لقطات متتابعة،
  /// والمعدل الحقيقي بيتقاس وبينزل في شاشة الإعدادات.
  Future<void> startHandWatch() async {
    _handSub?.cancel();
    _netTimer?.cancel();
    final bool on = await Store.flag(Store.kHandMode, false);
    if (!on) {
      hand = null;
      notifyListeners();
      return;
    }
    // ستريم متصل بدل اللقطات: الكاميرا بتبعت كل فريم للموديل، والمعدل
    // اللي بيوصل هو المعدل الحقيقي. مفيش interpolation ولا فريمات مستعارة.
    await HandTracking.startStream();
    await _handSub?.cancel();
    _handSub = HandTracking.stream().listen((HandFrame f) {
      if (_disposed) return;
      hand = f.found ? f : null;
      handFps = f.fps;
      if (f.fps > 0) {
        LatencyLog.i.add(Stage.hand, (1000 / f.fps).round());
      }
      notifyListeners();
    }, onError: (Object e) {
      _note('hand stream error $e');
    });
  }

  void stopHandWatch() {
    _handSub?.cancel();
    _netTimer?.cancel();
    _handSub = null;
    HandTracking.stopStream();
    hand = null;
    notifyListeners();
  }

  void stopFaceWatch() {
    _faceTimer?.cancel();
    _handSub?.cancel();
    _netTimer?.cancel();
    _faceTimer = null;
    faceBox = null;
    notifyListeners();
  }

  Future<void> refreshFlags() async {
    voiceprintEnrolled = await Store.hasVoiceprint();
    brainReady = await Store.hasBrain();
    notifyListeners();
  }

  /// التطبيق لما يروح للخلفية لازم يبطل كاميرا وميكروفون فوراً:
  /// غير كده الفون بيسخن والبطارية بتنزل من غير سبب.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _faceTimer?.cancel();
      _faceTimer = null;
      _netTimer?.cancel();
      _netTimer = null;
      _handSub?.cancel();
      _handSub = null;
      HandTracking.stopStream();
      _stt.cancel();
      _resumeBgLoop();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      // التطبيق رجع قدام: الميكروفون للواجهة، والخدمة بتسيبه (مش الاتنين مع بعض).
      _pauseBgLoop();
      _sttErrors = 0;
      _netTimer ??= Timer.periodic(const Duration(seconds: 90), (Timer _) {
        if (_busy || phase != Phase.idle) return;
        _checkNetwork();
      });
      startFaceWatch();
      startHandWatch();
      if (!_busy) _startIdleListening();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _idleTimer?.cancel();
    _faceTimer?.cancel();
    _handSub?.cancel();
    _netTimer?.cancel();
    _stt.cancel();
    super.dispose();
  }
}
