import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/agent.dart';
import '../core/assistant.dart';
import '../core/latency.dart';
import '../core/store.dart';
import '../core/faceprint.dart';
import '../core/voiceprint.dart';
import 'hud.dart';

class SettingsScreen extends StatefulWidget {
  final Assistant a;
  const SettingsScreen({super.key, required this.a});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _key = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _pin = TextEditingController();
  final TextEditingController _city = TextEditingController();
  bool _gate = true;
  bool _faceMode = false;
  bool _handMode = false;
  bool _confirm = true;
  bool _hasKey = false;
  String _folder = '';
  String _gender = 'female';
  String _voiceName = '';
  double _rate = 0.5;
  double _pitch = 1.0;
  bool _bgListen = false;
  String _bgStatus = 'available';
  Map<String, dynamic>? _diag;
  List<String> _test = <String>[];
  bool _testing = false;
  String _saved = '';

  @override
  void initState() {
    super.initState();
    const MethodChannel('jarvis/native').setMethodCallHandler((MethodCall c) async {
      if (c.method == 'selfTestStep') {
        final Map<dynamic, dynamic> m = c.arguments as Map<dynamic, dynamic>;
        final String line = '${m['n']}. ${m['text']}';
        if (mounted) setState(() => _test = <String>[..._test, line]);
      } else if (c.method == 'selfTestDone') {
        if (mounted) setState(() => _testing = false);
        _loadDiag();
      }
    });
    _load();
  }

  Future<void> _loadDiag() async {
    try {
      final Map<dynamic, dynamic>? m =
          await const MethodChannel('jarvis/native').invokeMethod<Map<dynamic, dynamic>>('diag');
      if (mounted && m != null) {
        setState(() => _diag = m.map<String, dynamic>((dynamic k, dynamic v) => MapEntry<String, dynamic>('$k', v)));
      }
    } catch (_) {}
  }

  Future<void> _runSelfTest() async {
    setState(() {
      _test = <String>[];
      _testing = true;
    });
    try {
      await const MethodChannel('jarvis/native').invokeMethod<bool>('selfTest');
    } catch (e) {
      if (mounted) setState(() => _testing = false);
    }
  }

  String _ago(int ms) {
    if (ms <= 0) return 'ولا مرة';
    final DateTime t = DateTime.fromMillisecondsSinceEpoch(ms);
    final Duration d = DateTime.now().difference(t);
    final String clock = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (d.inMinutes < 1) return '$clock (دلوقتي)';
    if (d.inMinutes < 60) return '$clock (من ${d.inMinutes} دقيقة)';
    if (d.inHours < 24) return '$clock (من ${d.inHours} ساعة)';
    return '$clock (من ${d.inDays} يوم)';
  }

  String _stateLabel(String s) {
    switch (s) {
      case 'listening':
        return 'بيسمع دلوقتي';
      case 'awake':
        return 'سمع كلمة التنبيه';
      case 'command':
        return 'بياخد الأمر';
      case 'paused_ui':
        return 'متوقف لأن التطبيق مفتوح';
      case 'off':
      case 'stopped':
        return 'متوقف';
      case 'starting':
        return 'بيبدأ';
      case 'destroyed':
        return 'اتقفل';
      case 'refused':
        return 'أندرويد رفض تشغيله';
      case 'unavailable':
        return 'مفيش خدمة تعرف على الكلام';
      default:
        return s.startsWith('error') ? 'فيه خطأ في المستمع' : s;
    }
  }

  Future<void> _load() async {
    final String? k = await Store.secret(Store.kGeminiKey);
    final String m = await Store.model();
    final String? pin = await Store.secret(Store.kPin);
    final String city = await Store.str(Store.kCity, 'Hurghada');
    final bool gate = await Store.flag(Store.kVoiceGate, true);
    final bool conf = await Store.flag(Store.kConfirm, true);
    final bool fm = await Store.flag(Store.kFaceMode, true);
    final bool fp = await Store.hasFaceprint();
    final bool hm = await Store.flag(Store.kHandMode, false);
    final String folder = await Store.str(Store.kFolderName, '');
    final String gender = await Store.str(Store.kVoiceGender, 'female');
    final String vname = await Store.str(Store.kVoiceName, '');
    final double rate = await Store.dbl(Store.kRate, 0.5);
    final double pitch = await Store.dbl(Store.kPitch, 1.0);
    final bool bg = await Store.flag(Store.kBgListen, false);
    String bgStatus = 'available';
    try {
      bgStatus = await const MethodChannel('jarvis/native')
              .invokeMethod<String>('bgListenStatus') ??
          'available';
    } catch (_) {}
    await widget.a.loadVoices();
    if (!mounted) return;
    setState(() {
      _hasKey = k != null && k.isNotEmpty;
      _key.text = _hasKey ? '••••••••' : '';
      _model.text = m;
      _pin.text = pin ?? '';
      _city.text = city;
      _gate = gate;
      _confirm = conf;
      _faceMode = fm && fp;
      _handMode = hm;
      _folder = folder;
      _gender = gender;
      _voiceName = vname;
      _rate = rate;
      _pitch = pitch;
      _bgListen = bg;
      _bgStatus = bgStatus;
    });
  }

