import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_script.dart';

class _Runtime extends AndroidSourceScriptRuntime {
  @override
  bool get available => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('inkbox/source_script');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final running = <String, Completer<String>>{};
  final started = <String>[];
  final cancelled = <String>[];
  var peak = 0;

  setUp(() {
    running.clear();
    started.clear();
    cancelled.clear();
    peak = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final id = call.arguments['id'] as String;
      if (call.method == 'cancel') {
        cancelled.add(id);
        return null;
      }
      expect(call.method, 'run');
      started.add(id);
      final result = running[id] = Completer<String>();
      if (running.length > peak) peak = running.length;
      if (running.length > 5) {
        throw PlatformException(
          code: 'unsupported',
          message: 'Host capacity exceeded',
        );
      }
      try {
        return await result.future;
      } finally {
        running.remove(id);
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<Object?> start(_Runtime runtime, SearchCancellation token) =>
      runtime.run(scripts: const [], expression: '1', cancel: token);
  Matcher failedWith(SourceErrorKind kind) =>
      throwsA(isA<SourceException>().having((e) => e.kind, 'kind', kind));

  test('search and download runtime instances share five active WebViews; queued cancellation never reaches Android', () async {
    final search = _Runtime();
    final download = _Runtime();
    final tokens = List.generate(16, (_) => SearchCancellation());
    final jobs = [
      for (final (index, token) in tokens.indexed)
        start(index.isEven ? search : download, token),
    ];
    final cancelledJob = expectLater(
      jobs[5],
      failedWith(SourceErrorKind.cancelled),
    );
    await pumpEventQueue();
    expect(started, hasLength(5));
    tokens[5].cancel();
    await cancelledJob;
    expect(cancelled, isEmpty);
    // Fail an active run. Its released slot belongs to the oldest surviving waiter.
    final failedJob = expectLater(jobs[0], failedWith(SourceErrorKind.timeout));
    running[started.first]!.completeError(PlatformException(code: 'timeout'));
    await failedJob;
    await pumpEventQueue();
    expect(started, hasLength(6));
    running[started.last]!.complete('{"value":6}');
    expect(await jobs[6], 6);
    for (var batch = 0; batch < 4; batch++) {
      await pumpEventQueue();
      for (final view in running.values.toList()) {
        view.complete('{"value":1}');
      }
    }
    final success = [
      for (final (index, job) in jobs.indexed)
        if (index != 0 && index != 5) job,
    ];
    await Future.wait(success);
    expect((peak, started.length, running.length), (5, 15, 0));
  });

  test(
    'active cancellation releases its slot after the native run finishes',
    () async {
      final runtime = _Runtime();
      final tokens = List.generate(6, (_) => SearchCancellation());
      final jobs = [for (final token in tokens) start(runtime, token)];
      final cancelledJob = expectLater(
        jobs[0],
        failedWith(SourceErrorKind.cancelled),
      );
      await pumpEventQueue();
      tokens[0].cancel();
      await pumpEventQueue();
      expect(cancelled, [started.first]);
      expect(started, hasLength(5));
      running[started.first]!.complete('{"value":"late"}');
      await cancelledJob;
      await pumpEventQueue();
      expect(started, hasLength(6));
      for (final view in running.values) {
        view.complete('{"value":"ok"}');
      }
      expect(await Future.wait(jobs.skip(1)), everyElement('ok'));
      expect(peak, 5);
    },
  );

  test(
    'local utility bridge helpers bypass the 200-call cap while side-effect calls remain capped',
    () async {
      final runtime = _Runtime();
      var bridgeCount = 0;

      Future<Map<String, dynamic>> dispatch(
        String id,
        String name,
        List<dynamic> args,
      ) async {
        final callBytes = const StandardMethodCodec().encodeMethodCall(
          MethodCall('dispatch', {
            'id': id,
            'payload': jsonEncode({'name': name, 'args': args}),
          }),
        );
        final completer = Completer<ByteData?>();
        await messenger.handlePlatformMessage(
          channel.name,
          callBytes,
          completer.complete,
        );
        final envelope = const StandardMethodCodec().decodeEnvelope(
          (await completer.future)!,
        );
        return jsonDecode(envelope as String) as Map<String, dynamic>;
      }

      final job = runtime.run(
        scripts: const [],
        expression: '1',
        cancel: SearchCancellation(),
        bridge: (name, args) async {
          bridgeCount++;
          return '$name:${args.length}';
        },
      );
      await pumpEventQueue();
      expect(started, hasLength(1));
      final id = started.single;

      for (var i = 0; i < 600; i++) {
        final reply = await dispatch(id, 'base64encode', ['ch_$i']);
        expect(reply['error'], isNull);
        expect(reply['value'], 'base64encode:1');
      }
      for (var i = 0; i < 200; i++) {
        final reply = await dispatch(id, 'http', ['https://example.com/$i']);
        expect(reply['error'], isNull);
      }
      final overLimit = await dispatch(id, 'http', ['https://example.com/201']);
      expect(overLimit['error'], contains('budget exceeded: http'));
      expect(bridgeCount, 800);

      running[id]!.complete('{"value":"done"}');
      await expectLater(
        job,
        throwsA(
          isA<SourceException>().having(
            (e) => e.message,
            'message',
            contains('budget exceeded: http'),
          ),
        ),
      );
    },
  );
}
