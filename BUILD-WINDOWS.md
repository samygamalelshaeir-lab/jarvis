# بناء جارفيس على ويندوز / Building on Windows

التطبيق كود واحد لـFlutter، وبيتبني على ويندوز من نفس الريبو.
The app is one Flutter codebase and builds for Windows from the same repo.

## الخطوات / Steps

```powershell
flutter config --enable-windows-desktop
flutter doctor
flutter pub get
flutter build windows --release
```

الناتج / Output:

```
build\windows\x64\runner\Release\jarvis.exe
```

لو عايز تشغله من غير بناء / To run without building:

```powershell
flutter run -d windows
```

محتاج Visual Studio 2022 مع "Desktop development with C++" وFlutter 3.50 أو أحدث.
Requires Visual Studio 2022 with "Desktop development with C++", and Flutter 3.50+.

## إيه اللي بيشتغل على ويندوز وإيه اللي لأ / What works

كل حاجة Dart بتشتغل زي ما هي: واجهة الهولوجرام، تحليل الأوامر، الحاسبة، الملاحظات،
الطقس (Open-Meteo)، والموديل (Gemini) لو المفتاح متظبط.

كل نداءات النظام بتعدي من قناة واحدة اسمها `jarvis/native`:

| method | Android | Windows |
|---|---|---|
| `recordPcm` | AudioRecord | **ناقص** |
| `captureFrame` | Camera | **ناقص** |
| `detectFace` | FaceDetector | **ناقص** |
| `setAlarm` / `setTimer` | AlarmManager | **ناقص** |
| `openApp` | PackageManager | **ناقص** |
| `dial` | ACTION_DIAL | **ناقص** |
| `torch` / `volume` / `battery` | Android APIs | **ناقص** |

كل نداء ملفوف في try/catch، فالتطبيق بيبني ويفتح على ويندوز، واللي مش متنفذ
بيقول للمستخدم إنه مش متاح بدل ما يهنج أو يدّعي إنه عمل حاجة.

All native calls go through the single channel `jarvis/native` and every call is
wrapped in try/catch, so the app compiles and runs on Windows and reports the
missing capability instead of crashing or pretending.

## المطلوب لإكمال ويندوز / What is left for Windows

1. `windows/runner` implementation of the same method names (C++ or Dart FFI):
   - `openApp` → `ShellExecuteW`
   - `closeWindow` → `WM_CLOSE` to the focused window
   - `shutdown` → `shutdown /s /t 0` **only after confirmation**
   - `showPicture` → open an image full screen
2. Speech: `speech_to_text` و`flutter_tts` لهم دعم ويندوز، بس لازم تتأكد إن
   حزمة الصوت العربي متسطبة في ويندوز (Settings → Time & Language → Speech).
3. الميكروفون والكاميرا على ويندوز محتاجين نفس النداءات في `recordPcm` و`captureFrame`.