  /// اختيار مجلد واحد بيسمح بيه المستخدم. من غيره أدوات الملفات بترفض بأمانة.
  Future<void> _pickFolder() async {
    const MethodChannel ch = MethodChannel('jarvis/native');
    try {
      await ch.invokeMethod<bool>('pickFolder');
    } catch (_) {}
    await Future<void>.delayed(const Duration(seconds: 2));
    String n = '';
    try {
      n = await ch.invokeMethod<String>('folderName') ?? '';
    } catch (_) {}
    await Store.setStr(Store.kFolderName, n);
    if (mounted) setState(() => _folder = n);
  }

  String _voiceLabel(Map<String, String> v) {
    final String g = (v['gender'] ?? '').toLowerCase();
    final String name = v['name'] ?? '';
    final bool fem = g == 'female' ||
        (g.isEmpty &&
            const <String>['sana', 'laila', 'hala', 'salma', 'maryam', 'nour', 'nora', 'sara', 'amina', 'zariyah', 'hoda', 'soha', 'f00', 'smtf']
                .any(name.toLowerCase().contains));
    final bool masc = g == 'male' ||
        (g.isEmpty &&
            const <String>['shakir', 'hamed', 'naayf', 'omar', 'ali', 'm00', 'smtm']
                .any(name.toLowerCase().contains));
    final String tag = fem ? ' · أنثى' : (masc ? ' · ذكر' : '');
    return '$name$tag';
  }

  Future<void> _setBgListen(bool on) async {
    setState(() => _bgListen = on);
    await Store.setFlag(Store.kBgListen, on);
    try {
      await const MethodChannel('jarvis/native')
          .invokeMethod<bool>('setBgListen', <String, dynamic>{'on': on});
    } catch (_) {}
  }

