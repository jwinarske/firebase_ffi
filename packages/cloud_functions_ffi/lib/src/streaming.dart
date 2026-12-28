// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

/// Streaming callables, spoken over HTTP.
///
/// The desktop C++ SDK has no streaming call, so this speaks the callable
/// protocol itself: a POST of `{"data": ...}` asking for `text/event-stream`,
/// answered by server-sent events that each carry `message`, `result` or
/// `error`. The headers are the ones the other platforms send: the user's ID
/// token and the App Check token, when there are any.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';

/// Where a callable is served.
///
/// A URL is used as given. Otherwise an emulator [origin] serves it under
/// `/<project>/<region>/<name>`, and production at
/// `https://<region>-<project>.cloudfunctions.net/<name>`. A [region] that is
/// itself a URL is a custom domain, as on the web.
Uri callableUrl({
  Uri? uri,
  String? origin,
  String? name,
  required String region,
  required String projectId,
}) {
  if (uri != null) return uri;
  if (origin != null) return Uri.parse('$origin/$projectId/$region/$name');
  if (region.startsWith('http://') || region.startsWith('https://')) {
    return Uri.parse('$region/$name');
  }
  return Uri.parse('https://$region-$projectId.cloudfunctions.net/$name');
}

// The canonical codes, as the protocol names them in an error's `status`.
const _statusCodes = {
  'OK': 'ok',
  'CANCELLED': 'cancelled',
  'UNKNOWN': 'unknown',
  'INVALID_ARGUMENT': 'invalid-argument',
  'DEADLINE_EXCEEDED': 'deadline-exceeded',
  'NOT_FOUND': 'not-found',
  'ALREADY_EXISTS': 'already-exists',
  'PERMISSION_DENIED': 'permission-denied',
  'RESOURCE_EXHAUSTED': 'resource-exhausted',
  'FAILED_PRECONDITION': 'failed-precondition',
  'ABORTED': 'aborted',
  'OUT_OF_RANGE': 'out-of-range',
  'UNIMPLEMENTED': 'unimplemented',
  'INTERNAL': 'internal',
  'UNAVAILABLE': 'unavailable',
  'DATA_LOSS': 'data-loss',
  'UNAUTHENTICATED': 'unauthenticated',
};

/// The code for an HTTP status with no error body, as the web SDK maps it.
String codeForHttpStatus(int status) => switch (status) {
  200 => 'ok',
  400 => 'invalid-argument',
  401 => 'unauthenticated',
  403 => 'permission-denied',
  404 => 'not-found',
  409 => 'aborted',
  429 => 'resource-exhausted',
  499 => 'cancelled',
  500 => 'internal',
  501 => 'unimplemented',
  503 => 'unavailable',
  504 => 'deadline-exceeded',
  _ => 'unknown',
};

/// An `error` object from the protocol as the plugin's exception. A status the
/// protocol does not name is `internal`, as on the web.
FirebaseFunctionsException exceptionOfError(Object? error, int httpStatus) {
  if (error is Map) {
    final status = error['status'];
    final code = status is String
        ? _statusCodes[status] ?? 'internal'
        : codeForHttpStatus(httpStatus);
    final message = error['message'];
    return FirebaseFunctionsException(
      code: code,
      message: message is String ? message : code.toUpperCase(),
      details: decodeValue(error['details']),
    );
  }
  final code = codeForHttpStatus(httpStatus);
  return FirebaseFunctionsException(code: code, message: code.toUpperCase());
}

const _int64Type = 'type.googleapis.com/google.protobuf.Int64Value';
const _uint64Type = 'type.googleapis.com/google.protobuf.UInt64Value';

/// [v] as the protocol's JSON. An integer JavaScript cannot hold exactly goes
/// as an Int64Value, as the web SDK sends a long.
Object? encodeValue(Object? v) {
  if (v is int && (v > _maxSafe || v < -_maxSafe)) {
    return {'@type': _int64Type, 'value': '$v'};
  }
  if (v is Map) return v.map((k, e) => MapEntry('$k', encodeValue(e)));
  if (v is Iterable) return v.map(encodeValue).toList();
  return v;
}

const _maxSafe = 9007199254740991;

/// The protocol's JSON as a Dart value, with string-keyed maps so a caller's
/// cast to `Map<String, dynamic>` works. An Int64Value or UInt64Value becomes
/// an int.
Object? decodeValue(Object? v) {
  if (v is Map) {
    final type = v['@type'];
    if ((type == _int64Type || type == _uint64Type) && v['value'] is String) {
      return int.parse(v['value'] as String);
    }
    return v.map((k, e) => MapEntry('$k', decodeValue(e)));
  }
  if (v is List) return v.map(decodeValue).toList();
  return v;
}

