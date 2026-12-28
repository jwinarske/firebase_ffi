// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

/// The `cloud_functions` implementation for desktop Linux.
///
/// Callables route to the C++ SDK, by name or by URL, one SDK instance per
/// region. Arguments and results cross as CBOR through the same codec the
/// Realtime Database uses, so a map of scalars, lists and nested maps arrives
/// as itself rather than as JSON text.
///
/// The desktop SDK has no streaming call, so `stream()` speaks the callable
/// protocol over HTTP itself, with the same tokens the SDK would send.
library;

import 'dart:async';

import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_ffi/app_check.dart' as fac;
import 'package:firebase_ffi/auth.dart' as fauth;
import 'package:firebase_ffi/functions.dart' as fdb;

import 'src/streaming.dart';

/// Registered by Flutter on Linux via `dartPluginClass`.
class CloudFunctionsFfi extends FirebaseFunctionsPlatform {
  CloudFunctionsFfi({FirebaseApp? app, String region = _defaultRegion})
    : super(app, region);

  // What the SDK uses when no region is given, and what cloud_functions
  // defaults to. Named rather than repeated so the two cannot drift.
  static const _defaultRegion = 'us-central1';

  /// Called by the Flutter plugin registrant.
  static void registerWith() {
    FirebaseFunctionsPlatform.instance = CloudFunctionsFfi();
  }

  /// The app as the binding names it: null for the default one. Each app has
  /// its own Functions on the native side, and calls as its own user.
  String? get _app {
    final name = app?.name;
    return name == null || name == defaultFirebaseAppName ? null : name;
  }

  // The binding keeps a Functions per region of the default app, and each
  // keeps its own emulator origin. These are what has been set up so far, for
  // every instance of this class: cloud_functions makes a new delegate per
  // instanceFor().
  static final _regions = <String>{};
  static final _origins = <String, String>{};

  // A named app is asked each time and remembers nothing here. It can be
  // deleted and made again under an instance that outlives it, and the new
  // one has neither the region nor the origin the old one was given. Both
  // calls cost a lookup.
  void _ensureFunctions() {
    final named = _app;
    if (named != null) {
      fdb.initFunctions(region: region, app: named);
      return;
    }
    if (_regions.contains(region)) return;
    fdb.initFunctions(region: region);
    _regions.add(region);
  }

  // The origin arrives per callable rather than once, because cloud_functions
  // holds it and passes it down. The SDK takes it once, on the instance.
  void _applyOrigin(String? origin) {
    if (origin == null) return;
    final named = _app;
    if (named != null) {
      fdb.useFunctionsEmulator(origin, region: region, app: named);
      return;
    }
    if (origin == _origins[region]) return;
    fdb.useFunctionsEmulator(origin, region: region);
    _origins[region] = origin;
  }

  @override
  FirebaseFunctionsPlatform delegateFor({FirebaseApp? app, String? region}) =>
      CloudFunctionsFfi(app: app, region: region ?? _defaultRegion);

  @override
  HttpsCallablePlatform httpsCallable(
    String? origin,
    String name,
    HttpsCallableOptions options,
  ) => FfiHttpsCallable(this, origin, name, options, null);

  @override
  HttpsCallablePlatform httpsCallableWithUri(
    String? origin,
    Uri uri,
    HttpsCallableOptions options,
  ) => FfiHttpsCallable(this, origin, null, options, uri);
}

/// One callable, resolved by name or by URL.
class FfiHttpsCallable extends HttpsCallablePlatform {
  FfiHttpsCallable(
    CloudFunctionsFfi super.functions,
    super.origin,
    super.name,
    super.options,
    super.uri,
  );

  CloudFunctionsFfi get _functions => functions as CloudFunctionsFfi;

  @override
  Future<dynamic> call([dynamic parameters]) async {
    _functions._ensureFunctions();
    _functions._applyOrigin(origin);
    try {
      final call = fdb.CallOptions(
        region: _functions.region,
        limitedUseAppCheckToken: options.limitedUseAppCheckToken,
        app: _functions._app,
      );
      // A URL goes to the SDK as given, emulator origin or not.
      final result = uri != null
          ? await fdb.callFunctionAtUrl('$uri', parameters, call)
          : await fdb.callFunction(name!, parameters, call);
      return _fromFfi(result);
    } on fdb.FunctionsException catch (e) {
      // The platform interface's own type, so a caller catching
      // FirebaseFunctionsException catches this the way it does on Android.
      throw FirebaseFunctionsException(
        code: _codeFor(e),
        message: e.message,
        details: null,
      );
    }
  }

  @override
  Stream<dynamic> stream(Object? parameters) async* {
    final signal = options.webAbortSignal;
    if (signal is Abort) {
      throw FirebaseFunctionsException(
        code: 'cancelled',
        message: '${signal.reason ?? 'CANCELLED'}',
      );
    }
    final app = _functions.app ?? Firebase.app();
    final url = callableUrl(
      uri: uri,
      origin: origin,
      name: name,
      region: _functions.region,
      projectId: app.options.projectId,
    );
    final headers = streamHeaders(
      idToken: await _idToken(),
      appCheckToken: await _appCheckToken(),
    );
    yield* streamCallable(
      url,
      parameters,
      headers: headers,
      timeout: options.timeout,
      timeLimit: signal is TimeLimit ? signal.time : null,
    );
  }

  // The signed-in user's token, or none. As on the other platforms a call
  // goes out without one when there is no user, or no auth in this build, or
  // the token cannot be had; the function decides whether that is enough.
  Future<String?> _idToken() async {
    final app = _functions._app;
    try {
      if (fauth.currentUid(app: app) == null) return null;
      return await fauth.idToken(app: app);
    } on Object {
      return null;
    }
  }

  // The App Check token, or none when App Check is not set up for this app.
  Future<String?> _appCheckToken() async {
    final app = _functions._app;
    try {
      final token = options.limitedUseAppCheckToken
          ? await fac.limitedUseAppCheckToken(app: app)
          : await fac.appCheckToken(app: app);
      return token.token;
    } on Object {
      return null;
    }
  }

  // The SDK reports a numeric error; cloud_functions callers expect the
  // canonical gRPC name. Only the ones the desktop SDK actually produces are
  // mapped -- inventing the rest would claim a precision this does not have.
  static String _codeFor(fdb.FunctionsException e) {
    final message = e.message.toLowerCase();
    if (message.contains('not found')) return 'not-found';
    if (message.contains('unauthenticated')) return 'unauthenticated';
    if (message.contains('permission')) return 'permission-denied';
    return 'unknown';
  }
}

// CBOR decodes a map as Map<Object?, Object?>, and cloud_functions casts a
// result to whatever the caller asked for -- `call<Map<String, dynamic>>()`
// throws on the untyped one. Re-keying is what makes the cast the caller
// writes on Android work here too.
Object? _fromFfi(Object? v) {
  if (v is Map) {
    return v.map((k, e) => MapEntry('$k', _fromFfi(e)));
  }
  if (v is List) return v.map(_fromFfi).toList();
  return v;
}