  Widget _diagCard() {
    final Map<String, dynamic>? d = _diag;
    final bool alive = d?['alive'] == true;
    final String state = (d?['state'] ?? '') as String;
    final String err = (d?['micErr'] ?? '') as String;
    final String refusal = (d?['refusal'] ?? '') as String;
    final String bootRefused = (d?['bootRefused'] ?? '') as String;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF07131F),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: alive
                ? Colors.greenAccent.withValues(alpha: 0.4)
                : Colors.orangeAccent.withValues(alpha: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          Icon(alive ? Icons.check_circle : Icons.error_outline,
              size: 16, color: alive ? Colors.greenAccent : Colors.orangeAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              d == null
                  ? 'بقرأ حالة الخدمة...'
                  : (alive
                      ? 'الخدمة شغالة دلوقتي: ${_stateLabel(state)}'
                      : 'الخدمة مش شغالة: ${_stateLabel(state)}'),
              style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5),
            ),
          ),
          InkWell(
            onTap: _loadDiag,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.refresh, size: 16, color: kCyan),
            ),
          ),
        ]),
        if (d != null) ...<Widget>[
          const SizedBox(height: 6),
          Text('آخر تشغيل: ${_ago((d['lastStart'] ?? 0) as int)}',
              style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.6)),
          Text('اشتغلت ${d['starts']} مرة · اتقفلت من غير أمرك ${d['deaths']} مرة',
              style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.6)),
          Text('أندرويد ${d['android']} (${d['sdk']})',
              style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.6)),
          if (err.isNotEmpty)
            Text('آخر خطأ ميكروفون: $err — ${_ago((d['micErrAt'] ?? 0) as int)}',
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.6)),
          if (refusal.isNotEmpty)
            Text('أندرويد رفض الخدمة: $refusal',
                style: const TextStyle(color: Colors.redAccent, fontSize: 12, height: 1.6)),
          if (bootRefused.isNotEmpty)
            Text('بعد الريستارت: ماقدرتش أبدأ لوحدي ($bootRefused)',
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.6)),
          if (d['micOk'] != true)
            const Text('إذن الميكروفون مرفوض — من غير إذن مفيش استماع.',
                style: TextStyle(color: Colors.redAccent, fontSize: 12, height: 1.6)),
          if (d['notifOn'] != true)
            const Text(
                'الإشعارات مقفولة للتطبيق — الإشعار الدايم مش هيبان، والنظام ممكن يقفل الخدمة.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.6)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _testing ? null : _runSelfTest,
              child: Text(_testing ? 'بختبر...' : 'اختبر الاستماع في الخلفية دلوقتي'),
            ),
          ),
          for (final String line in _test)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(line, style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.6)),
            ),
        ],
      ]),
    );
  }

  Future<void> _setGender(String g) async {
    setState(() => _gender = g);
    await Store.setStr(Store.kVoiceGender, g);
    await Store.setStr(Store.kVoiceName, '');
    _voiceName = '';
    await widget.a.applyVoiceSettings();
  }

  Future<void> _setVoice(Map<String, String> v) async {
    setState(() => _voiceName = v['name'] ?? '');
    await Store.setStr(Store.kVoiceName, v['name'] ?? '');
    await widget.a.applyVoiceSettings();
  }

  Future<void> _setRate(double v) async {
    await Store.setDbl(Store.kRate, v);
    await widget.a.applyVoiceSettings();
  }

  Future<void> _setPitch(double v) async {
    await Store.setDbl(Store.kPitch, v);
    await widget.a.applyVoiceSettings();
  }

  Future<void> _save() async {
    if (_key.text.isNotEmpty && !_key.text.startsWith('•')) {
      await Store.setSecret(Store.kGeminiKey, _key.text.trim());
    }
    await Store.setSecret(Store.kModel, _model.text.trim().isEmpty ? 'gemini-3.5-flash-lite' : _model.text.trim());
    if (_pin.text.trim().isEmpty) {
      await Store.clearSecret(Store.kPin);
    } else {
      await Store.setSecret(Store.kPin, _pin.text.trim());
    }
    await Store.setStr(Store.kCity, _city.text.trim().isEmpty ? 'Hurghada' : _city.text.trim());
    await Store.setFlag(Store.kVoiceGate, _gate);
    await Store.setFlag(Store.kConfirm, _confirm);
    await widget.a.refreshFlags();
    await _load();
    if (mounted) setState(() => _saved = 'اتحفظ');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الإعدادات'), backgroundColor: const Color(0xFF03070E)),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: <Widget>[
            const Text('المفتاح (اختياري)',
                style: TextStyle(color: kCyan, fontSize: 16)),
            const SizedBox(height: 4),
            const Text(
                'من غير مفتاح جارفيس شغال: الوقت، المنبه، المؤقت، الملاحظات، الحساب، '
                'فتح التطبيقات، الكشاف، الصوت، البطارية، الواي فاي والبلوتوث. '
                'وبمفتاح، بيفهم أي سؤال وأي جملة.',
                style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.6)),
            const SizedBox(height: 4),
            InkWell(
              onTap: () async {
                try {
                  await const MethodChannel('jarvis/native')
                      .invokeMethod<bool>('openUrl', <String, dynamic>{
                    'url': 'https://aistudio.google.com/apikey',
                  });
                } catch (_) {}
              },
              child: const Text(
                'تجيب المفتاح من Google AI Studio (Gemini API key)',
                style: TextStyle(
                    color: kCyan, fontSize: 12, height: 1.6, decoration: TextDecoration.underline),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _key,
              obscureText: true,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                  hintText: 'الصق المفتاح هنا (يتخزن مشفّر على الجهاز)'),
              onTap: () {
                if (_key.text.startsWith('•')) _key.clear();
              },
            ),
            const SizedBox(height: 6),
            Text(_hasKey ? 'فيه مفتاح متخزن ✓' : 'مفيش مفتاح — هيشتغل بالأوامر المحلية بس',
                style: TextStyle(color: _hasKey ? Colors.greenAccent : Colors.orangeAccent, fontSize: 12)),
            const SizedBox(height: 16),
            TextField(
              controller: _model,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'اسم الموديل'),
            ),
            const SizedBox(height: 4),
            Text(
              'اللي بيرد فعلاً دلوقتي: ${Agent.lastGoodModel.isNotEmpty ? Agent.lastGoodModel : _model.text}',
              style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.6),
            ),
            const Text(
              'لو حطيت موديل قديم اتشال من الخدمة، جارفيس بيستبدله لوحده بواحد شغال '
              'وبيكتبه هنا، فمش محتاج تعمل حاجة.',
              style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.6),
            ),
            const Divider(height: 32),
            const Text('الاستماع في الخلفية', style: TextStyle(color: kCyan, fontSize: 16)),
            const SizedBox(height: 4),
            const Text(
              'لما تشغّله، جارفيس بيفضل سامع كلمة «جارفيس» والتطبيق مقفول أو الشاشة مطفية، '
              'وبيرد عليك بالصوت. ده بياكل بطارية أكتر، لأن التعرف على الكلام شغال على طول، '
              'وأندرويد بيعرض إشعار دايم عشان تعرف إن الميكروفون شغال.',
              style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.6),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _bgListen,
              onChanged: _bgStatus == 'unavailable' ? null : _setBgListen,
              title: const Text('خلّيه يسمع في الخلفية'),
              subtitle: Text(
                _bgStatus == 'unavailable'
                    ? 'التليفون ده رافض خدمة التعرف على الكلام. جرّب تنزّل خدمة «Speech Recognition & Synthesis» '
                        'من جوجل بلاي، وبعدها شغّل الإذن من إعدادات النظام.'
                    : (_bgListen
                        ? 'شغال دلوقتي: بيسمع كلمة «جارفيس» في الخلفية.'
                        : 'متوقف. البطارية مش بتتأثر.'),
                style: const TextStyle(fontSize: 12, height: 1.6),
              ),
            ),
            if (_bgListen) ...<Widget>[
              const Text(
                'لو التليفون قفل الخدمة لوحده: إعدادات النظام ← التطبيقات ← جارفيس ← البطارية ← «بدون قيود»، '
                'وفي شاومي/أوبو/فيفو: «تشغيل تلقائي» و«السماح بالعمل في الخلفية».',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.6),
              ),
              const SizedBox(height: 6),
              const Text(
                'أندرويد ١٤ وأحدث: النظام مايسمحش لخدمة الميكروفون تبدأ لوحدها بعد ريستارت التليفون. '
                'يعني بعد ما التليفون يقوم، افتح جارفيس مرة واحدة وهو هيفضل شغال بعدها.',
                style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.6),
              ),
              const SizedBox(height: 10),
              _diagCard(),
            ],
            const Divider(height: 32),
            const Text('الصوت', style: TextStyle(color: kCyan, fontSize: 16)),
            const SizedBox(height: 6),
            Row(children: <Widget>[
              ChoiceChip(
                label: const Text('صوت أنثى'),
                selected: _gender != 'male',
                onSelected: (bool _) => _setGender('female'),
              ),
              const SizedBox(width: 10),
              ChoiceChip(
                label: const Text('صوت ذكر'),
                selected: _gender == 'male',
                onSelected: (bool _) => _setGender('male'),
              ),
            ]),
            const SizedBox(height: 8),
            if (widget.a.arabicVoices.isEmpty)
              const Text(
                'مفيش صوت عربي متسطّب على الموبايل، فجارفيس بيرد بالكتابة بس. '
                'نزّل صوت عربي من إعدادات النظام.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.6),
              )
            else ...<Widget>[
              if (widget.a.arabicVoices.length == 1)
                const Text(
                  'عندك صوت عربي واحد بس على الموبايل. لو عايز صوت تاني (أنثى مثلاً) '
                  'نزّله من إعدادات النظام.',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.6),
                ),
              const SizedBox(height: 4),
              for (final Map<String, String> v in widget.a.arabicVoices)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_voiceLabel(v),
                      style: const TextStyle(color: Colors.white, fontSize: 14)),
                  subtitle: Text(v['locale'] ?? '',
                      style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  leading: Icon(
                    (_voiceName.isEmpty
                            ? widget.a.activeVoiceName == v['name']
                            : _voiceName == v['name'])
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: kCyan,
                    size: 18,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.play_arrow, color: kCyan, size: 20),
                    onPressed: () => widget.a.previewVoice(
                        v['name'] ?? '', v['locale'] ?? 'ar-EG'),
                  ),
                  onTap: () => _setVoice(v),
                ),
            ],
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () => widget.a.openTtsSettings(),
              icon: const Icon(Icons.download, color: kCyan, size: 18),
              label: const Text('نزّل أصوات عربية تانية',
                  style: TextStyle(color: kCyan, fontSize: 13)),
            ),
            const SizedBox(height: 8),
            Text('سرعة الكلام  ${_rate.toStringAsFixed(2)}',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
            Slider(
              value: _rate,
              min: 0.3,
              max: 0.9,
              divisions: 12,
              activeColor: kCyan,
              onChanged: (double v) => setState(() => _rate = v),
              onChangeEnd: (double v) => _setRate(v),
            ),
            Text('نبرة الصوت  ${_pitch.toStringAsFixed(2)}',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
            Slider(
              value: _pitch,
              min: 0.7,
              max: 1.3,
              divisions: 12,
              activeColor: kCyan,
              onChanged: (double v) => setState(() => _pitch = v),
              onChangeEnd: (double v) => _setPitch(v),
            ),
            const Divider(height: 32),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('المجلد المسموح لجارفيس'),
              subtitle: Text(
                _folder.isEmpty
                    ? 'مفيش مجلد. جارفيس مش بيشوف أي ملف على الموبايل غير اللي انت تختاره هنا.'
                    : _folder,
                style: const TextStyle(fontSize: 12),
              ),
              trailing: TextButton(
                onPressed: _pickFolder,
                child: const Text('اختار'),
              ),
            ),
            SwitchListTile(
              value: _gate,
              onChanged: (bool v) => setState(() => _gate = v),
              title: const Text('تحقق بصمة الصوت'),
              subtitle: const Text('مش أمان — تحقق من المتحدث بس'),
            ),
            SwitchListTile(
              value: _faceMode,
              onChanged: (bool v) async {
                setState(() => _faceMode = v);
                await Store.setFlag(Store.kFaceMode, v);
                if (v) {
                  await widget.a.startFaceWatch();
                } else {
                  widget.a.stopFaceWatch();
                }
              },
              title: const Text('التعرف على الوش'),
              subtitle: const Text('تسهيل مش أمان — بيتقدر يتخطى بصورة'),
            ),
            SwitchListTile(
              value: _handMode,
              onChanged: (bool v) async {
                setState(() => _handMode = v);
                await Store.setFlag(Store.kHandMode, v);
                if (v) {
                  await widget.a.startHandWatch();
                } else {
                  widget.a.stopHandWatch();
                }
              },
              title: const Text('تتبع الإيد والمجسم'),
              subtitle: const Text('لقطة كل ٠.٨ ثانية — مش فيديو سلس'),
            ),
            SwitchListTile(
              value: _confirm,
              onChanged: (bool v) => setState(() => _confirm = v),
              title: const Text('تأكيد الأوامر الحساسة'),
              subtitle: const Text('منبه، مكالمة، فتح تطبيق، كشاف'),
            ),
            TextField(
              controller: _pin,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'PIN اختياري (عامل تاني)'),
            ),
            TextField(
              controller: _city,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'المدينة للطقس'),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('احفظ')),
            if (_saved.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_saved, style: const TextStyle(color: Colors.greenAccent)),
              ),
            const Divider(height: 32),
            const Text('التشغيل مع التليفون', style: TextStyle(color: kCyan, fontSize: 16)),
            const SizedBox(height: 8),
            const Text(
              'لما تفعّلها، جارفيس بيقوم لوحده بعد ما التليفون يرتاح، وبيبان إشعار '
              'ثابت طول ما هو شغال. الإشعار مش مخفي: أندرويد بيمنع تطبيق بيستخدم '
              'الميكروفون إنه يشتغل من غير علامة ظاهرة.',
              style: TextStyle(color: Colors.white70, height: 1.6),
            ),
            const SizedBox(height: 8),
            _AutostartSection(a: widget.a),
            const Divider(height: 32),
            const Text('اللاتنسي المقاسة', style: TextStyle(color: kCyan, fontSize: 16)),
            const SizedBox(height: 8),
            ...<String>[
              Stage.wake, Stage.verify, Stage.stt, Stage.intent, Stage.brain,
              Stage.tts, Stage.hand, Stage.total
            ].map((String s) {
              final int? med = LatencyLog.i.median(s);
              final int? p90 = LatencyLog.i.p90(s);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('$s: ${med ?? '-'} ms (median)  ·  p90 ${p90 ?? '-'} ms',
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
              );
            }),
            const SizedBox(height: 8),
            const Text(
              'اللاتنسي دي بتتقاس على الجهاز نفسه وقت الاستخدام. لو مفيش أرقام يبقى لسه محصلش تفاعل.',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ],
        ),
      );
}

