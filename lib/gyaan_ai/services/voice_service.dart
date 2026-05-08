import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Speech and voice helpers for GyaanAi.
///
/// **Output (TTS) is offline-first**: Android's Google TTS engine includes a
/// Nepali voice that runs on-device once the language pack is installed. If
/// the device only has English available, we fall back to English playback so
/// the speaker button never silently fails.
///
/// **Input (STT) is platform-mediated**: on Android the recognizer typically
/// requires network for high-quality Nepali transcription. We surface that
/// caveat in the UI rather than pretending the whole pipeline is offline.
class VoiceService {
  VoiceService();

  final FlutterTts _tts = FlutterTts();
  final stt.SpeechToText _stt = stt.SpeechToText();

  bool _ttsReady = false;
  bool _sttReady = false;
  bool _ttsHasNepali = false;
  bool _isSpeaking = false;
  bool _isListening = false;

  final _stateController = StreamController<VoiceState>.broadcast();
  Stream<VoiceState> get stateStream => _stateController.stream;

  bool get isSpeaking => _isSpeaking;
  bool get isListening => _isListening;
  bool get hasNepaliVoice => _ttsHasNepali;
  bool get sttReady => _sttReady;

  /// Idempotent. Call once before first use; subsequent calls short-circuit.
  Future<void> initialize() async {
    if (!_ttsReady) await _initTts();
    if (!_sttReady) await _initStt();
  }

  Future<void> _initTts() async {
    try {
      // Probe languages and prefer Nepali. If unavailable, the model still
      // speaks in English — better than a dead button.
      final languages = await _tts.getLanguages;
      _ttsHasNepali = languages is List &&
          languages.any((l) => '$l'.toLowerCase().startsWith('ne'));

      if (_ttsHasNepali) {
        final ok = await _tts.isLanguageAvailable('ne-NP');
        if (ok != true) _ttsHasNepali = false;
      }

      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);

      _tts.setStartHandler(() {
        _isSpeaking = true;
        _stateController.add(VoiceState.speaking);
      });
      _tts.setCompletionHandler(() {
        _isSpeaking = false;
        _stateController.add(VoiceState.idle);
      });
      _tts.setCancelHandler(() {
        _isSpeaking = false;
        _stateController.add(VoiceState.idle);
      });
      _tts.setErrorHandler((msg) {
        debugPrint('VoiceService: TTS error $msg');
        _isSpeaking = false;
        _stateController.add(VoiceState.idle);
      });

      _ttsReady = true;
      debugPrint('VoiceService: TTS ready (Nepali=$_ttsHasNepali)');
    } catch (e) {
      debugPrint('VoiceService: TTS init failed: $e');
    }
  }

  Future<void> _initStt() async {
    try {
      final granted = await _ensureMicPermission();
      if (!granted) {
        debugPrint('VoiceService: Mic permission denied');
        _sttReady = false;
        return;
      }
      _sttReady = await _stt.initialize(
        onError: (e) {
          debugPrint('VoiceService: STT error: $e');
          _isListening = false;
          _stateController.add(VoiceState.idle);
        },
        onStatus: (s) {
          debugPrint('VoiceService: STT status: $s');
          if (s == 'notListening' || s == 'done') {
            _isListening = false;
            _stateController.add(VoiceState.idle);
          }
        },
      );
    } catch (e) {
      debugPrint('VoiceService: STT init failed: $e');
      _sttReady = false;
    }
  }

  Future<bool> _ensureMicPermission() async {
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;
    final result = await Permission.microphone.request();
    return result.isGranted;
  }

  /// Speak [text]. Picks the language from [preferNepali] when the script
  /// is ambiguous; otherwise auto-detects Devanagari for Nepali playback.
  Future<void> speak(String text, {bool preferNepali = false}) async {
    if (!_ttsReady) await initialize();
    final clean = _stripForSpeech(text);
    if (clean.isEmpty) return;

    final wantNepali = preferNepali || _looksLikeNepali(clean);
    final locale = (wantNepali && _ttsHasNepali) ? 'ne-NP' : 'en-US';
    try {
      await _tts.stop();
      await _tts.setLanguage(locale);
      await _tts.speak(clean);
    } catch (e) {
      debugPrint('VoiceService: speak failed: $e');
      _isSpeaking = false;
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
    _isSpeaking = false;
    _stateController.add(VoiceState.idle);
  }

  /// Begin Nepali (or English) speech recognition. Calls [onResult] for each
  /// partial transcript and again with `isFinal=true` when the user pauses.
  /// Returns false if the recognizer could not start.
  Future<bool> startListening({
    required void Function(String transcript, bool isFinal) onResult,
    bool preferNepali = true,
  }) async {
    if (!_sttReady) await initialize();
    if (!_sttReady) return false;
    if (_isListening) return true;

    final localeId = preferNepali ? 'ne_NP' : 'en_US';

    try {
      _isListening = true;
      _stateController.add(VoiceState.listening);
      await _stt.listen(
        onResult: (r) {
          onResult(r.recognizedWords, r.finalResult);
          if (r.finalResult) {
            _isListening = false;
            _stateController.add(VoiceState.idle);
          }
        },
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        localeId: localeId,
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );
      return true;
    } catch (e) {
      debugPrint('VoiceService: startListening failed: $e');
      _isListening = false;
      _stateController.add(VoiceState.idle);
      return false;
    }
  }

  Future<void> stopListening() async {
    try {
      await _stt.stop();
    } catch (_) {}
    _isListening = false;
    _stateController.add(VoiceState.idle);
  }

  void dispose() {
    try {
      _tts.stop();
    } catch (_) {}
    try {
      _stt.cancel();
    } catch (_) {}
    _stateController.close();
  }

  /// Devanagari unicode range: 0x0900–0x097F.
  bool _looksLikeNepali(String s) {
    for (final code in s.runes) {
      if (code >= 0x0900 && code <= 0x097F) return true;
    }
    return false;
  }

  /// Strip markdown/LaTeX/code so TTS isn't reading "asterisk asterisk".
  String _stripForSpeech(String text) {
    var s = text;
    s = s.replaceAll(RegExp(r'```[\s\S]*?```'), ' code block. ');
    s = s.replaceAll(RegExp(r'`[^`]*`'), '');
    s = s.replaceAll(RegExp(r'\$\$[\s\S]*?\$\$'), ' equation. ');
    s = s.replaceAll(RegExp(r'\$[^\$]+\$'), ' equation. ');
    s = s.replaceAll(RegExp(r'\*\*([^*]+)\*\*'), r'$1');
    s = s.replaceAll(RegExp(r'\*([^*]+)\*'), r'$1');
    s = s.replaceAll(RegExp(r'_+'), ' ');
    s = s.replaceAll(RegExp(r'#{1,6}\s*'), '');
    s = s.replaceAll(RegExp(r'\n{2,}'), '. ');
    return s.trim();
  }
}

enum VoiceState { idle, speaking, listening }
