import 'dart:async';

typedef OhosRecoveryAction = Future<bool> Function(int attempt);
typedef OhosRecoveryLog = void Function(String message);

const defaultOhosRecoveryDelays = <Duration>[
  Duration(seconds: 2),
  Duration(seconds: 4),
  Duration(seconds: 8),
  Duration(seconds: 16),
  Duration(seconds: 32),
];

final class OhosCoreRecovery {
  final List<Duration> _delays;
  final OhosRecoveryAction _attempt;
  final OhosRecoveryLog? _log;

  Timer? _timer;
  int _attempts = 0;
  bool _inFlight = false;
  bool _disposed = false;

  OhosCoreRecovery({
    required OhosRecoveryAction attempt,
    OhosRecoveryLog? log,
    List<Duration> delays = defaultOhosRecoveryDelays,
  }) : _attempt = attempt,
       _log = log,
       _delays = List.unmodifiable(delays);

  int get attempts => _attempts;

  bool get isScheduled => _timer != null;

  bool get isExhausted => _attempts >= _delays.length;

  void schedule() {
    if (_disposed || _inFlight || _timer != null) {
      return;
    }
    if (_attempts >= _delays.length) {
      _log?.call('recovery exhausted after $_attempts attempts');
      return;
    }
    final delay = _delays[_attempts];
    final nextAttempt = _attempts + 1;
    _log?.call(
      'recovery attempt $nextAttempt/${_delays.length} scheduled in ${delay.inMilliseconds} ms',
    );
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_run(nextAttempt));
    });
  }

  Future<void> _run(int attempt) async {
    if (_disposed) {
      return;
    }
    _inFlight = true;
    _attempts = attempt;
    var recovered = false;
    try {
      recovered = await _attempt(attempt);
    } catch (error) {
      _log?.call('recovery attempt $attempt failed: $error');
    } finally {
      _inFlight = false;
    }
    if (_disposed) {
      return;
    }
    if (recovered) {
      _log?.call('recovery succeeded on attempt $attempt');
      reset();
      return;
    }
    schedule();
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void reset() {
    cancel();
    _attempts = 0;
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}
