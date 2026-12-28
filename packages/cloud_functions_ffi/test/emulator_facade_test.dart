// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

// cloud_functions, unchanged, against the Functions emulator. Nothing here
// mentions firebase_ffi.
//
// The callables are the ones in packages/firebase_ffi/test/emulator/functions:
// echo returns its argument, add sums two numbers, boom throws, where is
// deployed to europe-west1 only, countdown streams, and streamBoom streams a
// chunk and then throws.
//
// Skipped without FIREBASE_EMULATOR_HOST.
@TestOn('vm')
library;

import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_functions_ffi/cloud_functions_ffi.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_ffi/firebase_auth_ffi.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_ffi/firebase_core_ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _projectId = 'fdb-emulator';

void main() {
  final host = Platform.environment['FIREBASE_EMULATOR_HOST'] ?? '';
  if (host.isEmpty) {
    print('FIREBASE_EMULATOR_HOST unset — Functions façade tests skipped');
    return;
  }
  final fnPort =
      int.tryParse(
        Platform.environment['FIREBASE_FUNCTIONS_EMULATOR_PORT'] ?? '',
      ) ??
      5001;
  final authPort =
      int.tryParse(Platform.environment['FIREBASE_AUTH_EMULATOR_PORT'] ?? '') ??
      9099;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The test binding answers every dart:io HTTP request with 400. stream()
    // speaks HTTP itself, so these tests need the real client.
    HttpOverrides.global = null;
    // See firebase_auth_ffi: a test binding reports Android, and
    // useFunctionsEmulator rewrites the host to 10.0.2.2 there. This is the
    // Linux implementation.
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    FirebaseCoreFfi.registerWith();
    FirebaseAuthFfi.registerWith();
    CloudFunctionsFfi.registerWith();

    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'emulator-does-not-check-this',
        appId: '1:1:android:1',
        messagingSenderId: '1',
        projectId: _projectId,
      ),
    );
    FirebaseFunctions.instance.useFunctionsEmulator(host, fnPort);
    await FirebaseAuth.instance.useAuthEmulator(host, authPort);
  });

  tearDownAll(() => debugDefaultTargetPlatformOverride = null);

  test('a callable round trips its argument', () async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('echo')
        .call<Map<String, dynamic>>({
          'text': 'hello',
          'n': 42,
          // A double, which the CBOR encoder writes in the narrowest float
          // that holds it. Reading that width back wrongly gave 0.0 once.
          'ratio': 1.5,
          'nested': {'deep': true},
        });

    final received = result.data['received'] as Map;
    expect(received['text'], 'hello');
    expect(received['n'], 42);
    expect(received['ratio'], closeTo(1.5, 1e-9));
    expect((received['nested'] as Map)['deep'], true);
  });

  test('a numeric result comes back as a number', () async {
    final result = await FirebaseFunctions.instance.httpsCallable('add').call({
      'a': 20,
      'b': 22,
    });
    expect(result.data, 42);
  });

  test(
    'a callable that throws surfaces as a FirebaseFunctionsException',
    () async {
      // The type is what matters: an app catching FirebaseFunctionsException on
      // Android has to catch the same thing here, or the façade is a lookalike.
      await expectLater(
        FirebaseFunctions.instance.httpsCallable('boom').call(),
        throwsA(isA<FirebaseFunctionsException>()),
      );
    },
  );

  test('a callable is reached by its URL', () async {
    final result = await FirebaseFunctions.instance
        .httpsCallableFromUri(
          Uri.parse('http://$host:$fnPort/$_projectId/us-central1/add'),
        )
        .call({'a': 20, 'b': 22});
    expect(result.data, 42);
  });

  test('a second region is served alongside the first', () async {
    final eu = FirebaseFunctions.instanceFor(region: 'europe-west1')
      ..useFunctionsEmulator(host, fnPort);

    // `where` is deployed to europe-west1 only.
    expect((await eu.httpsCallable('where').call()).data, 'europe-west1');
    await expectLater(
      FirebaseFunctions.instance.httpsCallable('where').call(),
      throwsA(isA<FirebaseFunctionsException>()),
    );
    expect(
      (await FirebaseFunctions.instance.httpsCallable('add').call({
        'a': 2,
        'b': 3,
      })).data,
      5,
    );
  });

  test('a named app has its own Functions', () async {
    final named = await Firebase.initializeApp(
      name: 'secondary',
      options: const FirebaseOptions(
        apiKey: 'emulator-does-not-check-this',
        appId: '1:1:android:1',
        messagingSenderId: '1',
        projectId: _projectId,
      ),
    );
    final functions = FirebaseFunctions.instanceFor(app: named)
      ..useFunctionsEmulator(host, fnPort);
    expect(functions.app.name, 'secondary');

    expect(
      (await functions.httpsCallable('add').call({'a': 4, 'b': 5})).data,
      9,
    );

    // Deleting the app waits for a call on it, and takes its Functions.
    final slow = functions.httpsCallable('slow').call({'ms': 300});
    await named.delete();
    expect((await slow).data, 'done');
    await expectLater(
      functions.httpsCallable('add').call({'a': 1, 'b': 1}),
      throwsStateError,
    );

    // The default app's is untouched.
    expect(
      (await FirebaseFunctions.instance.httpsCallable('add').call({
        'a': 2,
        'b': 3,
      })).data,
      5,
    );
  });

  test('a stream yields its chunks, then the result', () async {
    final events = await FirebaseFunctions.instance
        .httpsCallable('countdown')
        .stream<int, String>({'from': 3})
        .toList();
    expect(
      [
        for (final e in events)
          if (e is Chunk<int, String>) e.partialData,
      ],
      [3, 2, 1],
    );
    expect(events.last, isA<Result<int, String>>());
    expect((events.last as Result<int, String>).result.data, 'liftoff');
  });

  test(
    'a callable that does not stream answers a stream with its result',
    () async {
      final events = await FirebaseFunctions.instance
          .httpsCallable('add')
          .stream<Object?, int>({'a': 20, 'b': 22})
          .toList();
      expect(events, hasLength(1));
      expect((events.single as Result<Object?, int>).result.data, 42);
    },
  );

  test(
    'a stream that fails surfaces as a FirebaseFunctionsException',
    () async {
      final stream = FirebaseFunctions.instance
          .httpsCallable('streamBoom')
          .stream<String, Object?>();
      await expectLater(
        stream,
        emitsInOrder([
          isA<Chunk<String, Object?>>().having(
            (c) => c.partialData,
            'partialData',
            'first',
          ),
          emitsError(
            isA<FirebaseFunctionsException>()
                .having((e) => e.code, 'code', 'failed-precondition')
                .having((e) => e.message, 'message', 'deliberate failure'),
          ),
        ]),
      );
    },
  );

  test('a stream reaches a callable by URL and in another region', () async {
    final byUrl = await FirebaseFunctions.instance
        .httpsCallableFromUri(
          Uri.parse('http://$host:$fnPort/$_projectId/us-central1/countdown'),
        )
        .stream<int, String>({'from': 1})
        .toList();
    expect(byUrl.whereType<Chunk<int, String>>(), hasLength(1));

    final eu = FirebaseFunctions.instanceFor(region: 'europe-west1')
      ..useFunctionsEmulator(host, fnPort);
    final events = await eu
        .httpsCallable('where')
        .stream<Object?, String>()
        .toList();
    expect(
      (events.single as Result<Object?, String>).result.data,
      'europe-west1',
    );
  });

  test('a stream calls as the signed-in user', () async {
    final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
    addTearDown(FirebaseAuth.instance.signOut);
    final events = await FirebaseFunctions.instance
        .httpsCallable('whoami')
        .stream<Object?, String?>()
        .toList();
    expect((events.single as Result<Object?, String?>).result.data, user.uid);
  });

  test('an aborted stream fails as cancelled before it is sent', () async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'countdown',
      options: HttpsCallableOptions(webAbortSignal: Abort('not wanted')),
    );
    await expectLater(
      callable.stream<int, String>({'from': 1}),
      emitsError(
        isA<FirebaseFunctionsException>()
            .having((e) => e.code, 'code', 'cancelled')
            .having((e) => e.message, 'message', 'not wanted'),
      ),
    );
  });
}
