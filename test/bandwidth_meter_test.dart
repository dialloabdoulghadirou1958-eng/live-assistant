import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/bandwidth_meter.dart';

void main() {
  group('BandwidthMeter', () {
    test(
      'estimates WebSocket wire bytes with Base64 and transport overhead',
      () {
        // 40 ms of 16 kHz / 16-bit / mono PCM = 1280 bytes.
        final outBytes = BandwidthMeter.estimateWebSocketWireBytes(
          1280,
          isOutgoing: true,
        );
        expect(outBytes, 1905);

        // 40 ms of 24 kHz / 16-bit / mono PCM = 1920 bytes.
        final inBytes = BandwidthMeter.estimateWebSocketWireBytes(
          1920,
          isOutgoing: false,
        );
        expect(inBytes, 2775);

        expect(
          BandwidthMeter.estimateWebSocketWireBytes(0, isOutgoing: true),
          0,
        );
      },
    );

    test('computes incremental rates and decays to zero during silence', () {
      final meter = BandwidthMeter(isEstimated: true);
      final t0 = DateTime.utc(2026, 12, 23, 10, 0, 0);
      expect(meter.sample(now: t0).totalBytesPerSecond, 0);

      meter.recordSent(4096);
      meter.recordReceived(8192);
      final t1 = t0.add(const Duration(seconds: 2));
      final snap1 = meter.sample(now: t1);

      expect(snap1.uploadBytesPerSecond, 2048);
      expect(snap1.downloadBytesPerSecond, 4096);
      expect(snap1.totalBytesSent, 4096);
      expect(snap1.totalBytesReceived, 8192);
      expect(snap1.isEstimated, isTrue);

      final t2 = t1.add(const Duration(seconds: 1));
      final snap2 = meter.sample(now: t2);
      expect(snap2.uploadBytesPerSecond, 0);
      expect(snap2.downloadBytesPerSecond, 0);
      expect(snap2.totalBytes, 12288);
    });

    test('computes cumulative WebRTC rates and handles counter reset', () {
      final meter = BandwidthMeter(isEstimated: false);
      final t0 = DateTime.utc(2026, 12, 23, 10, 0, 0);

      final baseline = meter.updateFromCumulative(
        bytesSent: 1000,
        bytesReceived: 2000,
        now: t0,
      );
      expect(baseline.totalBytesPerSecond, 0);

      final next = meter.updateFromCumulative(
        bytesSent: 6500,
        bytesReceived: 8500,
        now: t0.add(const Duration(seconds: 1)),
      );
      expect(next.uploadBytesPerSecond, 5500);
      expect(next.downloadBytesPerSecond, 6500);
      expect(next.isEstimated, isFalse);

      // Simulate PeerConnection restart (counters drop back down).
      final reset = meter.updateFromCumulative(
        bytesSent: 500,
        bytesReceived: 400,
        now: t0.add(const Duration(seconds: 2)),
      );
      expect(reset.uploadBytesPerSecond, 0);
      expect(reset.downloadBytesPerSecond, 0);
      expect(reset.totalBytesSent, 500);
      expect(reset.totalBytesReceived, 400);
    });

    test('formats decimal SI (B/KB/MB) and binary IEC (KiB/MiB) cleanly', () {
      expect(BandwidthMeter.formatRate(512), '512 B/s · 4 kbps');
      expect(BandwidthMeter.formatRate(12800), '12.8 KB/s · 102 kbps');
      expect(BandwidthMeter.formatTotal(900), '900 B');
      expect(BandwidthMeter.formatTotal(2000), '2.0 KB');
      expect(BandwidthMeter.formatTotal(1000000), '1.00 MB');
      expect(BandwidthMeter.formatTotalBinary(2048), '2.0 KiB');
      expect(BandwidthMeter.formatTotalBinary(1048576), '1.00 MiB');
      expect(BandwidthMeter.formatPerHour(1500000), '1.50 MB/h');
    });
  });
}