/// Server-sent events from [lines]: each event's data lines joined, per the
/// event-stream format. Comments and fields other than `data` are skipped.
Stream<String> sseData(Stream<String> lines) async* {
  final data = <String>[];
  await for (final line in lines) {
    if (line.isEmpty) {
      if (data.isNotEmpty) yield data.join('\n');
      data.clear();
    } else if (line.startsWith('data:')) {
      final value = line.substring(5);
      data.add(value.startsWith(' ') ? value.substring(1) : value);
    }
  }
  if (data.isNotEmpty) yield data.join('\n');
}

/// The headers a streaming call carries, given the tokens there are.
Map<String, String> streamHeaders({String? idToken, String? appCheckToken}) => {
  HttpHeaders.contentTypeHeader: 'application/json',
  HttpHeaders.acceptHeader: 'text/event-stream',
  if (idToken != null) HttpHeaders.authorizationHeader: 'Bearer $idToken',
  if (appCheckToken != null) 'X-Firebase-AppCheck': appCheckToken,
};

/// A streaming call to [url] with [input], as the maps cloud_functions reads:
/// `{'message': chunk}` for each chunk, then `{'result': value}`.
///
/// [timeout] bounds the wait for the response to start, as the call's timeout
/// does on the other platforms; a chunk may take as long as the function
/// does. [timeLimit] bounds the whole stream. Cancelling the subscription
/// closes the connection.
Stream<Map<String, Object?>> streamCallable(
  Uri url,
  Object? input, {
  required Map<String, String> headers,
  required Duration timeout,
  Duration? timeLimit,
  HttpClient? client,
}) {
  final http = client ?? HttpClient();
  final events = _events(url, input, http, headers, timeout, timeLimit);
  // An async* generator runs its cleanup on cancel only once it next reaches
  // a yield, and a quiet stream may not get there for as long as the function
  // runs. Closing the client here ends the connection at once.
  StreamSubscription<Map<String, Object?>>? subscription;
  late final StreamController<Map<String, Object?>> out;
  out = StreamController(
    onListen: () {
      subscription = events.listen(
        out.add,
        onError: out.addError,
        onDone: out.close,
      );
    },
    onPause: () => subscription?.pause(),
    onResume: () => subscription?.resume(),
    onCancel: () {
      http.close(force: true);
      unawaited(subscription?.cancel());
      subscription = null;
    },
  );
  return out.stream;
}

Stream<Map<String, Object?>> _events(
  Uri url,
  Object? input,
  HttpClient http,
  Map<String, String> headers,
  Duration timeout,
  Duration? timeLimit,
) async* {
  var expired = false;
  final limit = timeLimit == null
      ? null
      : Timer(timeLimit, () {
          expired = true;
          http.close(force: true);
        });
  FirebaseFunctionsException deadlineExceeded() => FirebaseFunctionsException(
    code: 'deadline-exceeded',
    message: 'DEADLINE-EXCEEDED',
  );
  try {
    final HttpClientResponse response;
    try {
      final request = await http.postUrl(url).timeout(timeout);
      headers.forEach(request.headers.set);
      request.add(utf8.encode(jsonEncode({'data': encodeValue(input)})));
      response = await request.close().timeout(timeout);
    } on TimeoutException {
      throw deadlineExceeded();
    } on IOException catch (e) {
      if (expired) throw deadlineExceeded();
      throw FirebaseFunctionsException(code: 'unavailable', message: '$e');
    }

    if (response.statusCode != 200) {
      final body = await utf8.decodeStream(response);
      Object? error;
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) error = decoded['error'];
      } on FormatException {
        // Not the protocol's body: the HTTP status is all there is.
      }
      throw exceptionOfError(error, response.statusCode);
    }

    final events = sseData(
      response.transform(utf8.decoder).transform(const LineSplitter()),
    );
    try {
      await for (final data in events) {
        final Object? event;
        try {
          event = jsonDecode(data);
        } on FormatException {
          throw FirebaseFunctionsException(
            code: 'internal',
            message: 'Response is not valid JSON object.',
          );
        }
        if (event is! Map) continue;
        if (event.containsKey('error')) {
          throw exceptionOfError(event['error'], 200);
        }
        if (event.containsKey('message')) {
          yield {'message': decodeValue(event['message'])};
        } else if (event.containsKey('result')) {
          yield {'result': decodeValue(event['result'])};
          return;
        }
      }
    } on IOException catch (e) {
      if (expired) throw deadlineExceeded();
      throw FirebaseFunctionsException(code: 'unavailable', message: '$e');
    } on FormatException {
      // The body was not UTF-8.
      throw FirebaseFunctionsException(
        code: 'internal',
        message: 'Response is not valid JSON object.',
      );
    }
    if (expired) throw deadlineExceeded();
    throw FirebaseFunctionsException(
      code: 'internal',
      message: 'The stream ended without a result.',
    );
  } finally {
    limit?.cancel();
    http.close(force: true);
  }
}
