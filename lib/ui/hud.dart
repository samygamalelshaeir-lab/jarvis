import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../core/assistant.dart';
import '../core/attach.dart';
import '../core/brain.dart';
import '../core/faceprint.dart';
import '../core/hand.dart';
import '../persona.dart';

const Color kCyan = Color(0xFF39E6FF);
const Color kAmber = Color(0xFFFFB347);
const Color kRed = Color(0xFFFF5C6C);

/// الواجهة الهولوجرام. كل الرسم في CustomPainter واحد بيترسم من الأنيميشن
/// على طول، من غير rebuild لأي widget كل فريم.
class HudScreen extends StatefulWidget {
  final Assistant a;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenEnroll;
  const HudScreen(
      {super.key,
      required this.a,
      required this.onOpenSettings,
      required this.onOpenEnroll});

  @override
  State<HudScreen> createState() => _HudScreenState();
}

class _HudScreenState extends State<HudScreen> with SingleTickerProviderStateMixin {
  /// الرسم بقى متحرك بمؤقّت واحد بدل ما الشجرة كلها تتبني كل فريم:
  /// الرسام بس هو اللي بيرسم تاني، والودجتس مش بتتبني غير لما الحالة تتغير.
  late final Ticker _ticker;
  final ValueNotifier<int> _paint = ValueNotifier<int>(0);
  final HudFrame _f = HudFrame();
  Duration _last = Duration.zero;
  int _tick = 0;
  final TextEditingController _type = TextEditingController();
  bool _typeMode = false;
  int _frames = 0;
  final Stopwatch _fps = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    // late final بيتبني أول مرة بيتلمس — فلازم نلمسه هنا، وإلا المؤقّت عمره ما بيبدأ
    // والواجهة بتقف ساكنة (اللي حصل فعلاً في أول بناء).
    _ticker = createTicker(_onTick)..start();
  }

  static Color accentFor(Phase p) => switch (p) {
        Phase.listening => kCyan,
        Phase.verifying => kAmber,
        Phase.thinking => kAmber,
        Phase.speaking => kCyan,
        Phase.error => kRed,
        _ => kCyan,
      };

  void _onTick(Duration now) {
    final int dt = (now - _last).inMicroseconds;
    _last = now;
    if (dt <= 0) return;
    final Assistant a = widget.a;
    _f.t += dt / 1000000.0;
    // لامّا مفيش حاجة بتحصل، مفيش داعي نرسم ٦٠ مرة في الثانية.
    final bool active = a.phase != Phase.idle ||
        a.hand != null ||
        a.faceBox != null ||
        a.awaitingConfirm;
    _tick++;
    if (!active && _tick % 4 != 0) return;
    _f
      ..level = a.micLevel
      ..phase = a.phase
      ..hand = a.hand
      ..face = a.faceBox
      ..faceOk = a.faceRecognized
      ..accent = accentFor(a.phase);
    _frames++;
    _f.fps = _frames * 1000 / (_fps.elapsedMilliseconds == 0 ? 1 : _fps.elapsedMilliseconds);
    _paint.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _paint.dispose();
    _type.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Assistant a = widget.a;
    return AnimatedBuilder(
      animation: a,
      builder: (BuildContext context, Widget? _) {
        final Color accent = accentFor(a.phase);
        return Scaffold(
          backgroundColor: const Color(0xFF03070E),
          body: Stack(
            children: <Widget>[
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    isComplex: true,
                    willChange: true,
                    painter: HudPainter(frame: _f, repaint: _paint),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 152,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: _StatusPanel(a: a, accent: accent),
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          IconButton(
                            onPressed: widget.onOpenSettings,
                            icon: const Icon(Icons.settings, color: kCyan),
                          ),
                          Text(
                            Persona.name,
                            style: const TextStyle(
                                color: kCyan,
                                fontSize: 18,
                                letterSpacing: 6,
                                fontWeight: FontWeight.w300),
                          ),
                          IconButton(
                            onPressed: widget.onOpenEnroll,
                            icon: const Icon(Icons.graphic_eq, color: kCyan),
                          ),
                        ],
                      ),
                    ),
                    if (a.ttsMissing)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: InkWell(
                          onTap: () => a.openTtsSettings(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: kAmber.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: kAmber.withValues(alpha: 0.5)),
                            ),
                            child: const Text(
                              'مفيش صوت عربي على الموبايل — الرد بيظهر على الشاشة بس. اضغط هنا تنزّل صوت عربي.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: kAmber, fontSize: 12, height: 1.5),
                            ),
                          ),
                        ),
                      ),
                    if (a.offline)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: InkWell(
                          onTap: () => a.openSpeechSettings(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: kAmber.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: kAmber.withValues(alpha: 0.5)),
                            ),
                            child: const Text(
                              'مفيش نت — التعرف على الكلام محتاج حزمة عربي أوفلاين. اضغط هنا تفتح إعدادات الكلام.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: kAmber, fontSize: 12, height: 1.5),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    if (a.awaitingConfirm)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          _pill(a.pendingTool != null ? 'نفّذ' : 'أيوه', kCyan, a.confirmYes),
                          const SizedBox(width: 12),
                          _pill(a.pendingTool != null ? 'إلغاء' : 'لأ', kRed, a.confirmNo),
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (_typeMode)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: TextField(
                          controller: _type,
                          autofocus: true,
                          style: const TextStyle(color: Colors.white),
                          textInputAction: TextInputAction.send,
                          decoration: const InputDecoration(
                            hintText: 'اكتب الأمر هنا',
                            hintStyle: TextStyle(color: Colors.white38),
                            enabledBorder: UnderlineInputBorder(
                                borderSide: BorderSide(color: kCyan)),
                            focusedBorder: UnderlineInputBorder(
                                borderSide: BorderSide(color: kCyan)),
                          ),
                          onSubmitted: (String v) {
                            _type.clear();
                            setState(() => _typeMode = false);
                            a.handleText(v);
                          },
                        ),
                      ),
                    if (a.attachments.isNotEmpty || a.attachNote.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Column(
                          children: <Widget>[
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: <Widget>[
                                for (final Attachment at in a.attachments)
                                  Container(
                                    padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
                                    decoration: BoxDecoration(
                                      color: kCyan.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                          color: kCyan.withValues(alpha: 0.45)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Flexible(
                                          child: Text(at.chipLabel,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 12)),
                                        ),
                                        InkWell(
                                          onTap: () => a.removeAttachment(at),
                                          child: const Padding(
                                            padding: EdgeInsets.all(4),
                                            child: Icon(Icons.close,
                                                size: 14, color: kCyan),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            if (a.attachNote.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(a.attachNote,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        color: kAmber, fontSize: 11, height: 1.5)),
                              ),
                          ],
                        ),
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        _round(Icons.mic, kCyan, () => a.armCommand()),
                        const SizedBox(width: 14),
                        _round(Icons.keyboard, kCyan,
                            () => setState(() => _typeMode = !_typeMode)),
                        const SizedBox(width: 14),
                        _round(Icons.photo_camera, kAmber, () => a.describeByTap()),
                        const SizedBox(width: 14),
                        _round(Icons.attach_file, kCyan, () => a.pickFiles()),
                        const SizedBox(width: 14),
                        _round(Icons.stop, kRed, () => a.stopSpeaking()),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pill(String label, Color c, Future<void> Function() onTap) => InkWell(
        onTap: () => onTap(),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: c.withValues(alpha: 0.8)),
            borderRadius: BorderRadius.circular(24),
            color: c.withValues(alpha: 0.08),
          ),
          child: Text(label, style: TextStyle(color: c, fontSize: 16)),
        ),
      );

  Widget _round(IconData i, Color c, VoidCallback onTap) => InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: c.withValues(alpha: 0.6)),
            color: c.withValues(alpha: 0.06),
          ),
          child: Icon(i, color: c, size: 24),
        ),
      );
}

