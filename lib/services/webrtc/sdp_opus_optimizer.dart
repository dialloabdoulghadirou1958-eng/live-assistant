import 'package:flutter/foundation.dart';

import '../network_profile.dart';

/// Result returned by [optimizeAudioSdp].
@immutable
class SdpOptimizationResult {
  const SdpOptimizationResult({
    required this.sdp,
    required this.opusFound,
    this.opusPayloadType,
    this.appliedFmtp,
    this.ptimeMs,
  });

  final String sdp;
  final bool opusFound;
  final String? opusPayloadType;
  final String? appliedFmtp;
  final int? ptimeMs;
}

/// Summary extracted from an SDP `m=audio` section for diagnostics.
@immutable
class SdpAudioCodecInfo {
  const SdpAudioCodecInfo({
    required this.payloadType,
    required this.codecName,
    required this.clockRate,
    this.channels,
    this.fmtp,
    this.ptimeMs,
  });

  final String payloadType;
  final String codecName;
  final int clockRate;
  final int? channels;
  final String? fmtp;
  final int? ptimeMs;

  bool get isOpus => codecName.toLowerCase() == 'opus';

  bool get hasDtxEnabled =>
      fmtp != null && RegExp(r'(?:^|;)\s*usedtx=1(?:;|$)').hasMatch(fmtp!);

  @override
  String toString() {
    final ch = channels == null ? '' : '/$channels';
    final dtx = hasDtxEnabled ? ' · DTX' : '';
    final pt = ptimeMs == null ? '' : ' · ${ptimeMs}ms';
    return '$codecName (${clockRate ~/ 1000} kHz$ch$dtx$pt)';
  }
}

final _opusRtpMapRe = RegExp(
  r'^a=rtpmap:(\d+)\s+opus/(\d+)(?:/(\d+))?',
  caseSensitive: false,
);
final _anyRtpMapRe = RegExp(
  r'^a=rtpmap:(\d+)\s+([^/\s]+)/(\d+)(?:/(\d+))?',
  caseSensitive: false,
);
final _ptimeRe = RegExp(r'^a=ptime:(\d+)');
final _maxPtimeRe = RegExp(r'^a=maxptime:(\d+)');