/// تسجيل بصمة الصوت: ٣ جمل قصيرة.
class EnrollScreen extends StatefulWidget {
  final Assistant a;
  const EnrollScreen({super.key, required this.a});
  @override
  State<EnrollScreen> createState() => _EnrollScreenState();
}

class _EnrollScreenState extends State<EnrollScreen> {
  /// الجمل التلاتة اللي المستخدم اتبلغ إنه هيقراها — بالنص من غير تغيير.
  static const List<String> phrases = <String>[
    'أنا سامي، وجارفيس بيتكلم معايا',
    'افتح التطبيق وقولولي الساعة كام',
    'الجو النهاردة حلو وأنا رايح الكلية',
  ];

  final List<List<double>> _samples = <List<double>>[];
  int _index = 0;
  double _level = 0;
  bool _busy = false;
  String _msg = 'دوس «سجّل الجملة» واقرا اللي على الشاشة.';
  String _enrolledAt = '';
  bool _has = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bool has = await Store.hasVoiceprint();
    final String at = await Store.str(Store.kVoiceprintAt, '');
    if (mounted) {
      setState(() {
        _has = has;
        _enrolledAt = at;
      });
    }
  }

  Future<void> _record() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _level = 0;
      _msg = 'بسجل... اقرا الجملة بصوتك العادي';
    });
    StreamSubscription<double>? sub;
    try {
      sub = VoiceCapture.levels().listen((double v) {
        if (mounted) setState(() => _level = v.clamp(0.0, 1.0));
      });
    } catch (_) {}

    Int16List pcm = Int16List(0);
    try {
      pcm = await VoiceCapture.record(const Duration(seconds: 3));
    } finally {
      await sub?.cancel();
    }
    if (mounted) setState(() => _level = 0);

    if (pcm.isEmpty) {
      setState(() {
        _busy = false;
        _msg = 'مفيش صوت خالص. اتأكد إن الميكروفون مسموح وجرب تاني.';
      });
      return;
    }
    double sum = 0;
    int clipped = 0;
    for (int i = 0; i < pcm.length; i++) {
      final double v = pcm[i] / 32768.0;
      sum += v * v;
      if (v.abs() > 0.98) clipped++;
    }
    final double rms = math.sqrt(sum / pcm.length);
    if (rms < 0.012) {
      setState(() {
        _busy = false;
        _msg = 'الصوت واطي أوي. قرّب من الميكروفون واقرا بصوت أعلى شوية.';
      });
      return;
    }
    if (clipped > pcm.length * 0.2) {
      setState(() {
        _busy = false;
        _msg = 'الصوت عالي أوي وبينزل مشوّش. ابعد عن الميكروفون شوية وجرب تاني.';
      });
      return;
    }
    final List<double> emb = Voiceprint.embed(pcm);
    if (emb.isEmpty) {
      setState(() {
        _busy = false;
        _msg = 'الصوت مش واضح كفاية. جرب تقرا الجملة كاملة.';
      });
      return;
    }
    for (final List<double> prev in _samples) {
      final double sim = Voiceprint.cosine(emb, prev);
      if (sim < 0.55) {
        setState(() {
          _busy = false;
          _msg = 'العينة دي مش زي اللي قبلها (تشابه ${(sim * 100).toStringAsFixed(0)}%). '
              'اقرا نفس الجملة بهدوء في مكان أهدى وجرب تاني.';
        });
        return;
      }
    }

    _samples.add(emb);
    if (_samples.length >= phrases.length) {
      await Store.setVoiceprint(Voiceprint.average(_samples));
      final String now =
          DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
      await Store.setStr(Store.kVoiceprintAt, now);
      await widget.a.refreshFlags();
      setState(() {
        _busy = false;
        _index = phrases.length;
        _has = true;
        _enrolledAt = now;
        _msg = 'خلصت. بصمة صوتك اتسجلت ومحفوظة مشفّرة على الموبايل بس.';
      });
    } else {
      setState(() {
        _busy = false;
        _index = _samples.length;
        _msg = 'تمام (${_samples.length}/${phrases.length}). الجملة اللي بعدها.';
      });
    }
  }

  Future<void> _delete() async {
    await Store.clearSecret(Store.kVoiceprint);
    await Store.setStr(Store.kVoiceprintAt, '');
    await widget.a.refreshFlags();
    setState(() {
      _samples.clear();
      _index = 0;
      _has = false;
      _enrolledAt = '';
      _msg = 'اتمسحت. جارفيس مش هيتحقق من صوتك تاني لحد ما تسجل من جديد.';
    });
  }

  final List<List<double>> _faces = <List<double>>[];
  String _faceMsg = 'بص للكاميرا واضغط «سجّل وشك» ٣ مرات.';

  Future<void> _enrollFace() async {
    setState(() => _faceMsg = 'ببص... خلي وشك في النص');
    final FaceDetection d = await FacePrint.detect();
    if (!d.found) {
      setState(() => _faceMsg = 'مشفتش وش. قرّب من الكاميرا وجرب تاني.');
      return;
    }
    final List<double> e = FacePrint.embed(d);
    if (e.isEmpty) {
      setState(() => _faceMsg = 'الصورة مش واضحة، جرب في نور أحسن.');
      return;
    }
    _faces.add(e);
    if (_faces.length >= 3) {
      await Store.setFaceprint(FacePrint.average(_faces));
      setState(() => _faceMsg = 'اتسجل وشك (${_faces.length} عينات).');
    } else {
      setState(() => _faceMsg = 'تمام، فاضل ${3 - _faces.length}.');
    }
  }

  Widget _meter() => Container(
        height: 14,
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(8),
        ),
        child: FractionallySizedBox(
          alignment: Alignment.centerRight,
          widthFactor: _level.clamp(0.02, 1.0),
          child: Container(
            decoration: BoxDecoration(
              color: _level > 0.85 ? kAmber : kCyan,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: const Text('بصمة الصوت'),
            backgroundColor: const Color(0xFF03070E)),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            const Text(
              'بصمة الصوت دي تحقق من المتحدث، مش أمان: تسجيل لصوتك ممكن يعديها، '
              'والصوت بيتغير مع الزكام والضوضاء. هي راحة (إنه يسمعك انت مش التليفزيون) '
              'ومش حماية. صوتك مابيسيبش الموبايل ومابيتبعتش لأي حتة.',
              style: TextStyle(color: Colors.white70, height: 1.6),
            ),
            const SizedBox(height: 18),
            if (_has && _samples.isEmpty) ...<Widget>[
              Text('بصمة صوت مسجلة${_enrolledAt.isEmpty ? '' : ' — $_enrolledAt'}',
                  style: const TextStyle(color: Colors.greenAccent, fontSize: 15)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline, color: kRed, size: 18),
                label: const Text('امسح بصمة الصوت',
                    style: TextStyle(color: kRed, fontSize: 13)),
              ),
              const SizedBox(height: 16),
            ],
            if (!_has || _samples.isNotEmpty) ...<Widget>[
              Text('الجملة ${_index + 1} من ${phrases.length}',
                  style: const TextStyle(color: Colors.white38, fontSize: 12)),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
                decoration: BoxDecoration(
                  color: kCyan.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kCyan.withValues(alpha: 0.35)),
                ),
                child: Text(
                  _index < phrases.length ? phrases[_index] : phrases.last,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      height: 1.7,
                      fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 14),
              _meter(),
              const SizedBox(height: 6),
              const Text(
                  'المستوى ده من الميكروفون نفسه — لو مش بيتحرك، الميكروفون مش سامعك.',
                  style: TextStyle(color: Colors.white38, fontSize: 11)),
              const SizedBox(height: 14),
              Text(_msg,
                  style: const TextStyle(color: kCyan, fontSize: 15, height: 1.6)),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _record,
                child: Text(_busy ? 'بسجل...' : 'سجّل الجملة'),
              ),
              const SizedBox(height: 6),
              Text('عينات: ${_samples.length}/${phrases.length}',
                  style: const TextStyle(color: Colors.white38, fontSize: 12)),
            ],
            const Divider(height: 40),
            const Text('الوش', style: TextStyle(color: kCyan, fontSize: 16)),
            const SizedBox(height: 8),
            const Text(
              'التعرف على الوش تسهيل مش أمان: بيتأثر بالإضاءة والنظارة والزاوية، '
              'وبيتقدر يتخطى بصورة. عشان كده هو اختياري وممكن تقفله.',
              style: TextStyle(color: Colors.white70, height: 1.6),
            ),
            const SizedBox(height: 12),
            Text(_faceMsg, style: const TextStyle(color: kAmber, fontSize: 15)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _enrollFace,
              child: const Text('سجّل وشك'),
            ),
            Text('عينات الوش: ${_faces.length}/3',
                style: const TextStyle(color: Colors.white38)),
          ],
        ),
      );
}

