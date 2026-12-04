/// Tracks which pause belongs to Windows and can be resumed automatically.
class CommunicationPause {
  CommunicationPause({
    required this.isPlaying,
    required this.pause,
    required this.resume,
  });

  final bool Function() isPlaying;
  final Future<void> Function() pause;
  final void Function() resume;

  bool _active = false;
  bool _shouldResume = false;
  Future<void> _pending = Future.value();

  void cancelResume() => _shouldResume = false;

  Future<void> update(bool? active) {
    if (active == null) {
      _active = false;
      cancelResume();
      return _pending;
    }
    if (_active == active) return _pending;
    _active = active;
    if (active && isPlaying()) _shouldResume = true;
    final update = _pending.then((_) async {
      if (!_shouldResume) return;
      try {
        if (_active) {
          if (isPlaying()) await pause();
        } else {
          cancelResume();
          if (!isPlaying()) resume();
        }
      } catch (_) {
        cancelResume();
        rethrow;
      }
    });
    _pending = update.catchError((Object _) {});
    return update;
  }
}
