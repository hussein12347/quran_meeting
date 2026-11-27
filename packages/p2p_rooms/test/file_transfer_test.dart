import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

import 'support/cluster.dart';

Matcher p2pError(P2PErrorCode code) => throwsA(
    predicate((Object e) => e is P2PException && e.code == code,
        'P2PException(${code.name})'));

Uint8List pattern(int length) =>
    Uint8List.fromList(List<int>.generate(length, (int i) => (i * 31 + 7) % 251));

bool converged(List<Room> rooms) => rooms.every((Room r) =>
    r.info.participants.length == rooms.length &&
    r.info.participants.every((ParticipantInfo p) =>
        p.connectionState == ParticipantConnectionState.connected));

// Transfers run over in-memory links here: they verify the transfer protocol
// (offer, window, acknowledgements, hash, cancel, loss), not WebRTC throughput.
void main() {
  late Cluster c;
  late Room sender;
  late Room receiver;

  setUp(() async {
    c = Cluster();
    sender = await c.host();
    receiver = await c.join(sender);
    await eventually(() => converged(<Room>[sender, receiver]));
  });

  tearDown(() => c.dispose());

  Future<FileOffer> offerArrives() async =>
      (await c.of(receiver).next<FileOffered>((FileOffered _) => true)).offer;

  test('a file is delivered intact with progress and confirmation', () async {
    final bytes = pattern(1024 * 1024 + 123);
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
      to: receiver.selfId,
      name: 'data.bin',
      bytes: bytes,
      mimeType: 'application/octet-stream',
      metadata: <String, dynamic>{'owner': 'ada'},
    );
    final fractions = <double>[];
    transfer.progress.listen((TransferProgress p) => fractions.add(p.fraction));

    final offer = await offerFuture;
    expect(offer.name, 'data.bin');
    expect(offer.size, bytes.length);
    expect(offer.mimeType, 'application/octet-stream');
    expect(offer.metadata['owner'], 'ada');
    expect(offer.from, sender.selfId);

    final incoming = await offer.accept();
    final received = incoming.readAll();
    await transfer.done;

    expect(await received, orderedEquals(bytes));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(transfer.state, TransferState.completed);
    expect(incoming.state, TransferState.completed);
    expect(transfer.transferredBytes, bytes.length);
    expect(fractions, isNotEmpty);
    expect(fractions.last, 1.0);
    expect(fractions, orderedEquals(List<double>.of(fractions)..sort()));
    expect(sender.activeTransfers, isEmpty);
    expect(receiver.activeTransfers, isEmpty);
  });

  test('an empty file completes', () async {
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
        to: receiver.selfId, name: 'empty', bytes: Uint8List(0));
    final incoming = await (await offerFuture).accept();
    expect(await incoming.readAll(), isEmpty);
    await transfer.done;
  });

  test('a streamed source is read lazily and never fully buffered', () async {
    const total = 3 * 1024 * 1024;
    var produced = 0;
    Stream<List<int>> source() async* {
      while (produced < total) {
        const piece = 100 * 1000;
        final size = produced + piece > total ? total - produced : piece;
        produced += size;
        yield Uint8List(size);
        await Future<void>.delayed(Duration.zero);
      }
    }

    final offerFuture = offerArrives();
    final transfer = await sender.sendFile(
        to: receiver.selfId, name: 'stream', size: total, source: source());
    final incoming = await (await offerFuture).accept();
    var received = 0;
    final subscription = incoming.data!.listen((Uint8List chunk) {
      received += chunk.length;
    });
    final finished = subscription.asFuture<void>();
    subscription.pause();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(produced, lessThan(total),
        reason: 'a paused reader stops the source: memory stays bounded');
    expect(received, 0);
    subscription.resume();
    await transfer.done;
    await incoming.done;
    await finished;
    expect(received, total);
  });

  test('a paused consumer holds the sender back to the window size', () async {
    final bytes = pattern(4 * 1024 * 1024);
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
        to: receiver.selfId, name: 'big', bytes: bytes);
    final incoming = await (await offerFuture).accept();
    final collected = BytesBuilder(copy: false);
    final subscription = incoming.data!.listen(collected.add);
    final finished = subscription.asFuture<void>();
    subscription.pause();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    const window = 512 * 1024;
    expect(transfer.transferredBytes, lessThanOrEqualTo(window + 16 * 1024));
    expect(transfer.transferredBytes, greaterThan(0));

    subscription.resume();
    await transfer.done;
    await finished;
    expect(collected.takeBytes(), orderedEquals(bytes));
  });

  test('the receiver can reject an offer', () async {
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
        to: receiver.selfId, name: 'no.txt', bytes: pattern(100));
    await (await offerFuture).reject('not now');
    await expectLater(transfer.done, p2pError(P2PErrorCode.transferRejected));
    expect(transfer.state, TransferState.rejected);
    expect(receiver.activeTransfers, isEmpty);
  });

  test('an offer can only be answered once', () async {
    final offerFuture = offerArrives();
    await sender.sendFileBytes(
        to: receiver.selfId, name: 'a', bytes: pattern(10));
    final offer = await offerFuture;
    final incoming = await offer.accept();
    expect(() => offer.accept(), throwsA(isA<P2PException>()));
    expect(() => offer.reject(), throwsA(isA<P2PException>()));
    await incoming.readAll();
  });

  test('the sender can cancel while data is flowing', () async {
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
        to: receiver.selfId, name: 'cancel', bytes: pattern(4 * 1024 * 1024));
    final incoming = await (await offerFuture).accept();
    final subscription = incoming.data!.listen((Uint8List _) {}, onError: (Object _) {});
    subscription.pause();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    await transfer.cancel(reason: 'changed my mind');
    await expectLater(transfer.done, p2pError(P2PErrorCode.transferCancelled));
    await expectLater(incoming.done, p2pError(P2PErrorCode.transferCancelled));
    expect(transfer.state, TransferState.cancelled);
    expect(incoming.state, TransferState.cancelled);
    await subscription.cancel();
  });

  test('the receiver can cancel while data is flowing', () async {
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
        to: receiver.selfId, name: 'cancel2', bytes: pattern(4 * 1024 * 1024));
    final incoming = await (await offerFuture).accept();
    final subscription = incoming.data!.listen((Uint8List _) {}, onError: (Object _) {});
    subscription.pause();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    await incoming.cancel(reason: 'disk full');
    await expectLater(transfer.done, p2pError(P2PErrorCode.transferCancelled));
    expect(incoming.state, TransferState.cancelled);
    await subscription.cancel();
  });

  test('a reader that stops listening cancels the transfer', () async {
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
        to: receiver.selfId, name: 'abandon', bytes: pattern(4 * 1024 * 1024));
    final incoming = await (await offerFuture).accept();
    final subscription = incoming.data!.listen((Uint8List _) {}, onError: (Object _) {});
    subscription.pause();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await subscription.cancel();
    await expectLater(transfer.done, p2pError(P2PErrorCode.transferCancelled));
  });

  test('losing the connection fails the transfer instead of hanging', () async {
    final offerFuture = offerArrives();
    final transfer = await sender.sendFileBytes(
        to: receiver.selfId, name: 'lost', bytes: pattern(4 * 1024 * 1024));
    final incoming = await (await offerFuture).accept();
    final subscription = incoming.data!.listen((Uint8List _) {}, onError: (Object _) {});
    subscription.pause();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    c.net.breakLink(c.link(sender, receiver));
    await expectLater(
        transfer.done,
        throwsA(predicate((Object e) =>
            e is P2PException &&
            (e.code == P2PErrorCode.dataChannelClosed ||
                e.code == P2PErrorCode.transferFailed))));
    await expectLater(incoming.done, throwsA(isA<P2PException>()));
    await subscription.cancel();
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('a source that is shorter than declared fails the transfer', () async {
    final offerFuture = offerArrives();
    final transfer = await sender.sendFile(
        to: receiver.selfId,
        name: 'short',
        size: 5000,
        source: Stream<List<int>>.value(Uint8List(1000)));
    final incoming = await (await offerFuture).accept();
    final read = incoming.readAll();
    await expectLater(transfer.done, throwsA(isA<P2PException>()));
    await expectLater(read, throwsA(isA<P2PException>()));
  });

  test('limits are enforced before any data moves', () async {
    final cluster = Cluster();
    final host = await cluster.host(data: const DataConfig(maxFileSize: 1000));
    final guest = await cluster.join(host);
    await eventually(() => converged(<Room>[host, guest]));
    await expectLater(
        host.sendFileBytes(to: guest.selfId, name: 'x', bytes: Uint8List(2000)),
        p2pError(P2PErrorCode.messageTooLarge));
    await expectLater(
        host.sendFileBytes(to: guest.selfId, name: '', bytes: Uint8List(10)),
        p2pError(P2PErrorCode.invalidConfiguration));
    await expectLater(
        host.sendFileBytes(to: 'nobody', name: 'x', bytes: Uint8List(10)),
        p2pError(P2PErrorCode.invalidConfiguration));
    expect(host.activeTransfers, isEmpty);
    await cluster.dispose();
  });

  test('a receiver refuses files above its own limit', () async {
    final cluster = Cluster();
    final host = await cluster.host();
    final guest = await cluster.join(host,
        data: const DataConfig(maxFileSize: 1000));
    await eventually(() => converged(<Room>[host, guest]));
    final transfer = await host.sendFileBytes(
        to: guest.selfId, name: 'huge', bytes: Uint8List(5000));
    await expectLater(transfer.done, p2pError(P2PErrorCode.transferRejected));
    expect(cluster.of(guest).all<FileOffered>(), isEmpty,
        reason: 'the application is never bothered with oversized offers');
    await cluster.dispose();
  });

  test('an unanswered offer expires', () async {
    final cluster = Cluster();
    final shortHost = await cluster.host(
        data: const DataConfig(fileOfferTimeout: Duration(milliseconds: 300)));
    final shortGuest = await cluster.join(shortHost,
        data: const DataConfig(fileOfferTimeout: Duration(milliseconds: 300)));
    await eventually(() => converged(<Room>[shortHost, shortGuest]));
    final transfer = await shortHost.sendFileBytes(
        to: shortGuest.selfId, name: 'late', bytes: pattern(10));
    await expectLater(transfer.done, p2pError(P2PErrorCode.transferRejected));
    await cluster.dispose();
  });
}
