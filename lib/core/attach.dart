/// ملف بيختاره المستخدم من تليفونه. بيتنسخ في مساحة التطبيق المؤقتة،
/// ومش بيتبعت لأي حاجة غير لما هو يبعت الرسالة بنفسه.
class Attachment {
  final String name;
  final String mime;
  final String path;
  final int size;
  final int durationMs;

  const Attachment({
    required this.name,
    required this.mime,
    required this.path,
    required this.size,
    required this.durationMs,
  });

  factory Attachment.fromMap(Map<dynamic, dynamic> m) => Attachment(
        name: (m['name'] ?? 'ملف').toString(),
        mime: (m['mime'] ?? '').toString(),
        path: (m['path'] ?? '').toString(),
        size: (m['size'] as num?)?.toInt() ?? 0,
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
      );

  bool get isImage => mime.startsWith('image/');
  bool get isPdf => mime == 'application/pdf';
  bool get isAudio => mime.startsWith('audio/');
  bool get isVideo => mime.startsWith('video/');
  bool get supported => isImage || isPdf || isAudio || isVideo;

  String get kindLabel => isImage
      ? 'صورة'
      : isPdf
          ? 'PDF'
          : isAudio
              ? 'تسجيل صوتي'
              : isVideo
                  ? 'فيديو'
                  : (mime.isEmpty ? 'ملف' : mime);

  String get sizeLabel => size >= 1048576
      ? '${(size / 1048576).toStringAsFixed(1)} ميجا'
      : '${(size / 1024).round()} كيلو';

  String get durationLabel {
    if (durationMs <= 0) return '';
    final int s = (durationMs / 1000).round();
    return s >= 60
        ? '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')} د'
        : '$s ثانية';
  }

  String get chipLabel {
    final String dur = durationLabel.isEmpty ? '' : ' · $durationLabel';
    return '$name · $kindLabel · $sizeLabel$dur';
  }

  /// حدود الإرسال. جوجل بتقبل حوالي ٢٠ ميجا في الطلب الواحد، فسايبين هامش.
  static const int maxImage = 8 * 1024 * 1024;
  static const int maxPdf = 15 * 1024 * 1024;
  static const int maxAudioBytes = 8 * 1024 * 1024;
  static const int maxAudioMs = 60 * 1000;
  static const int maxVideoBytes = 12 * 1024 * 1024;
  static const int maxVideoMs = 30 * 1000;
  static const int maxTotal = 18 * 1024 * 1024;

  /// سبب الرفض بالعربي، أو null لو الملف مقبول.
  String? rejectReason() {
    if (!supported) {
      return '«$name» نوعه ($mime) مش من الأنواع اللي بقراها. الأنواع: صورة، PDF، تسجيل صوتي، فيديو.';
    }
    if (isImage && size > maxImage) {
      return 'الصورة «$name» أكبر من ٨ ميجا ($sizeLabel). صغّرها وجرب تاني.';
    }
    if (isPdf && size > maxPdf) {
      return 'الـPDF «$name» أكبر من ١٥ ميجا ($sizeLabel). قسّمه وجرب تاني.';
    }
    if (isAudio) {
      if (durationMs > maxAudioMs) {
        return 'التسجيل «$name» أطول من دقيقة ($durationLabel). قصّره وجرب تاني.';
      }
      if (size > maxAudioBytes) {
        return 'التسجيل «$name» أكبر من ٨ ميجا ($sizeLabel).';
      }
    }
    if (isVideo) {
      if (durationMs > maxVideoMs) {
        return 'الفيديو «$name» أطول من ٣٠ ثانية ($durationLabel). قصّره وجرب تاني.';
      }
      if (size > maxVideoBytes) {
        return 'الفيديو «$name» أكبر من ١٢ ميجا ($sizeLabel).';
      }
    }
    return null;
  }
}
