// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions_ffi/src/streaming.dart';
import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('callableUrl', () {
    test('a URL is used as given', () {
      final uri = Uri.parse('https://example.com/fn');
      expect(
        callableUrl(
          uri: uri,
          origin: 'http://e:1',
          region: 'r',
          projectId: 'p',
        ),
        uri,
      );
    });

    test('the emulator serves it under project and region', () {
      expect(
        '${callableUrl(origin: 'http://127.0.0.1:5001', name: 'tick', region: 'us-central1', projectId: 'p')}',
        'http://127.0.0.1:5001/p/us-central1/tick',
      );
    });

    test('production is the regional cloudfunctions.net host', () {
      expect(
        '${callableUrl(name: 'tick', region: 'europe-west1', projectId: 'p')}',
        'https://europe-west1-p.cloudfunctions.net/tick',
      );
    });

    test('a region that is a URL is a custom domain', () {
      expect(
        '${callableUrl(name: 'tick', region: 'https://fn.example.com', projectId: 'p')}',
        'https://fn.example.com/tick',
      );
    });
  });

  group('values', () {
    test('an integer JavaScript cannot hold goes as an Int64Value', () {
      expect(encodeValue({'n': 1 << 60, 'm': 3}), {
        'n': {
          '@type': 'type.googleapis.com/google.protobuf.Int64Value',
          'value': '${1 << 60}',
        },
        'm': 3,
      });
    });

    test('an Int64Value comes back as an int, and maps are string-keyed', () {
      final v = decodeValue({
        'n': {
          '@type': 'type.googleapis.com/google.protobuf.Int64Value',
          'value': '${1 << 60}',
        },
        'list': [
          {'a': 1},
        ],
      });
      expect(v, isA<Map<String, Object?>>());
      expect((v! as Map)['n'], 1 << 60);
      expect(((v as Map)['list'] as List).first, isA<Map<String, Object?>>());
    });
  });

  group('sseData', () {
    test('joins an event\'s data lines and skips the rest', () async {
      final lines = Stream.fromIterable([
        ': a comment',
        'event: message',
        'data: {"message":',
        'data: 1}',
        '',
        'data:{"result":2}',
        '',
      ]);
      expect(await sseData(lines).toList(), [
        '{"message":\n1}',
        '{"result":2}',
      ]);
    });
  });

  group('errors', () {
    test('a status the protocol names keeps its code and details', () {
      final e = exceptionOfError({
        'status': 'FAILED_PRECONDITION',
        'message': 'not yet',
        'details': {'n': 1},
      }, 400);
      expect(e.code, 'failed-precondition');
      expect(e.message, 'not yet');
      expect(e.details, {'n': 1});
    });

    test('one it does not name is internal', () {
      expect(exceptionOfError({'status': 'NOPE'}, 400).code, 'internal');
    });

    test('no error body falls back to the HTTP status', () {
      expect(exceptionOfError(null, 404).code, 'not-found');
      expect(exceptionOfError(null, 418).code, 'unknown');
    });
  });

  group('streamCallable', () {
    late HttpServer server;
    late Future<void> Function(HttpRequest) handler;
    final requests = <({Map<String, String> headers, Object? body})>[];

    setUp(() async {
      requests.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        // Buffered output waits for the response to close, flush or not, and
        // these tests are about chunks arriving before it does.
        r.response.bufferOutput = false;
        final body = jsonDecode(await utf8.decodeStream(r));
        final headers = <String, String>{};
        r.headers.forEach((k, v) => headers[k] = v.join(','));
        requests.add((headers: headers, body: body));
        await handler(r);
      });
    });

    tearDown(() => server.close(force: true));

    Uri url() => Uri.parse('http://127.0.0.1:${server.port}/p/r/fn');

    Future<void> sse(HttpRequest r, List<Object> events) async {
      r.response.headers.contentType = ContentType('text', 'event-stream');
      for (final e in events) {
        r.response.write('data: ${jsonEncode(e)}\n\n');
        await r.response.flush();
      }
      await r.response.close();
    }

    Stream<Map<String, Object?>> call(Object? input, {Duration? timeLimit}) =>
        streamCallable(
          url(),
          input,
          headers: streamHeaders(idToken: 'id', appCheckToken: 'ac'),
          timeout: const Duration(seconds: 5),
          timeLimit: timeLimit,
        );

    test('chunks then the result, with the data and tokens sent', () async {
      handler = (r) => sse(r, [
        {'message': 1},
        {'message': 2},
        {'result': 'done'},
        {'message': 'after the result'},
      ]);
      expect(await call({'n': 2}).toList(), [
        {'message': 1},
        {'message': 2},
        {'result': 'done'},
      ]);
      final sent = requests.single;
      expect(sent.body, {
        'data': {'n': 2},
      });
      expect(sent.headers['accept'], 'text/event-stream');
      expect(sent.headers['authorization'], 'Bearer id');
      expect(sent.headers['x-firebase-appcheck'], 'ac');
    });

    test(
      'an error event ends the stream with the plugin\'s exception',
      () async {
        handler = (r) => sse(r, [
          {'message': 1},
          {
            'error': {'status': 'PERMISSION_DENIED', 'message': 'no'},
          },
        ]);
        await expectLater(
          call(null),
          emitsInOrder([
            {'message': 1},
            emitsError(
              isA<FirebaseFunctionsException>().having(
                (e) => e.code,
                'code',
                'permission-denied',
              ),
            ),
          ]),
        );
      },
    );

    test('a refused request carries the error body\'s code', () async {
      handler = (r) async {
        r.response.statusCode = 400;
        r.response.write(
          jsonEncode({
            'error': {'status': 'INVALID_ARGUMENT', 'message': 'bad'},
          }),
        );
        await r.response.close();
      };
      await expectLater(
        call(null),
        emitsError(
          isA<FirebaseFunctionsException>()
              .having((e) => e.code, 'code', 'invalid-argument')
              .having((e) => e.message, 'message', 'bad'),
        ),
      );
    });

    test('a stream that ends without a result is internal', () async {
      handler = (r) => sse(r, [
        {'message': 1},
      ]);
      await expectLater(
        call(null),
        emitsInOrder([
          {'message': 1},
          emitsError(
            isA<FirebaseFunctionsException>().having(
              (e) => e.code,
              'code',
              'internal',
            ),
          ),
        ]),
      );
    });

    test('the time limit ends a stream that runs over', () async {
      handler = (r) async {
        r.response.headers.contentType = ContentType('text', 'event-stream');
        r.response.write('data: {"message":1}\n\n');
        await r.response.flush();
        // Never finishes; the client's limit has to end it.
      };
      await expectLater(
        call(null, timeLimit: const Duration(milliseconds: 300)),
        emitsInOrder([
          {'message': 1},
          emitsError(
            isA<FirebaseFunctionsException>().having(
              (e) => e.code,
              'code',
              'deadline-exceeded',
            ),
          ),
        ]),
      );
    });

    test('cancelling closes the connection', () async {
      // A raw socket, because HttpServer does not notice the client leave
      // while its own response is still open.
      final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(raw.close);
      final closed = Completer<void>();
      raw.listen((socket) {
        var answered = false;
        socket.listen(
          (bytes) {
            if (answered || !latin1.decode(bytes).contains('\r\n\r\n')) {
              return;
            }
            answered = true;
            const chunk = 'data: {"message":1}\n\n';
            socket.write(
              'HTTP/1.1 200 OK\r\n'
              'content-type: text/event-stream\r\n'
              'transfer-encoding: chunked\r\n\r\n'
              '${chunk.length.toRadixString(16)}\r\n$chunk\r\n',
            );
          },
          onDone: closed.complete,
          onError: (Object _) => closed.complete(),
        );
      });
      final stream = streamCallable(
        Uri.parse('http://127.0.0.1:${raw.port}/p/r/fn'),
        null,
        headers: streamHeaders(),
        timeout: const Duration(seconds: 5),
      );
      expect(await stream.first, {'message': 1});
      await closed.future.timeout(const Duration(seconds: 5));
    });
  });
}