/// لوحة الكلام: الحالة، اللي سمعه، والرد. تحت الكرة عشان تبان.
class _StatusPanel extends StatelessWidget {
  final Assistant a;
  final Color accent;
  const _StatusPanel({required this.a, required this.accent});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF03070E).withValues(alpha: 0.80),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withValues(alpha: 0.24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              a.statusAr,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: accent,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.5),
            ),
            if (a.heard.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('سمعت: "${a.heard}"',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 14, height: 1.5)),
              ),
            if (a.reply.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(a.reply,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16, height: 1.6)),
              ),
            if (a.visionCard != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _visionCardWidget(a.visionCard!),
              ),
          ],
        ),
      );

  /// كارت الصورة: صفوف قصيرة على الشاشة بدل فقرة كلام طويلة.
  Widget _visionCardWidget(VisionCard c) {
    final Color verdictColor = c.verdict.contains('مش مفيد')
        ? kRed
        : (c.verdict.contains('حسب') ? kAmber : Colors.greenAccent);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF07131F).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kCyan.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(c.name.isEmpty ? 'اللي في الصورة' : c.name,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ),
              if (c.isFood && c.verdict.trim().isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: verdictColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: verdictColor.withValues(alpha: 0.6)),
                  ),
                  child: Text(c.verdict,
                      style: TextStyle(
                          color: verdictColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          if (c.hasCalories)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: <Widget>[
                  const Text('السعرات',
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                  const SizedBox(width: 8),
                  Text(c.calories,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                  if (c.portion.trim().isNotEmpty)
                    Expanded(
                      child: Text('  ·  ${c.portion}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 11, height: 1.4)),
                    ),
                ],
              ),
            ),
          for (final VisionRow r in c.rows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 88,
                    child: Text(r.label,
                        style:
                            const TextStyle(color: Colors.white54, fontSize: 12)),
                  ),
                  Expanded(
                    child: Text(r.value,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 13, height: 1.5)),
                  ),
                ],
              ),
            ),
          if (c.line.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(c.line,
                  style: const TextStyle(color: kCyan, fontSize: 13, height: 1.5)),
            ),
          if (c.isFood)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('تقدير من صورة، مش قياس.',
                  style: TextStyle(color: Colors.white38, fontSize: 11)),
            ),
        ],
      ),
    );
  }
}

