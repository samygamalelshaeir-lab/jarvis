import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// كل حاجة سرية بتتخزن في secure storage بتاع الجهاز، مش في الريبو ولا في الـAPK.
class Store {
  static const FlutterSecureStorage _sec = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const String kGeminiKey = 'gemini_api_key';
  static const String kModel = 'gemini_model';
  static const String kPin = 'app_pin';
  static const String kVoiceprint = 'voiceprint_v1';
  static const String kFaceprint = 'faceprint_v1';

  static Future<String?> secret(String k) async {
    try {
      return await _sec.read(key: k);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setSecret(String k, String v) async {
    try {
      await _sec.write(key: k, value: v);
    } catch (_) {}
  }

  static Future<void> clearSecret(String k) async {
    try {
      await _sec.delete(key: k);
    } catch (_) {}
  }

  static Future<String> model() async => (await secret(kModel)) ?? 'gemini-3.5-flash-lite';

  static Future<bool> hasBrain() async {
    final String? k = await secret(kGeminiKey);
    return k != null && k.trim().isNotEmpty;
  }

  static Future<void> setVoiceprint(List<double> v) => setSecret(kVoiceprint, jsonEncode(v));

  static Future<List<double>?> voiceprint() async {
    final String? s = await secret(kVoiceprint);
    if (s == null) return null;
    try {
      final List<dynamic> l = jsonDecode(s) as List<dynamic>;
      return l.map((dynamic e) => (e as num).toDouble()).toList();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> hasVoiceprint() async => (await voiceprint()) != null;

  static Future<void> setFaceprint(List<double> v) => setSecret(kFaceprint, jsonEncode(v));

  static Future<List<double>?> faceprint() async {
    final String? s = await secret(kFaceprint);
    if (s == null) return null;
    try {
      final List<dynamic> l = jsonDecode(s) as List<dynamic>;
      return l.map((dynamic e) => (e as num).toDouble()).toList();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> hasFaceprint() async => (await faceprint()) != null;

  static Future<List<String>> notes() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    return p.getStringList('notes') ?? <String>[];
  }

  static Future<void> addNote(String n) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final List<String> l = p.getStringList('notes') ?? <String>[];
    l.insert(0, n);
    await p.setStringList('notes', l);
  }

  static Future<bool> flag(String k, bool def) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    return p.getBool(k) ?? def;
  }

  static Future<void> setFlag(String k, bool v) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    await p.setBool(k, v);
  }

  static Future<String> str(String k, String def) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    return p.getString(k) ?? def;
  }

  static Future<void> setStr(String k, String v) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    await p.setString(k, v);
  }

  static Future<double> dbl(String k, double def) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    return p.getDouble(k) ?? def;
  }

  static Future<void> setDbl(String k, double v) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    await p.setDouble(k, v);
  }

  static const String kVoiceGate = 'voice_gate';
  static const String kConfirm = 'confirm_destructive';
  static const String kThreshold = 'verify_threshold';
  static const String kCity = 'city';
  static const String kFaceMode = 'face_mode';
  static const String kHandMode = 'hand_mode';
  static const String kFolderName = 'allowed_folder_name';
  static const String kVoiceGender = 'voice_gender';
  static const String kVoiceName = 'voice_name';
  static const String kRate = 'tts_rate';
  static const String kPitch = 'tts_pitch';
  static const String kOwnerName = 'owner_name';
  static const String kPendingName = 'pending_name_ask';
  static const String kBgListen = 'bg_listen';
  static const String kVoiceprintAt = 'voiceprint_at';
}
