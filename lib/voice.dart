import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Words from the microphone, by the phone's own recognition.
class Ear {
  static final _speech = SpeechToText();
  static void Function()? _ended;

  /// 0 to 1: how loud it is.
  static final level = ValueNotifier<double>(0);

  /// False: the phone has no recognition, or it isn't allowed.
  static Future<bool> listen({
    required void Function(String words) heard,
    required void Function() ended,
  }) async {
    _ended = ended;
    void end([Object? _]) {
      final f = _ended;
      _ended = null;
      level.value = 0;
      f?.call();
    }

    try {
      final ok = await _speech.initialize(
        onError: end,
        onStatus: (s) {
          if (s == SpeechToText.doneStatus) end();
        },
      );
      if (!ok) return false;
      double low = 0, high = 1;
      await _speech.listen(
        onResult: (r) => heard(r.recognizedWords),
        // The systems count differently: from the quietest to the loudest so far.
        onSoundLevelChange: (v) {
          if (v < low) low = v;
          if (v > high) high = v;
          level.value = ((v - low) / (high - low)).clamp(0, 1);
        },
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          pauseFor: const Duration(seconds: 6),
          listenFor: const Duration(minutes: 5),
        ),
      );
      return true;
    } catch (e) {
      debugPrint('No speech recognition: $e');
      _ended = null;
      return false;
    }
  }

  static Future<void> stop() => _speech.stop();
}

/// Reads a reply aloud, with the phone's own voice.
class Mouth {
  static const _channel = MethodChannel('terminalvibe/speak');

  /// The key of what is being read. Null: silence.
  static final reading = ValueNotifier<String?>(null);

  static Future<bool> toggle(String key, String text) async {
    try {
      if (reading.value == key) {
        await stop();
        return true;
      }
      _channel.setMethodCallHandler((c) async {
        // One that was replaced by the next says so, too.
        if (c.method == 'done' && c.arguments == reading.value) {
          reading.value = null;
        }
      });
      reading.value = key;
      await _channel.invokeMethod<void>('speak', {
        'id': key,
        'text': spoken(text),
      });
      return true;
    } catch (e) {
      debugPrint('Can’t read aloud: $e');
      reading.value = null;
      return false;
    }
  }

  static Future<void> stop() async {
    reading.value = null;
    await _channel.invokeMethod<void>('stop');
  }
}

/// Without the marks nobody wants to hear, and code only named.
@visibleForTesting
String spoken(String markdown) => markdown
    .replaceAll(RegExp(r'```[\s\S]*?(```|$)'), ' (code) ')
    .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'https?://\S+'), 'link')
    .replaceAll(RegExp(r'^\s*\|?[\s:|-]+\|[\s:|-]*$', multiLine: true), '')
    .replaceAll('|', ', ')
    .replaceAll(RegExp(r'^\s*(#{1,6}|>|[-*+])\s+', multiLine: true), '')
    .replaceAll(RegExp(r'[*`~]|__'), '')
    .replaceAll(RegExp(r'\n{2,}'), '\n')
    .trim();
