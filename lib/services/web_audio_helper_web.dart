import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Result of probing/requesting microphone permission on Web browsers.
enum WebMicPermissionStatus {
  granted,
  deniedByPolicyOrUser,
  noDeviceFound,
  deviceBusy,
  unsupported,
}

@JS('navigator')
external JSObject? get _navigator;

@JS('window')
external JSObject? get _window;

@JS('AudioContext')
external JSFunction? get _audioContextCtor;

@JS('webkitAudioContext')
external JSFunction? get _webkitAudioContextCtor;

/// Web implementation of [WebAudioHelper] using `dart:js_interop` only
/// (no extra package dependency).
///
/// - Probes microphone permission cleanly via `navigator.mediaDevices.getUserMedia`
///   with `{ audio: true }` (avoiding `record_web`'s boxed `{true}.toJSBox`
///   issue) and classifies exact `DOMException` failure modes.
/// - On iOS Safari 16.4+, sets `navigator.audioSession.type = 'play-and-record'`
///   so simultaneous microphone capture + speaker playback do not route to the
///   earpiece receiver or get silenced by the hardware ringer switch.
/// - Resumes/unlocks a Web Audio context inside the tap gesture so mobile
///   browsers do not suspend or attenuate assistant audio output.
class WebAudioHelper {
  WebAudioHelper._();

  /// Returns `true` when running inside an embedded `<iframe>` (such as an IDE
  /// preview pane), which may restrict microphone delegation unless opened in
  /// a standalone tab.
  static bool get isEmbeddedInIframe {
    try {
      final win = _window;
      if (win == null) return false;
      final self = win.getProperty<JSAny?>('self'.toJS);
      final top = win.getProperty<JSAny?>('top'.toJS);
      return self != top;
    } catch (_) {
      // Cross-origin access to window.top can throw SecurityError in iframes.
      return true;
    }
  }

  /// Requests microphone access via `navigator.mediaDevices.getUserMedia` and
  /// immediately stops the probe tracks so WebRTC/LiveKit/`record` can open
  /// the hardware device right after without contention.
  static Future<WebMicPermissionStatus> requestMicPermission() async {
    try {
      final nav = _navigator;
      if (nav == null || !nav.hasProperty('mediaDevices'.toJS).toDart) {
        return WebMicPermissionStatus.unsupported;
      }
      final mediaDevices = nav.getProperty<JSObject?>('mediaDevices'.toJS);
      if (mediaDevices == null ||
          !mediaDevices.hasProperty('getUserMedia'.toJS).toDart) {
        return WebMicPermissionStatus.unsupported;
      }

      final constraints = JSObject();
      constraints.setProperty('audio'.toJS, true.toJS);

      final promise = mediaDevices.callMethod<JSPromise<JSObject>>(
        'getUserMedia'.toJS,
        constraints,
      );
      final stream = await promise.toDart;
      _stopStreamTracks(stream);
      return WebMicPermissionStatus.granted;
    } catch (error) {
      return _classifyGetUserMediaError(error);
    }
  }

  static void _stopStreamTracks(JSObject stream) {
    try {
      if (!stream.hasProperty('getTracks'.toJS).toDart) return;
      final rawTracks = stream.callMethod<JSAny?>('getTracks'.toJS);
      if (rawTracks == null || !rawTracks.isA<JSArray>()) return;
      final tracks = (rawTracks as JSArray).toDart;
      for (final item in tracks) {
        if (item != null && item.isA<JSObject>()) {
          try {
            (item as JSObject).callMethod<JSAny?>('stop'.toJS);
          } catch (_) {}
        }
      }
    } catch (_) {
      // Best-effort cleanup.
    }
  }

  static WebMicPermissionStatus _classifyGetUserMediaError(Object error) {
    String name = '';
    try {
      final jsError = error as JSObject;
      if (jsError.hasProperty('name'.toJS).toDart) {
        final rawName = jsError.getProperty<JSAny?>('name'.toJS);
        if (rawName != null && rawName.isA<JSString>()) {
          name = (rawName as JSString).toDart;
        }
      }
    } catch (_) {}

    final normalized = name.isNotEmpty
        ? name.toLowerCase()
        : error.toString().toLowerCase();
    if (normalized.contains('notfound') ||
        normalized.contains('devicesnotfound') ||
        normalized.contains('overconstrained') ||
        normalized.contains('requested device not found')) {
      return WebMicPermissionStatus.noDeviceFound;
    }
    if (normalized.contains('notreadable') ||
        normalized.contains('trackstart') ||
        normalized.contains('aborterror')) {
      return WebMicPermissionStatus.deviceBusy;
    }
    return WebMicPermissionStatus.deniedByPolicyOrUser;
  }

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
