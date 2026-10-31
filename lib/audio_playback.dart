import 'dart:async';
import 'package:just_audio/just_audio.dart';

abstract interface class AudioPlayback {
  Stream<bool> get playing;
  Stream<String> get errors;

  /// Resolves when playback is requested. Completion is reported by [playing].
  Future<void> play(String path);
  Future<void> pause();
  Future<void> stop();
  Future<void> dispose();
}

class NativeAudioPlayback implements AudioPlayback {
  NativeAudioPlayback() {
    _errorSubscription = _player.errorStream.listen((_) {
      _reportError();
    });
  }
  final AudioPlayer _player = AudioPlayer();
  final _errors = StreamController<String>.broadcast();
  late final StreamSubscription<PlayerException> _errorSubscription;
  String? _path;
  int _generation = 0;
  void _reportError() {
    if (!_errors.isClosed) _errors.add('playback-unavailable');
  }

  @override
  Stream<String> get errors => _errors.stream;
  @override
  Stream<bool> get playing => _player.playerStateStream.map(
    (s) => s.playing && s.processingState != ProcessingState.completed,
  );
  @override
  Future<void> play(String path) async {
    final generation = ++_generation;
    if (_path != path) {
      await _player.setFilePath(path);
      _path = path;
    } else if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    if (generation != _generation) return;
    unawaited(
      _player.play().catchError((Object error, StackTrace stack) {
        _reportError();
      }),
    );
  }

  @override
  Future<void> pause() {
    _generation++;
    return _player.pause();
  }

  @override
  Future<void> stop() async {
    _generation++;
    _path = null;
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    _generation++;
    await _errorSubscription.cancel();
    await _player.dispose();
    await _errors.close();
  }
}
