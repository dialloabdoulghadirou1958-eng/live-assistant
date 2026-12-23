import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('navigator')
external JSObject? get _navigator;

@JS('AudioContext')
external JSFunction? get _audioContextCtor;

@JS('webkitAudioContext')
external JSFunction? get _webkitAudioContextCtor;

/// Web implementation of [WebAudioHelper] using `dart:js_interop` only
/// (no extra package dependency).
///
/// - On iOS Safari 16.4+, sets `navigator.audioSession.type = 'play-and-record'`
///   so simultaneous microphone capture + speaker playback do not route to the
///   earpiece receiver or get silenced by the hardware ringer switch.
/// - Resumes/unlocks a Web Audio context inside the tap gesture so mobile
///   browsers do not suspend or attenuate assistant audio output.
class WebAudioHelper {
  WebAudioHelper._();

  static void preparePlayAndRecord() {
    try {
      final nav = _navigator;
      if (nav != null && nav.hasProperty('audioSession'.toJS).toDart) {
        final session = nav.getProperty<JSObject?>('audioSession'.toJS);
        if (session != null) {
          session.setProperty('type'.toJS, 'play-and-record'.toJS);
        }
      }
    } catch (_) {
      // Ignore browsers without AudioSession API (e.g. Chromium / Firefox).
    }

    // Unlock Web Audio playback synchronously inside the user gesture before
    // any async mic permission or network call runs.
    try {
      final ctor = _audioContextCtor ?? _webkitAudioContextCtor;
      if (ctor != null) {
        final ctx = ctor.callAsConstructor<JSObject>();
        final resumeResult = ctx.callMethod<JSAny?>('resume'.toJS);
        if (resumeResult != null && resumeResult.isA<JSPromise>()) {
          (resumeResult as JSPromise).toDart
              .then((_) {
                try {
                  ctx.callMethod<JSAny?>('close'.toJS);
                } catch (_) {}
              })
              .catchError((_) {
                try {
                  ctx.callMethod<JSAny?>('close'.toJS);
                } catch (_) {}
              });
        } else {
          ctx.callMethod<JSAny?>('close'.toJS);
        }
      }
    } catch (_) {
      // Best-effort gesture unlock.
    }
  }

  static void resetAudioSession() {
    try {
      final nav = _navigator;
      if (nav != null && nav.hasProperty('audioSession'.toJS).toDart) {
        final session = nav.getProperty<JSObject?>('audioSession'.toJS);
        if (session != null) {
          session.setProperty('type'.toJS, 'auto'.toJS);
        }
      }
    } catch (_) {
      // Ignore.
    }
  }
}
