import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Voice notes: record (AAC, small size for sending) and play back base64 audio.
class VoiceNotes {
  static final AudioRecorder _rec = AudioRecorder();
  static final AudioPlayer player = AudioPlayer();
  static final ValueNotifier<String?> playing = ValueNotifier<String?>(null);
  static bool _init = false;
  static const int maxSeconds = 90;

  static void _ensure() {
    if (_init) return;
    _init = true;
    player.onPlayerComplete.listen((_) => playing.value = null);
  }

  static Future<bool> start() async {
    try {
      if (!await _rec.hasPermission()) return false;
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/shx_rec_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _rec.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 24000, sampleRate: 16000, numChannels: 1),
        path: path,
      );
      return true;
    } catch (e) {
      debugPrint('record error: $e');
      return false;
    }
  }

  /// Stops recording and returns the base64 audio (or null).
  static Future<String?> stop() async {
    try {
      final path = await _rec.stop();
      if (path == null) return null;
      final f = File(path);
      if (!await f.exists()) return null;
      final bytes = await f.readAsBytes();
      if (bytes.isEmpty) return null;
      return base64Encode(bytes);
    } catch (e) {
      debugPrint('stop error: $e');
      return null;
    }
  }

  static Future<void> cancel() async {
    try {
      await _rec.stop();
    } catch (_) {}
  }

  /// Plays base64 audio; [key] identifies the note (for the playing indicator / cache).
  static Future<void> play(String b64, String key) async {
    _ensure();
    try {
      if (playing.value == key) {
        await player.stop();
        playing.value = null;
        return;
      }
      final dir = await getTemporaryDirectory();
      final safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
      final f = File('${dir.path}/shx_vn_$safe.m4a');
      if (!await f.exists()) await f.writeAsBytes(base64Decode(b64), flush: true);
      await player.stop();
      playing.value = key;
      await player.play(DeviceFileSource(f.path));
    } catch (e) {
      debugPrint('play error: $e');
      playing.value = null;
    }
  }

  static Future<void> stopPlay() async {
    try {
      await player.stop();
    } catch (_) {}
    playing.value = null;
  }

  /// Approximate duration (seconds) of a 24 kbps AAC note from its base64 size.
  static int approxSeconds(String b64) => ((b64.length * 3 / 4) / 3000).round().clamp(1, 600);
}