/// الحالة اللي الرسام بيقراها كل فريم. الكائن واحد وبيتعدّل، مش بيتعمل من أول
/// وجديد كل فريم.
class HudFrame {
  double t = 0;
  double level = 0;
  double fps = 0;
  Phase phase = Phase.idle;
  Color accent = kCyan;
  FaceDetection? face;
  bool faceOk = false;
  HandFrame? hand;
}

class HudPainter extends CustomPainter {
  final HudFrame frame;
  HudPainter({required this.frame, super.repaint});

  // كل الفرش والشيدرز بتتعمل مرة واحدة وبعدين بتتعاد استخدامها.
  // قبل كده كان كل فريم بيعمل ٣ شيدرز و٧٠+ كائن Paint — ده اللي كان بيبطّأ.
  Color _built = const Color(0x00000000);
  Size _builtSize = Size.zero;
  Paint _bg = Paint();
  Paint _glow = Paint();
  Paint _core = Paint();
  Paint _wave = Paint()
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round;
  Paint _tickPaint = Paint()..strokeWidth = 1.5;

  void _build(Color accent, Size size) {
    if (_built == accent && _builtSize == size) return;
    _built = accent;
    _builtSize = size;
    _bg = Paint()
      ..shader = RadialGradient(colors: <Color>[
        accent.withValues(alpha: 0.10),
        const Color(0xFF03070E),
      ], stops: const <double>[0, 0.85]).createShader(Offset.zero & size);
    _glow = Paint()
      ..shader = RadialGradient(colors: <Color>[
        accent.withValues(alpha: 0.35),
        accent.withValues(alpha: 0.0),
      ]).createShader(Rect.fromCircle(center: Offset.zero, radius: 1));
    _core = Paint()
      ..shader = RadialGradient(colors: <Color>[
        Colors.white.withValues(alpha: 0.95),
        accent.withValues(alpha: 0.55),
        accent.withValues(alpha: 0.05),
      ], stops: const <double>[0, 0.45, 1])
          .createShader(Rect.fromCircle(center: Offset.zero, radius: 1));
    _wave.color = accent.withValues(alpha: 0.55);
    _tickPaint.color = accent.withValues(alpha: 0.45);
  }

  @override
  bool shouldRepaint(HudPainter old) => false;

