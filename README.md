# Jarvis

An Arabic voice assistant that runs on the phone itself. Say «جارفيس», it checks your
voiceprint, and it carries the command out on the device: alarm, timer, note,
calculation, torch, call, weather. Add a Gemini key and it also holds a conversation,
reads the camera, and calls a small set of tools on the phone. Flutter, Android, with a
partial Windows build.

Who it is for: someone who wants an assistant in Egyptian Arabic that works without an
account and without a key for the everyday commands, and who would rather hear "I
cannot do that" than a confident answer that is wrong.

<img src="web/icons/Icon-512.png" width="120" alt="The app icon">

*The icon the build ships with. There is no screenshot of the HUD in this repository
yet.*

## Download

1. Open <https://github.com/samygamalelshaeir-lab/jarvis/releases/latest>
2. Download `jarvis-120-arm64.apk` from the Assets section.
3. Open the file on the phone and allow installing from this source when Android asks.
   It is not on Google Play.

Android 7 (API 24) or newer, arm64.

## What it does

- **Wake word and voiceprint.** «جارفيس» or «يا جارفيس» starts it, then a voiceprint
  check runs before it acts.
- **Commands with no key and no internet:** time, date, alarm, timer, note, notes list,
  calculation, open an app, call, message, battery, torch, volume, wifi, bluetooth,
  stop, help, and the small talk around them (greeting, who are you, what can you do).
  Weather is the one that needs a connection, from Open-Meteo.
- **Optional Gemini.** The key goes in Settings and is kept encrypted on the phone.
  Without a key the local parser handles everything above, and a general question is
  answered with one honest line saying the key is needed.
- **Tools on the phone.** With a key, the model picks from six tools and the app
  executes them: open an installed app, search your notes, answer from your notes, find
  a file by name in the one folder you allowed, open that file, set a reminder.
- **«إيه دي؟» (what is this).** A camera frame goes to the model and comes back as an
  Arabic card: the verdict, the quantity it assumed, rough calories, and the line
  «تقدير من صورة، مش قياس» (an estimate from a picture, not a measurement).
- **Attachments.** The paperclip picks an image, PDF, audio recording or video from the
  phone, several at a time. A chip shows the name, type, size and duration, and an X
  removes it before sending. Caps: image 8 MB, PDF 15 MB, audio 1 minute, video 30
  seconds, 18 MB in total. The file stays on the phone until you press send.
- **Face recognition, optional.** Enroll once and the HUD greets you by name.
- **Hand tracking.** 21 MediaPipe landmarks and a 3D object that turns with your hand,
  with the measured frame rate on the screen. It is a snapshot about every 0.8 seconds,
  not smooth video.
- **Background listening.** A foreground service keeps the wake word alive with the
  screen off, and gives the microphone back to the screen when the screen is in front.
- **Diagnostics.** Service state, how many times it started and how many times it died
  without being asked, the last microphone error with its code and time, the Android
  version, the permissions, and a button that tests background listening step by step.
- **Measured latency.** The settings screen shows the median and p90 of the last runs,
  on your phone, not a number from my machine.

## What it will not do

- Nothing that changes the phone runs on a low-confidence parse. It asks one question
  first.
- An action that changes state is shown as the text it heard and waits for a tap on
  «نفّذ» whenever the parse is below 0.95 confidence. The toggle is in Settings and is
  on by default.
- When an action fails it says it failed and why. It never reports success it did not
  get.
- A model answer is spoken as a model answer, not as a confirmed fact.
- Voiceprint and face recognition are a convenience, not security: a recording or a
  photo can get past them. There is an optional PIN.

## Build and run

