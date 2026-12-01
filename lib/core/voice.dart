import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'store.dart';

/// Offline text-to-speech (device engine) + speech recognition wrapper.
class Voice {
  static final FlutterTts tts = FlutterTts();
  static final SpeechToText stt = SpeechToText();
  static bool _sttReady = false;
  static final ValueNotifier<bool> listening = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> speaking = ValueNotifier<bool>(false);
  static String lastError = '';

  /// Word-progress callback used by the read-along (karaoke) reader.
  static void Function(int start, int end)? onProgress;

  static Future<void> init() async {
    try {
      await tts.awaitSpeakCompletion(true);
      await tts.setLanguage(Store.accent);
      await tts.setSpeechRate(Store.rate);
      await tts.setPitch(1.0);
      tts.setStartHandler(() => speaking.value = true);
      tts.setCompletionHandler(() {
        speaking.value = false;
      });
      tts.setCancelHandler(() => speaking.value = false);
      tts.setErrorHandler((dynamic _) => speaking.value = false);
      tts.setProgressHandler((String text, int start, int end, String word) {
        final f = onProgress;
        if (f != null) f(start, end);
      });
    } catch (_) {}
  }

  static Future<void> say(String text, {double? rate}) async {
    try {
      await tts.stop();
      await tts.setLanguage(Store.accent);
      await tts.setSpeechRate(rate ?? Store.rate);
      await tts.speak(text);
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await tts.stop();
    } catch (_) {}
  }

  static Future<bool> ensureStt() async {
    if (_sttReady) return true;
    try {
      _sttReady = await stt.initialize(
        onError: (e) {
          lastError = e.errorMsg;
          listening.value = false;
        },
        onStatus: (s) {
          listening.value = s == 'listening';
        },
      );
    } catch (e) {
      lastError = e.toString();
      _sttReady = false;
    }
    return _sttReady;
  }

  /// Listen to English speech. [onResult] receives partial and final text.
  static Future<bool> listen(void Function(String words, bool isFinal) onResult,
      {Duration listenFor = const Duration(seconds: 20), Duration pauseFor = const Duration(seconds: 3)}) async {
    final ok = await ensureStt();
    if (!ok) return false;
    await stop();
    try {
      await stt.listen(
        onResult: (SpeechRecognitionResult r) => onResult(r.recognizedWords, r.finalResult),
        listenFor: listenFor,
        pauseFor: pauseFor,
        localeId: Store.accent == 'en-GB' ? 'en_GB' : 'en_US',
      );
      listening.value = true;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  static Future<void> stopListening() async {
    try {
      await stt.stop();
    } catch (_) {}
    listening.value = false;
  }
}
