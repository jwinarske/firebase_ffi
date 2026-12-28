// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

import 'package:cloud_firestore_ffi/src/error_codes.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_ffi/firestore.dart' as fdb;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the SDK\'s errors carry the plugin\'s codes', () {
    expect(firestoreErrorCode(1), 'cancelled');
    expect(firestoreErrorCode(5), 'not-found');
    expect(firestoreErrorCode(7), 'permission-denied');
    expect(firestoreErrorCode(9), 'failed-precondition');
    expect(firestoreErrorCode(16), 'unauthenticated');
  });

  test('one the table does not name is unknown', () {
    expect(firestoreErrorCode(-1), 'unknown');
    expect(firestoreErrorCode(99), 'unknown');
  });

  test('a named error keeps the SDK\'s message', () {
    final e = firestoreExceptionOf(
      const fdb.FirestoreException(9, 'needs an index', 'query'),
      'query',
    );
    expect(e.plugin, 'cloud_firestore');
    expect(e.code, 'failed-precondition');
    expect(e.message, 'query: needs an index');
  });

  test('an unnamed error keeps its number', () {
    final e = firestoreExceptionOf(
      const fdb.FirestoreException(-1, 'failed', 'transaction'),
      'transaction get',
    );
    expect(e.code, 'unknown');
    expect(e.message, 'transaction get: failed (firestore error -1)');
  });

  test('a listener\'s binding error arrives as the plugin\'s', () async {
    final stream = withFirestoreErrors(
      Stream<int>.error(
        const fdb.FirestoreException(7, 'denied', 'onDocument'),
      ),
      'snapshots',
    );
    await expectLater(
      stream,
      emitsError(
        isA<FirebaseException>()
            .having((e) => e.code, 'code', 'permission-denied')
            .having((e) => e.message, 'message', 'snapshots: denied'),
      ),
    );
  });

  test('any other error passes through', () async {
    final stream = withFirestoreErrors(
      Stream<int>.error(StateError('closed')),
      'snapshots',
    );
    await expectLater(stream, emitsError(isA<StateError>()));
  });
}