/// Tunes the local SDP **once before `setLocalDescription`** strictly per
/// RFC 7587 when Opus is actually offered by the WebRTC stack.
///
/// Safety guarantees:
/// - Never forces Opus if the offer does not already contain an `opus` rtpmap.
/// - Never removes fallback codecs (PCMU/PCMA/telephone-event remain available
///   at lower priority if a peer ever refuses Opus).
/// - Modifies only the `m=audio` section and preserves original CRLF line
///   endings.
/// - Does not duplicate existing `a=fmtp` keys.
SdpOptimizationResult optimizeAudioSdp(String sdp, OpusTuningConfig config) {
  if (sdp.trim().isEmpty) {
    return SdpOptimizationResult(sdp: sdp, opusFound: false);
  }

  final lineBreak = sdp.contains('\r\n') ? '\r\n' : '\n';
  final hadTrailingBreak = sdp.endsWith('\n');
  final lines = sdp.split(RegExp(r'\r?\n'));
  if (hadTrailingBreak && lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }

  // Locate m=audio section bounds.
  int audioStart = -1;
  int audioEnd = lines.length;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.startsWith('m=audio ')) {
      audioStart = i;
    } else if (audioStart >= 0 && line.startsWith('m=')) {
      audioEnd = i;
      break;
    }
  }
  if (audioStart < 0) {
    return SdpOptimizationResult(sdp: sdp, opusFound: false);
  }

  // Discover Opus dynamic payload type inside m=audio (never assume PT 111).
  String? opusPt;
  int opusFmtpIndex = -1;
  int ptimeIndex = -1;
  int maxPtimeIndex = -1;
  int lastRtpmapOrFmtp = audioStart;

  for (var i = audioStart + 1; i < audioEnd; i++) {
    final line = lines[i];
    if (opusPt == null) {
      final match = _opusRtpMapRe.firstMatch(line);
      if (match != null) {
        opusPt = match.group(1);
        lastRtpmapOrFmtp = i;
      }
    }
    if (line.startsWith('a=rtpmap:') || line.startsWith('a=fmtp:')) {
      lastRtpmapOrFmtp = i;
    }
    if (opusPt != null && line.startsWith('a=fmtp:$opusPt ')) {
      opusFmtpIndex = i;
    }
    if (_ptimeRe.hasMatch(line)) {
      ptimeIndex = i;
    }
    if (_maxPtimeRe.hasMatch(line)) {
      maxPtimeIndex = i;
    }
  }

  if (opusPt == null) {
    return SdpOptimizationResult(sdp: sdp, opusFound: false);
  }

  // 1. Prioritize Opus payload type at front of m=audio while keeping all
  //    other payloads intact as fallbacks.
  final mParts = lines[audioStart].trim().split(RegExp(r'\s+'));
  if (mParts.length > 4) {
    final header = mParts.sublist(0, 3);
    final payloads = mParts.sublist(3);
    if (payloads.contains(opusPt) && payloads.first != opusPt) {
      final reordered = <String>[
        opusPt,
        ...payloads.where((pt) => pt != opusPt),
      ];
      lines[audioStart] = [...header, ...reordered].join(' ');
    }
  }

  // 2. Build merged RFC 7587 fmtp parameter map preserving any existing keys.
  final fmtpParams = <String, String>{};
  if (opusFmtpIndex >= 0) {
    final prefix = 'a=fmtp:$opusPt ';
    final rawParams = lines[opusFmtpIndex].substring(prefix.length).trim();
    if (rawParams.isNotEmpty) {
      for (final entry in rawParams.split(';')) {
        final trimmed = entry.trim();
        if (trimmed.isEmpty) continue;
        final eq = trimmed.indexOf('=');
        if (eq > 0) {
          final key = trimmed.substring(0, eq).trim().toLowerCase();
          final value = trimmed.substring(eq + 1).trim();
          fmtpParams[key] = value;
        }
      }
    }
  }

  fmtpParams['minptime'] = '${config.minPtimeMs}';
  fmtpParams['useinbandfec'] = config.useInbandFec ? '1' : '0';
  fmtpParams['usedtx'] = config.useDtx ? '1' : '0';
  fmtpParams['stereo'] = config.stereo ? '1' : '0';
  fmtpParams['sprop-stereo'] = config.stereo ? '1' : '0';
  fmtpParams['cbr'] = config.cbr ? '1' : '0';
  fmtpParams['maxaveragebitrate'] = '${config.maxAverageBitrateBps}';
  fmtpParams['maxplaybackrate'] = '${config.maxPlaybackRateHz}';

  final fmtpBody = fmtpParams.entries
      .map((e) => '${e.key}=${e.value}')
      .join(';');
  final newFmtpLine = 'a=fmtp:$opusPt $fmtpBody';

  if (opusFmtpIndex >= 0) {
    lines[opusFmtpIndex] = newFmtpLine;
  } else {
    lines.insert(lastRtpmapOrFmtp + 1, newFmtpLine);
    audioEnd++;
    if (ptimeIndex > lastRtpmapOrFmtp) ptimeIndex++;
    if (maxPtimeIndex > lastRtpmapOrFmtp) maxPtimeIndex++;
  }

  // 3. Apply optional packet duration (ptime) & maxptime to lower UDP/IP/SRTP
  //    header overhead on constrained mobile profiles.
  if (config.ptimeMs != null && config.ptimeMs! >= 10) {
    final ptimeLine = 'a=ptime:${config.ptimeMs}';
    if (ptimeIndex >= 0) {
      lines[ptimeIndex] = ptimeLine;
    } else {
      lines.insert(audioEnd, ptimeLine);
      audioEnd++;
      if (maxPtimeIndex >= audioEnd - 1) maxPtimeIndex++;
    }
  }
  final maxPtimeLine = 'a=maxptime:${config.maxPtimeMs}';
  if (maxPtimeIndex >= 0) {
    lines[maxPtimeIndex] = maxPtimeLine;
  } else if (config.ptimeMs != null) {
    lines.insert(audioEnd, maxPtimeLine);
  }

  final rebuilt = '${lines.join(lineBreak)}${hadTrailingBreak ? lineBreak : ''}';
  return SdpOptimizationResult(
    sdp: rebuilt,
    opusFound: true,
    opusPayloadType: opusPt,
    appliedFmtp: fmtpBody,
    ptimeMs: config.ptimeMs,
  );
}

/// Parses the preferred audio codec from an SDP answer/offer for diagnostics.
SdpAudioCodecInfo? extractPreferredAudioCodec(String sdp) {
  final lines = sdp.split(RegExp(r'\r?\n'));
  int audioStart = -1;
  int audioEnd = lines.length;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].startsWith('m=audio ')) {
      audioStart = i;
    } else if (audioStart >= 0 && lines[i].startsWith('m=')) {
      audioEnd = i;
      break;
    }
  }
  if (audioStart < 0) return null;

  final mParts = lines[audioStart].trim().split(RegExp(r'\s+'));
  if (mParts.length < 4) return null;
  final preferredPt = mParts[3];

  String? codecName;
  int clockRate = 0;
  int? channels;
  String? fmtp;
  int? ptimeMs;

  for (var i = audioStart + 1; i < audioEnd; i++) {
    final line = lines[i];
    final rtpmap = _anyRtpMapRe.firstMatch(line);
    if (rtpmap != null && rtpmap.group(1) == preferredPt) {
      codecName = rtpmap.group(2);
      clockRate = int.tryParse(rtpmap.group(3) ?? '') ?? 0;
      channels = rtpmap.group(4) == null ? null : int.tryParse(rtpmap.group(4)!);
    } else if (line.startsWith('a=fmtp:$preferredPt ')) {
      fmtp = line.substring('a=fmtp:$preferredPt '.length).trim();
    } else {
      final ptime = _ptimeRe.firstMatch(line);
      if (ptime != null) {
        ptimeMs = int.tryParse(ptime.group(1) ?? '');
      }
    }
  }

  if (codecName == null) return null;
  return SdpAudioCodecInfo(
    payloadType: preferredPt,
    codecName: codecName,
    clockRate: clockRate,
    channels: channels,
    fmtp: fmtp,
    ptimeMs: ptimeMs,
  );
}
