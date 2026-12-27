import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:spytify_ferrum/platform/win32_bridge.dart';

class VoiceSoundService {
  static String? _joinWavPath;
  static String? _leaveWavPath;
  static String? _messageWavPath;
  static String? _ringtoneMp3Path;

  static const int _sampleRate = 44100;

  static Uint8List _buildDualToneWav({
    required double freq1,
    required double freq2,
    int noteMs = 115,
    int gapMs = 20,
    double amplitude = 0.88,
  }) {
    final n1 = (_sampleRate * noteMs / 1000).round();
    final ng = (_sampleRate * gapMs / 1000).round();
    final n2 = (_sampleRate * (noteMs + 35) / 1000).round();
    final totalSamples = n1 + ng + n2;
    final dataBytes = totalSamples * 2;
    final out = ByteData(44 + dataBytes);

    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        out.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    // RIFF WAV header (16-bit mono PCM, 44.1 kHz)
    writeAscii(0, 'RIFF');
    out.setUint32(4, 36 + dataBytes, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    out.setUint32(16, 16, Endian.little);
    out.setUint16(20, 1, Endian.little);
    out.setUint16(22, 1, Endian.little);
    out.setUint32(24, _sampleRate, Endian.little);
    out.setUint32(28, _sampleRate * 2, Endian.little);
    out.setUint16(32, 2, Endian.little);
    out.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    out.setUint32(40, dataBytes, Endian.little);

    double sampleAt(int i, int len, double freq) {
      final t = i / _sampleRate;
      final progress = i / len;
      final attack = (i / (_sampleRate * 0.008)).clamp(0.0, 1.0);
      final release = math.pow(1.0 - progress, 0.7).toDouble();
      final env = attack * release;
      // Rich fundamental + subtle harmonic so chimes sound crisp & loud on speakers
      final sig =
          0.78 * math.sin(2 * math.pi * freq * t) +
          0.22 * math.sin(4 * math.pi * freq * t);
      return (sig * env * amplitude).clamp(-1.0, 1.0);
    }

    var cursor = 44;
    for (var i = 0; i < n1; i++) {
      out.setInt16(
        cursor,
        (sampleAt(i, n1, freq1) * 32767).round(),
        Endian.little,
      );
      cursor += 2;
    }
    for (var i = 0; i < ng; i++) {
      out.setInt16(cursor, 0, Endian.little);
      cursor += 2;
    }
    for (var i = 0; i < n2; i++) {
      out.setInt16(
        cursor,
        (sampleAt(i, n2, freq2) * 32767).round(),
        Endian.little,
      );
      cursor += 2;
    }

    return out.buffer.asUint8List();
  }

  static Future<String?> _ensureWav({required bool isJoin}) async {
    if (kIsWeb || !Platform.isWindows) return null;
    final cached = isJoin ? _joinWavPath : _leaveWavPath;
    if (cached != null && await File(cached).exists()) return cached;
    try {
      final name = isJoin
          ? 'spytify_voice_join.wav'
          : 'spytify_voice_leave.wav';
      final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$name',
      );
      final bytes = isJoin
          ? _buildDualToneWav(freq1: 523.25, freq2: 783.99, amplitude: 0.88)
          : _buildDualToneWav(freq1: 659.25, freq2: 392.00, amplitude: 0.88);
      await file.writeAsBytes(bytes, flush: true);
      if (isJoin) {
        _joinWavPath = file.path;
      } else {
        _leaveWavPath = file.path;
      }
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _ensureRingtoneMp3() async {
    if (kIsWeb || !Platform.isWindows) return null;
    if (_ringtoneMp3Path != null && await File(_ringtoneMp3Path!).exists()) {
      return _ringtoneMp3Path;
    }
    try {
      final data = await rootBundle.load('assets/sounds/call_ringtone.mp3');
      final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}spytify_call_ringtone.mp3',
      );
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      _ringtoneMp3Path = file.path;
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _ensureMessageWav() async {
    if (kIsWeb || !Platform.isWindows) return null;
    if (_messageWavPath != null && await File(_messageWavPath!).exists()) {
      return _messageWavPath;
    }
    try {
      final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}spytify_message_alert.wav',
      );
      final bytes = _buildDualToneWav(
        freq1: 880.0,
        freq2: 1174.66,
        noteMs: 65,
        gapMs: 16,
        amplitude: 0.72,
      );
      await file.writeAsBytes(bytes, flush: true);
      _messageWavPath = file.path;
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<void> playMessageAlert() async {
    if (kIsWeb || !Platform.isWindows) return;
    final path = await _ensureMessageWav();
    if (path != null) {
      await Win32Bridge.playWavFile(path);
    }
  }

  static Future<void> playJoin() async {
    if (kIsWeb || !Platform.isWindows) return;
    final path = await _ensureWav(isJoin: true);
    if (path != null) {
      await Win32Bridge.playWavFile(path);
    }
  }

  static Future<void> playLeave() async {
    if (kIsWeb || !Platform.isWindows) return;
    final path = await _ensureWav(isJoin: false);
    if (path != null) {
      await Win32Bridge.playWavFile(path);
    }
  }

  static Future<void> startRingtone({
    bool loop = true,
    int volume = 950,
  }) async {
    if (kIsWeb || !Platform.isWindows) return;
    final path = await _ensureRingtoneMp3();
    if (path != null) {
      await Win32Bridge.playRingtoneMp3(path, loop: loop, volume: volume);
    }
  }

  static Future<void> stopRingtone() async {
    if (kIsWeb || !Platform.isWindows) return;
    await Win32Bridge.stopRingtoneMp3();
  }
}
