// ملاحظة مهمة — الكود ده مش موصّل بالتطبيق عن قصد.
//
// السبب: مفيش موديل عربي صغير لـVosk. الموديل العام الوحيد ٣١٨ ميجا فصحى
// (WER 16.4 على MGB-2)، والبديل الصغير ١٥٨ ميجا تونسي مش مصري. التطبيق
// بيستخدم محرك أندرويد بدلهم، ولو مفيش حزمة عربي أوفلاين على التليفون
// التطبيق بيقول للمستخدم ينزّلها من إعدادات الكلام (مجاني وصغير وأدق في المصري).
//
// سايبين التنزيل ده هنا لو احتاجناه يوم: بيكمّل من حيث وقف (Range) وبيعرض الحجم.
// ما توصّلوش من غير قرار جديد.
import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// تنزيل موديل الصوت الأوفلاين مرة واحدة، مع إكمال من حيث وقف
/// لو النت قطع (Range requests)، وحجم معروف قبل ما يبدأ.
class ModelDownload {
  /// الموديل العربي الوحيد العام اللي Vosk بينشره (فصحى، مش مصري).
  /// الحجم الحقيقي من صفحة Vosk: ٣١٨ ميجا.
  static const String url =
      'https://alphacephei.com/vosk/models/vosk-model-ar-mgb2-0.4.zip';
  static const int sizeBytes = 318 * 1024 * 1024;

  static String get sizeLabel => '${(sizeBytes / (1024 * 1024)).round()} ميجا';

  static Future<Directory> _dir() async {
    final Directory d = await getApplicationSupportDirectory();
    final Directory m = Directory('${d.path}/vosk');
    if (!await m.exists()) await m.create(recursive: true);
    return m;
  }

  static Future<File> _partFile() async => File('${(await _dir()).path}/ar.zip.part');
  static Future<Directory> modelDir() async => Directory('${(await _dir()).path}/ar');

  static Future<bool> isInstalled() async => (await modelDir()).exists();

  /// بيبدأ أو بيكمّل التنزيل. بيرجع مسار الملف الكامل.
  static Future<File> download({void Function(int received, int total)? onProgress}) async {
    final File part = await _partFile();
    int have = await part.exists() ? await part.length() : 0;
    final http.Client client = http.Client();
    try {
      final http.Request req = http.Request('GET', Uri.parse(url));
      if (have > 0) req.headers['Range'] = 'bytes=$have-';
      final http.StreamedResponse res = await client.send(req);
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw Exception('الخادم رفض (${res.statusCode})');
      }
      final int total = res.contentLength == null
          ? sizeBytes
          : (res.statusCode == 206 ? have + res.contentLength! : res.contentLength!);
      final IOSink sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      int received = have;
      await for (final List<int> chunk in res.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      return part;
    } finally {
      client.close();
    }
  }

  /// تنزيل + فك الضغط. الموديل بينفك في مجلد واحد جوه داتا التطبيق.
  static Future<void> install({void Function(int received, int total)? onProgress}) async {
    final File zip = await download(onProgress: onProgress);
    final List<int> bytes = await zip.readAsBytes();
    final Archive arch = ZipDecoder().decodeBytes(bytes);
    final Directory target = await modelDir();
    if (await target.exists()) await target.delete(recursive: true);
    await target.create(recursive: true);
    for (final ArchiveFile f in arch) {
      if (!f.isFile) continue;
      // الموديل جاي جوه فولدر واحد: بنشيل أول جزء من المسار.
      final List<String> parts = f.name.split('/');
      final String rel = parts.length > 1 ? parts.sublist(1).join('/') : f.name;
      if (rel.isEmpty) continue;
      final File out = File('${target.path}/$rel');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(f.content as List<int>);
    }
    if (await zip.exists()) await zip.delete();
  }

  static Future<void> delete() async {
    final Directory m = await modelDir();
    if (await m.exists()) await m.delete(recursive: true);
    final File p = await _partFile();
    if (await p.exists()) await p.delete();
  }
}