  @override
  void paint(Canvas canvas, Size size) {
    final double t = frame.t;
    final double level = frame.level;
    final Phase phase = frame.phase;
    final Color accent = frame.accent;
    final FaceDetection? face = frame.face;
    final bool faceOk = frame.faceOk;
    final HandFrame? hand = frame.hand;
    final double fps = frame.fps;
    _build(accent, size);
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = math.min(size.width, size.height) * 0.30;

    // خلفية
    canvas.drawRect(Offset.zero & size, _bg);

    final Paint thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = accent.withValues(alpha: 0.35);

    // حلقات ثابتة
    for (int i = 0; i < 3; i++) {
      canvas.drawCircle(c, r * (0.55 + i * 0.22), thin);
    }

    // أقواس دوارة
    for (int i = 0; i < 3; i++) {
      final double rot = t * 2 * math.pi * (i.isEven ? 1 : -1) * (0.4 + i * 0.25);
      final Paint p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: 0.75 - i * 0.15);
      final Rect rect = Rect.fromCircle(center: c, radius: r * (0.62 + i * 0.20));
      for (int k = 0; k < 3; k++) {
        canvas.drawArc(rect, rot + k * 2.09, 0.55, false, p);
      }
    }

    // علامات دقيقة
    for (int i = 0; i < 40; i++) {
      final double ang = t * 2 * math.pi * 0.15 + i * math.pi / 20;
      final double inner = r * 1.12;
      final double outer = r * (i % 5 == 0 ? 1.20 : 1.16);
      canvas.drawLine(
        c + Offset(math.cos(ang) * inner, math.sin(ang) * inner),
        c + Offset(math.cos(ang) * outer, math.sin(ang) * outer),
        _tickPaint,
      );
    }

    // الموجة الصوتية حوالين المركز: بتتفاعل مع مستوى الصوت
    final double base = r * 0.72;
    for (int i = 0; i < 44; i++) {
      final double ang = i * 2 * math.pi / 44 + t * 0.6;
      final double wobble = 0.55 + 0.45 * math.sin(t * 2 * math.pi * 2 + i * 0.7);
      final double amp = (phase == Phase.listening || phase == Phase.speaking)
          ? (6 + level * 34) * wobble
          : 3 + level * 6;
      final double len = amp * (0.5 + 0.5 * math.sin(i * 1.7 + t * 6));
      canvas.drawLine(
        c + Offset(math.cos(ang) * base, math.sin(ang) * base),
        c + Offset(math.cos(ang) * (base + len), math.sin(ang) * (base + len)),
        _wave,
      );
    }