class _AutostartSection extends StatefulWidget {
  final Assistant a;
  const _AutostartSection({required this.a});
  @override
  State<_AutostartSection> createState() => _AutostartSectionState();
}

class _AutostartSectionState extends State<_AutostartSection> {
  bool _on = false;
  bool _exempt = false;
  String _brand = '';
  String _note = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bool on = await widget.a.autostartEnabled();
    final bool ex = await widget.a.batteryExempt();
    if (mounted) setState(() {
      _on = on;
      _exempt = ex;
    });
  }

  String _brandHint(String brand) {
    final String b = brand.toLowerCase();
    if (b.contains('xiaomi') || b.contains('redmi') || b.contains('poco')) {
      return 'شاومي/ريدمي: افتح Security ← Permissions ← Autostart وخلي جارفيس مسموح، '
          'وكمان Battery saver ← No restrictions.';
    }
    if (b.contains('samsung')) {
      return 'سامسونج: Settings ← Battery ← Background usage limits، شيل جارفيس من '
          '"Sleeping apps" وحطه في "Never sleeping apps".';
    }
    if (b.contains('huawei') || b.contains('honor')) {
      return 'هواوي/هونر: Settings ← Battery ← App launch، خلي جارفيس "Manage manually" '
          'وفعّل Auto-launch وRun in background.';
    }
    if (b.contains('oppo') || b.contains('realme') || b.contains('oneplus')) {
      return 'أوبو/ريلمي/ون بلس: Settings ← Battery ← App management، فعّل Allow auto '
          'launch وAllow background activity لجارفيس.';
    }
    if (b.contains('vivo') || b.contains('iqoo')) {
      return 'فيفو: Settings ← Battery ← Background power consumption management، '
          'خلي جارفيس مسموح.';
    }
    return 'لو التليفون قفل جارفيس بعد ما يرتاح، دوّر في الإعدادات على Auto-start '
        'أو Background restrictions وخلي جارفيس مسموح.';
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _on,
            onChanged: (bool v) async {
              await widget.a.setAutostart(v);
              await _load();
              if (mounted) setState(() => _note = v ? 'اتفعّل — هتقوم لوحده بعد الريستارت' : 'اتقفل');
            },
            title: const Text('شغّل جارفيس مع التليفون'),
            subtitle: const Text('بيحتاج إذن البطارية عشان النظام ما يقفلهوش'),
          ),
          Row(children: <Widget>[
            Icon(_exempt ? Icons.check_circle : Icons.warning_amber,
                size: 18, color: _exempt ? Colors.greenAccent : kAmber),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _exempt
                    ? 'البطارية مش بتحدّ جارفيس'
                    : 'النظام ممكن يقفل جارفيس عشان البطارية — محتاج إذن',
                style: TextStyle(
                    color: _exempt ? Colors.greenAccent : kAmber, fontSize: 12),
              ),
            ),
            if (!_exempt)
              TextButton(
                onPressed: () async {
                  await widget.a.requestBatteryExempt();
                  await _load();
                },
                child: const Text('اسمح'),
              ),
          ]),
          const SizedBox(height: 6),
          OutlinedButton(
            onPressed: () async {
              final String b = await widget.a.openAutostartSettings();
              if (mounted) setState(() {
                _brand = b;
                _note = _brandHint(b);
              });
            },
            child: const Text('افتح إعدادات التشغيل التلقائي'),
          ),
          if (_brand.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('التليفون: $_brand',
                  style: const TextStyle(color: Colors.white38, fontSize: 11)),
            ),
          if (_note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_note,
                  style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.6)),
            ),
          const SizedBox(height: 6),
          const Text(
            'بصراحة: الخدمة بتفضل شغالة والإشعار بيبان، لكن السمع الفعلي بكلمة التنبيه '
            'بيحصل والتطبيق مفتوح. الاستماع في الخلفية محتاج شغل زيادة، ومش هقول إنه شغال '
            'قبل ما يتجرّب على تليفونك.',
            style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.6),
          ),
        ],
      );
}
