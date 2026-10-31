import 'dart:async';
import 'package:record/record.dart';

abstract interface class AudioCapture {
  Stream<void> get interruptions;
  Future<bool> hasPermission();
  Future<void> start(String path);
  Future<String?> stop();
  Future<void> dispose();
}

class NativeAudioCapture implements AudioCapture {
  final AudioRecorder _recorder = AudioRecorder();
  @override
  Stream<void> get interruptions => _recorder
      .onStateChanged()
      .where((s) => s == RecordState.pause || s == RecordState.stop)
      .map((_) {});
  @override
  Future<bool> hasPermission() => _recorder.hasPermission();
  @override
  Future<void> start(String path) => _recorder.start(
    const RecordConfig(
      encoder: AudioEncoder.aacLc,
      bitRate: 32000,
      sampleRate: 16000,
      numChannels: 1,
      audioInterruption: AudioInterruptionMode.pause,
      androidConfig: AndroidRecordConfig(service: null),
    ),
    path: path,
  );
  @override
  Future<String?> stop() => _recorder.stop();
  @override
  Future<void> dispose() => _recorder.dispose();
}