    // الكرة المركزية
    final double pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 3);
    final double cr = r * (0.30 + 0.03 * pulse) + level * r * 0.10;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(cr * 1.6);
    canvas.drawCircle(Offset.zero, 1, _glow);
    canvas.restore();
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(cr);
    canvas.drawCircle(Offset.zero, 1, _core);
    canvas.restore();

    // الإيد + المجسم اللي بيطلع من الشاشة
    final HandFrame? hf = hand;
    if (hf != null && hf.hasData) {
      const List<List<int>> bones = <List<int>>[
        <int>[0, 1], <int>[1, 2], <int>[2, 3], <int>[3, 4],
        <int>[0, 5], <int>[5, 6], <int>[6, 7], <int>[7, 8],
        <int>[5, 9], <int>[9, 10], <int>[10, 11], <int>[11, 12],
        <int>[9, 13], <int>[13, 14], <int>[14, 15], <int>[15, 16],
        <int>[13, 17], <int>[17, 18], <int>[18, 19], <int>[19, 20],
        <int>[0, 17],
      ];
      final Paint bone = Paint()
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = kAmber.withValues(alpha: 0.85);
      for (final List<int> b in bones) {
        canvas.drawLine(
          Offset(hf.x(b[0]) * size.width, hf.y(b[0]) * size.height),
          Offset(hf.x(b[1]) * size.width, hf.y(b[1]) * size.height),
          bone,
        );
      }
      for (int i = 0; i < 21; i++) {
        canvas.drawCircle(
          Offset(hf.x(i) * size.width, hf.y(i) * size.height),
          i == 0 ? 4 : 2.4,
          Paint()..color = kAmber,
        );
      }
      // المجسم: بيدور مع زاوية الإيد، وبيكبر مع فتح الإيد ويصغر مع القفشة
      final double scale = (0.10 + hf.spread * 0.55) * math.min(size.width, size.height) * 0.5;
      final double rx = (hf.y(0) - hf.y(12)) * 3.0 + t * 0.4;
      final double ry = hf.roll + t * 0.6;
      _cube(canvas, c, scale, rx, ry, accent);
      final TextPainter hp = TextPainter(
        text: TextSpan(
          text: hf.fps > 0
              ? 'إيد ${hf.label} · ${hf.fps.toStringAsFixed(0)} fps'
              : 'إيد ${hf.label}',
          style: TextStyle(color: kAmber, fontSize: 12),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      hp.paint(canvas, Offset(12, size.height * 0.42));
    }

    // ريICLE على الوش
    final FaceDetection? f = face;
    if (f != null && f.found) {
      final double w = size.width;
      final double h = size.height;
      final double cw = f.w * w;
      final double ch = f.h * h;
      final double left = f.cx * w - cw / 2;
      final double top = f.cy * h - ch / 2;
      final Color fc = faceOk ? accent : kAmber;
      final Paint box = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = fc.withValues(alpha: 0.85);
      final double arm = math.min(cw, ch) * 0.22;
      // زوايا
      canvas.drawLine(Offset(left, top), Offset(left + arm, top), box);
      canvas.drawLine(Offset(left, top), Offset(left, top + arm), box);
      canvas.drawLine(Offset(left + cw, top), Offset(left + cw - arm, top), box);
      canvas.drawLine(Offset(left + cw, top), Offset(left + cw, top + arm), box);
      canvas.drawLine(Offset(left, top + ch), Offset(left + arm, top + ch), box);
      canvas.drawLine(Offset(left, top + ch), Offset(left, top + ch - arm), box);
      canvas.drawLine(Offset(left + cw, top + ch), Offset(left + cw - arm, top + ch), box);
      canvas.drawLine(Offset(left + cw, top + ch), Offset(left + cw, top + ch - arm), box);
      // دايرة دوارة حوالين الوش
      canvas.drawArc(
        Rect.fromCenter(center: Offset(left + cw / 2, top + ch / 2),
            width: cw * 1.25, height: cw * 1.25),
        t * 2 * math.pi, 1.2, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = fc.withValues(alpha: 0.55),
      );
      final TextPainter label = TextPainter(
        text: TextSpan(
          text: faceOk ? 'سامي' : 'وش مش معروف',
          style: TextStyle(color: fc, fontSize: 13, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      label.paint(canvas, Offset(left + cw / 2 - label.width / 2, top - 22));
    }

    // مؤشر FPS صغير (إثبات الإريحية)
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: '${fps.toStringAsFixed(0)} fps',
        style: TextStyle(color: accent.withValues(alpha: 0.35), fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width - 12, size.height - 16));
  }

  void _cube(Canvas canvas, Offset center, double scale, double rx, double ry, Color color) {
    const List<List<double>> v = <List<double>>[
      <double>[-1, -1, -1], <double>[1, -1, -1], <double>[1, 1, -1], <double>[-1, 1, -1],
      <double>[-1, -1, 1], <double>[1, -1, 1], <double>[1, 1, 1], <double>[-1, 1, 1],
    ];
    const List<List<int>> e = <List<int>>[
      <int>[0, 1], <int>[1, 2], <int>[2, 3], <int>[3, 0],
      <int>[4, 5], <int>[5, 6], <int>[6, 7], <int>[7, 4],
      <int>[0, 4], <int>[1, 5], <int>[2, 6], <int>[3, 7],
    ];
    final double cx = math.cos(rx), sx = math.sin(rx);
    final double cy = math.cos(ry), sy = math.sin(ry);
    final List<Offset> p = <Offset>[];
    for (final List<double> q in v) {
      final double x = q[0], y = q[1], z = q[2];
      final double x1 = x * cy - z * sy;
      final double z1 = x * sy + z * cy;
      final double y2 = y * cx - z1 * sx;
      final double z2 = y * sx + z1 * cx;
      final double f = 4.0 / (4.0 + z2);
      p.add(Offset(center.dx + x1 * f * scale, center.dy + y2 * f * scale));
    }
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..color = color.withValues(alpha: 0.9);
    for (final List<int> ed in e) {
      canvas.drawLine(p[ed[0]], p[ed[1]], line);
    }
    for (final Offset o in p) {
      canvas.drawCircle(o, 2.2, Paint()..color = color);
    }
  }

}
