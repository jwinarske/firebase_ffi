// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

/// The SDK's `firebase::firestore::Error`, as the codes `cloud_firestore`
/// reports.
///
/// The names are the FlutterFire Windows plugin's, which sits on the same C++
/// SDK, so an app sees the same code here as it does there. Keyed by the
/// enum's value, which is what crosses the FFI boundary.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_ffi/firestore.dart' as fdb;

const _codes = <int, String>{
  0: 'ok', // kErrorOk
  1: 'cancelled', // kErrorCancelled
  2: 'unknown', // kErrorUnknown
  3: 'invalid-argument', // kErrorInvalidArgument
  4: 'deadline-exceeded', // kErrorDeadlineExceeded
  5: 'not-found', // kErrorNotFound
  6: 'already-exists', // kErrorAlreadyExists
  7: 'permission-denied', // kErrorPermissionDenied
  8: 'resource-exhausted', // kErrorResourceExhausted
  9: 'failed-precondition', // kErrorFailedPrecondition
  10: 'aborted', // kErrorAborted
  11: 'out-of-range', // kErrorOutOfRange
  12: 'unimplemented', // kErrorUnimplemented
  13: 'internal', // kErrorInternal
  14: 'unavailable', // kErrorUnavailable
  15: 'data-loss', // kErrorDataLoss
  16: 'unauthenticated', // kErrorUnauthenticated
};

/// The plugin's code for a `firebase::firestore::Error` value. A value the
/// table does not name, such as the binding's own -1, is `unknown`.
String firestoreErrorCode(int sdkCode) => _codes[sdkCode] ?? 'unknown';

/// [e] as the exception `cloud_firestore` callers catch, for the operation
/// [what]. A value the table does not name keeps its number in the message,
/// since the code no longer says which one it was.
FirebaseException firestoreExceptionOf(fdb.FirestoreException e, String what) {
  final known = _codes[e.code];
  return FirebaseException(
    plugin: 'cloud_firestore',
    code: known ?? 'unknown',
    message: known == null
        ? '$what: ${e.message} (firestore error ${e.code})'
        : '$what: ${e.message}',
  );
}

/// [stream] with its binding errors as the plugin's, for the operation
/// [what].
Stream<T> withFirestoreErrors<T>(Stream<T> stream, String what) =>
    stream.handleError((Object e, StackTrace s) {
      if (e is fdb.FirestoreException) {
        Error.throwWithStackTrace(firestoreExceptionOf(e, what), s);
      }
      Error.throwWithStackTrace(e, s);
    });
