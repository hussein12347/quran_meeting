import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:p2p_rooms/src/data/frame.dart';
import 'package:p2p_rooms/src/data/reassembler.dart';

Uint8List bytes(int n, [int seed = 0]) => Uint8List.fromList(
    List<int>.generate(n, (int i) => (i * 31 + seed) & 0xFF));

void main() {
  group('FrameCodec', () {
    test('round trips a plain frame including topic', () {
      final frame = DataFrame(
        kind: DataKind.json,
        topic: 'cursor/é',
        messageId: 7,
        sequence: 99,
        payload: bytes(10),
      );
      final decoded = FrameCodec.decode(FrameCodec.encode(frame));
      expect(decoded.kind, DataKind.json);
      expect(decoded.topic, 'cursor/é');
      expect(decoded.messageId, 7);
      expect(decoded.sequence, 99);
      expect(decoded.payload, bytes(10));
      expect(decoded.isChunk, isFalse);
    });

    test('round trips chunk metadata', () {
      final frames = FrameCodec.split(
        kind: DataKind.binary,
        topic: 't',
        messageId: 1,
        sequence: 2,
        payload: bytes(2500),
        chunkSize: 1000,
      ).toList();
      expect(frames.length, 3);
      final decoded = FrameCodec.decode(FrameCodec.encode(frames[2]));
      expect(decoded.chunkIndex, 2);
      expect(decoded.chunkCount, 3);
      expect(decoded.totalSize, 2500);
      expect(decoded.payload.length, 500);
    });

    test('small payloads are not chunked', () {
      final frames = FrameCodec.split(
        kind: DataKind.text,
        topic: '',
        messageId: 1,
        sequence: 1,
        payload: bytes(1000),
        chunkSize: 1000,
      ).toList();
      expect(frames.length, 1);
      expect(frames.single.isChunk, isFalse);
    });

    test('rejects malformed frames', () {
      expect(
          () => FrameCodec.decode(Uint8List(3)), throwsA(isA<P2PException>()));
      final good = FrameCodec.encode(DataFrame(
          kind: DataKind.text,
          topic: '',
          messageId: 1,
          sequence: 1,
          payload: bytes(4)));
      final badVersion = Uint8List.fromList(good)..[0] = 9;
      expect(() => FrameCodec.decode(badVersion), throwsA(isA<P2PException>()));
      final badKind = Uint8List.fromList(good)..[1] = 77;
      expect(() => FrameCodec.decode(badKind), throwsA(isA<P2PException>()));
      final truncatedTopic = Uint8List.fromList(good)..[3] = 200;
      expect(() => FrameCodec.decode(truncatedTopic),
          throwsA(isA<P2PException>()));
    });

    test('rejects oversized topics', () {
      expect(
        () => FrameCodec.encode(DataFrame(
            kind: DataKind.text,
            topic: 'x' * 256,
            messageId: 1,
            sequence: 1,
            payload: bytes(1))),
        throwsA(isA<P2PException>()),
      );
    });
  });

  test('sequence comparison handles wraparound', () {
    expect(isNewerSequence(2, 1), isTrue);
    expect(isNewerSequence(1, 2), isFalse);
    expect(isNewerSequence(1, 1), isFalse);
    expect(isNewerSequence(0, 0xFFFFFFFF), isTrue);
    expect(isNewerSequence(0xFFFFFFFF, 0), isFalse);
  });

  group('Reassembler', () {
    const config = DataConfig(
        maxMessageSize: 100000,
        chunkSize: 1000,
        maxInFlightTransfers: 2,
        maxReassemblyBytes: 150000,
        transferTimeout: Duration(seconds: 5));

    List<DataFrame> chunks(int id, int size) => FrameCodec.split(
          kind: DataKind.binary,
          topic: 'file',
          messageId: id,
          sequence: id,
          payload: bytes(size, id),
          chunkSize: 1000,
        ).toList();

    test('reassembles in order and returns the original payload', () {
      final reassembler = Reassembler(config);
      DataFrame? result;
      for (final frame in chunks(1, 4321)) {
        result = reassembler.add(frame);
      }
      expect(result, isNotNull);
      expect(result!.payload, bytes(4321, 1));
      expect(result.topic, 'file');
      expect(reassembler.bufferedBytes, 0);
    });

    test('passes unchunked frames through', () {
      final frame = chunks(1, 10).single;
      expect(Reassembler(config).add(frame), same(frame));
    });

    test('interleaves independent transfers', () {
      final reassembler = Reassembler(config);
      final a = chunks(1, 2500);
      final b = chunks(2, 2500);
      expect(reassembler.add(a[0]), isNull);
      expect(reassembler.add(b[0]), isNull);
      expect(reassembler.add(a[1]), isNull);
      expect(reassembler.add(b[1]), isNull);
      expect(reassembler.add(a[2])!.payload, bytes(2500, 1));
      expect(reassembler.add(b[2])!.payload, bytes(2500, 2));
    });

    test('rejects out-of-order chunks and discards the transfer', () {
      final reassembler = Reassembler(config);
      final frames = chunks(1, 3000);
      reassembler.add(frames[0]);
      expect(() => reassembler.add(frames[2]), throwsA(isA<P2PException>()));
      expect(reassembler.inFlight, 0);
      expect(reassembler.bufferedBytes, 0);
    });

    test('rejects chunks of unknown transfers', () {
      expect(() => Reassembler(config).add(chunks(1, 3000)[1]),
          throwsA(isA<P2PException>()));
    });

    test('enforces message size and concurrency limits', () {
      final reassembler = Reassembler(config);
      expect(
          () => reassembler.add(chunks(1, 100001).first),
          throwsA(predicate((Object e) =>
              e is P2PException && e.code == P2PErrorCode.messageTooLarge)));
      reassembler.add(chunks(2, 3000).first);
      reassembler.add(chunks(3, 3000).first);
      expect(() => reassembler.add(chunks(4, 3000).first),
          throwsA(isA<P2PException>()));
    });

    test('enforces the total memory budget', () {
      final reassembler = Reassembler(config);
      reassembler.add(chunks(1, 90000).first);
      expect(() => reassembler.add(chunks(2, 90000).first),
          throwsA(isA<P2PException>()));
    });

    test('expires abandoned transfers', () {
      var now = DateTime(2026);
      final reassembler = Reassembler(config, clock: () => now);
      reassembler.add(chunks(1, 3000).first);
      now = now.add(const Duration(seconds: 6));
      expect(reassembler.expire(), 1);
      expect(reassembler.bufferedBytes, 0);
    });

    test('rejects chunks that disagree about the total size', () {
      final reassembler = Reassembler(config);
      final frames = chunks(1, 3000);
      reassembler.add(frames[0]);
      final liar = DataFrame(
        kind: DataKind.binary,
        topic: 'file',
        messageId: 1,
        sequence: 1,
        payload: frames[1].payload,
        chunkIndex: 1,
        chunkCount: 3,
        totalSize: 9999,
      );
      expect(() => reassembler.add(liar), throwsA(isA<P2PException>()));
    });
  });
}