Android:

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64
```

For development on a connected phone:

```bash
flutter run
```

Windows: see [BUILD-WINDOWS.md](BUILD-WINDOWS.md). Every native call goes through one
channel, `jarvis/native`, and on Windows most of those methods are not implemented yet,
so the app compiles and opens there and reports the missing capability instead of
crashing. What works on Windows is everything written in Dart: the HUD, the command
parser, the calculator, notes, weather, and the model if a key is set.

## Tests

```bash
flutter test
```

- `test/intent_test.dart` measures the Arabic parser on sentences written the way I
  speak, and records how long it takes.
- `test/generalisation_test.dart` runs phrasings written after the parser was tuned, so
  it measures generalisation and not memorising.
- `test/offline_commands_test.dart` runs a fixed list of 60 Arabic and 40 English
  commands with no key and no network.
- `test/live_probe_test.dart` runs against the real Gemini API, and only when
  `GEMINI_KEY_FILE` points to a key file.

## Stack

Flutter and Dart. `speech_to_text` for recognition, `flutter_tts` for speech,
`flutter_secure_storage` for the key, `shared_preferences` for settings, `path_provider`
and `archive` for files. The Android side is Kotlin behind a single method channel,
`jarvis/native`: AudioRecord, Camera, FaceDetector, AlarmManager, PackageManager, and a
foreground service for the wake word. The model is the Gemini API, and only when you
add a key.

## Layout

```
lib/persona.dart            the assistant's character and wording
lib/core/arabic.dart        Arabic text normalisation
lib/core/intent.dart        command parsing, the calculator, confidence
lib/core/actions.dart       carrying the commands out
lib/core/brain.dart         Gemini, images, files
lib/core/agent.dart         the tool loop: model asks, app executes
lib/core/tools.dart         the six tools the model may call
lib/core/voiceprint.dart    voiceprint (MFCC) and raw recording
lib/core/faceprint.dart     face recognition
lib/core/attach.dart        attachments and their caps
lib/core/hand.dart          21 hand landmarks and the object that follows them
lib/core/assistant.dart     the state machine: wake, check, listen, act, speak
lib/core/store.dart         encrypted storage and settings
lib/core/latency.dart       latency measurement
lib/ui/hud.dart             the hologram screen
lib/ui/settings.dart        settings, enrollment, diagnostics
android/.../MainActivity.kt the jarvis/native channel
```

## Known limits

- **No offline Arabic speech model.** Recognition uses the Android speech engine, which
  needs either an installed Arabic pack or a connection. `lib/core/model_download.dart`
  is a complete resumable downloader for a Vosk model, but it is not wired to the app:
  the smallest usable Arabic models are 158 MB (Tunisian) and 318 MB (standard), and
  that is a large download for a quality that is below the Android engine on Egyptian
  Arabic.
- **Windows is partial.** Torch, camera capture, face detection, alarms and timers,
  opening apps, dialing and microphone capture are not implemented there.
- **The conversation and the six tools need a Gemini key.** Without one the app is a
  local command assistant and nothing more.
- **Weather needs a connection.**
- **Voiceprint and face are not security.**
- **Android arm64 only**, and there is no store listing, so the APK is installed by
  hand.
- **Hand tracking frame rate** depends on the phone. The number on screen is the real
  measured one for that phone.

## Privacy

- The Gemini key is stored with `flutter_secure_storage`, encrypted on the device.
- Notes, settings, voiceprint and face samples stay on the phone.
- The file tools can see only the one folder you choose in Settings.
- Nothing leaves the phone except the request to Gemini when a key is set and you send
  something: the text of the request, an attachment you picked, or a camera frame for
  «إيه دي؟».

## Licence

MIT, see [LICENSE](LICENSE). © 2026 Samy Gamal.

## How to reach me

Any question, problem or suggestion: open an issue in this repository, or reach me on
GitHub at [@samygamalelshaeir-lab](https://github.com/samygamalelshaeir-lab) or on
[LinkedIn](https://www.linkedin.com/in/samy-gamal-elshaeir-181b48357).

## About me

I am Samy Gamal, a computer science student at King Salman International University,
third year, graduating 2028. I build small apps end to end, from the idea to the version
people download, and I work in Python and Flutter.

I am looking for an internship in Flutter, web or security, remote or in Egypt.
