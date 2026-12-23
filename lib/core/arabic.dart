/// تطبيع النص العربي: التشكيل، الهمزات، التاء المربوطة، الأرقام العربية.
class Ar {
  static String normalize(String s) {
    var t = s.toLowerCase().trim();
    t = t.replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '');
    t = t.replaceAll('أ', 'ا').replaceAll('إ', 'ا').replaceAll('آ', 'ا');
    t = t.replaceAll('ى', 'ي').replaceAll('ة', 'ه').replaceAll('ؤ', 'و').replaceAll('ئ', 'ي');
    t = t.replaceAll(RegExp(r'[^\w\s\u0600-\u06FF%+\-*/^=.]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ');
    return t.trim();
  }

  static String digitsToLatin(String s) {
    const Map<String, String> m = {
      '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
      '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9'
    };
    var t = s;
    m.forEach((k, v) => t = t.replaceAll(k, v));
    return t;
  }

  static const List<String> _days = <String>[
    'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'
  ];
  static const List<String> _months = <String>[
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
  ];

  static String dayName(DateTime d) => _days[d.weekday - 1];

  static String clock(DateTime d) {
    final int h24 = d.hour;
    final int h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    final String m = d.minute.toString().padLeft(2, '0');
    final String suffix = h24 < 12 ? 'الصبح' : (h24 < 17 ? 'بعد الظهر' : 'بالليل');
    return '$h12:$m $suffix';
  }

  static String date(DateTime d) => '${dayName(d)} ${d.day} ${_months[d.month - 1]}';

  static String num(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(2);
  }
}
