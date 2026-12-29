// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

// @Native bindings to the firebase_bridge.h C ABI.
//
// `hook/build.dart` emits libfirebase_ffi.so as a code asset under the id in
// @DefaultAsset below, and the VM resolves these externals against that asset.
// The asset table is the only mechanism the VM consults: a plain
// DynamicLibrary.open never sees it. The id must stay identical to the one the
// hook emits — a mismatch is not a build error, it surfaces as a symbol
// resolution failure at the first call.
@DefaultAsset('package:firebase_ffi/src/ffi/firebase_ffi_asset.dart')
library;

import 'dart:ffi';

/// Header at the front of every snapshot buffer, read in place out of the
/// external typed data rather than decoded.
final class FdbSnapshotHeader extends Struct {
  @Uint32()
  external int magic;
  @Uint32()
  external int version;
  @Int64()
  external int seq;
  @Int64()
  external int postedNs;
  @Uint32()
  external int valueLen;
  @Uint32()
  external int reserved;
}

const fdbSnapshotMagic = 0xFDB50000;

@Native<Int64 Function(Pointer<Void>)>(symbol: 'fdb_init_dart_api')
external int fdbInitDartApi(Pointer<Void> dartApiDlData);

@Native<Int64 Function()>(symbol: 'fdb_noop', isLeaf: true)
external int fdbNoop();

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size)>(
  symbol: 'fdb_set',
  isLeaf: true,
)
external int fdbSet(Pointer<Char> path, Pointer<Uint8> value, int len);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_listen')
external int fdbListen(Pointer<Char> path, int port);

@Native<Void Function(Int64)>(symbol: 'fdb_unlisten')
external void fdbUnlisten(int handle);

@Native<Void Function(Int64, Int64, Size)>(symbol: 'fdb_emit_snapshot')
external void fdbEmitSnapshot(int handle, int seq, int valueBytes);

@Native<Void Function(Int64, Int64, Size)>(symbol: 'fdb_emit_snapshot_copying')
external void fdbEmitSnapshotCopying(int handle, int seq, int valueBytes);

@Native<Int64 Function()>(symbol: 'fdb_now_ns', isLeaf: true)
external int fdbNowNs();

// ── v2: the real Database ───────────────────────────────────────────────────

@Native<Int64 Function()>(symbol: 'fdb_have_firebase', isLeaf: true)
external int fdbHaveFirebase();

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
  )
>(symbol: 'fdb_app_init')
external int fdbAppInit(
  Pointer<Char> appId,
  Pointer<Char> apiKey,
  Pointer<Char> projectId,
  Pointer<Char> databaseUrl,
  Pointer<Char> storageBucket,
);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
  )
>(symbol: 'fdb_app_create')
external int fdbAppCreate(
  Pointer<Char> name,
  Pointer<Char> appId,
  Pointer<Char> apiKey,
  Pointer<Char> projectId,
  Pointer<Char> databaseUrl,
  Pointer<Char> storageBucket,
);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_app_delete')
external int fdbAppDelete(Pointer<Char> name);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Char>)>(
  symbol: 'fdb_db_set_string',
)
external int fdbDbSetString(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Char> value,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_db_listen',
)
external int fdbDbListen(Pointer<Char> app, Pointer<Char> path, int port);

@Native<Void Function(Int64)>(symbol: 'fdb_db_unlisten')
external void fdbDbUnlisten(int handle);

// ── v2: authentication ──────────────────────────────────────────────────────

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_use_emulator',
)
external int fdbAuthUseEmulator(
  Pointer<Char> app,
  Pointer<Char> host,
  int port,
);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_auth_init')
external int fdbAuthInit(Pointer<Char> app);

@Native<Int64 Function(Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_sign_in_anonymously',
)
external int fdbAuthSignInAnonymously(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size, Int64)>(
  symbol: 'fdb_auth_sign_in_with_credential',
)
external int fdbAuthSignInWithCredential(
  Pointer<Char> app,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_sign_in_with_custom_token',
)
external int fdbAuthSignInWithCustomToken(
  Pointer<Char> app,
  Pointer<Char> token,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_create_user_with_email_and_password',
)
external int fdbAuthCreateUserWithEmailAndPassword(
  Pointer<Char> app,
  Pointer<Char> email,
  Pointer<Char> password,
  int port,
);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_auth_sign_out')
external int fdbAuthSignOut(Pointer<Char> app);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Size)>(
  symbol: 'fdb_auth_current_uid',
)
external int fdbAuthCurrentUid(Pointer<Char> app, Pointer<Char> out, int cap);

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size)>(
  symbol: 'fdb_auth_current_user',
)
external int fdbAuthCurrentUser(Pointer<Char> app, Pointer<Uint8> out, int cap);

@Native<Int64 Function(Pointer<Char>, Int32, Int64)>(symbol: 'fdb_auth_listen')
external int fdbAuthListen(Pointer<Char> app, int kind, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_send_password_reset_email',
)
external int fdbAuthSendPasswordResetEmail(
  Pointer<Char> app,
  Pointer<Char> email,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_auth_user_reload')
external int fdbAuthUserReload(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_auth_user_delete')
external int fdbAuthUserDelete(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_user_send_email_verification',
)
external int fdbAuthUserSendEmailVerification(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_user_verify_before_update_email',
)
external int fdbAuthUserVerifyBeforeUpdateEmail(
  Pointer<Char> app,
  Pointer<Char> email,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_user_update_password',
)
external int fdbAuthUserUpdatePassword(
  Pointer<Char> app,
  Pointer<Char> password,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_user_update_profile',
)
external int fdbAuthUserUpdateProfile(
  Pointer<Char> app,
  Pointer<Char> displayName,
  Pointer<Char> photoUrl,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size, Int64)>(
  symbol: 'fdb_auth_user_link_with_credential',
)
external int fdbAuthUserLinkWithCredential(
  Pointer<Char> app,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size, Int64)>(
  symbol: 'fdb_auth_user_reauthenticate',
)
external int fdbAuthUserReauthenticate(
  Pointer<Char> app,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_auth_user_unlink',
)
external int fdbAuthUserUnlink(
  Pointer<Char> app,
  Pointer<Char> providerId,
  int port,
);

// --- Firestore ------------------------------------------------------------

@Native<Int32 Function()>(symbol: 'fdb_have_firestore')
external int fdbHaveFirestore();

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_fs_use_emulator',
)
external int fdbFsUseEmulator(Pointer<Char> app, Pointer<Char> host, int port);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_fs_init')
external int fdbFsInit(Pointer<Char> app);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Uint8>,
    Size,
    Int32,
    Int64,
  )
>(symbol: 'fdb_fs_set')
external int fdbFsSet(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> cbor,
  int len,
  int merge,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_fs_query')
external int fdbFsQuery(
  Pointer<Char> app,
  Pointer<Char> collectionPath,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_fs_query_listen')
external int fdbFsQueryListen(
  Pointer<Char> app,
  Pointer<Char> collectionPath,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_fs_count')
external int fdbFsCount(
  Pointer<Char> app,
  Pointer<Char> collectionPath,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size, Int64)>(
  symbol: 'fdb_fs_batch_commit',
)
external int fdbFsBatchCommit(
  Pointer<Char> app,
  Pointer<Uint8> writes,
  int len,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_fs_txn_begin')
external int fdbFsTxnBegin(Pointer<Char> app, int port);

@Native<Int64 Function(Int64, Pointer<Char>, Int64)>(symbol: 'fdb_fs_txn_get')
external int fdbFsTxnGet(int txnId, Pointer<Char> docPath, int port);

@Native<Int64 Function(Int64, Pointer<Uint8>, Size)>(
  symbol: 'fdb_fs_txn_commit',
)
external int fdbFsTxnCommit(int txnId, Pointer<Uint8> writes, int len);

@Native<Int64 Function(Int64)>(symbol: 'fdb_fs_txn_abort')
external int fdbFsTxnAbort(int txnId);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_fs_get',
)
external int fdbFsGet(Pointer<Char> app, Pointer<Char> path, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_fs_delete',
)
external int fdbFsDelete(Pointer<Char> app, Pointer<Char> path, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_fs_listen',
)
external int fdbFsListen(Pointer<Char> app, Pointer<Char> path, int port);

@Native<Int64 Function(Int64)>(symbol: 'fdb_fs_unlisten')
external int fdbFsUnlisten(int listenerId);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_fs_sync_listen')
external int fdbFsSyncListen(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_fs_enable_network')
external int fdbFsEnableNetwork(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_fs_disable_network')
external int fdbFsDisableNetwork(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(
  symbol: 'fdb_fs_wait_for_pending_writes',
)
external int fdbFsWaitForPendingWrites(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(
  symbol: 'fdb_fs_clear_persistence',
)
external int fdbFsClearPersistence(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_fs_terminate')
external int fdbFsTerminate(Pointer<Char> app);

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size, Int64)>(
  symbol: 'fdb_fs_load_bundle',
)
external int fdbFsLoadBundle(
  Pointer<Char> app,
  Pointer<Uint8> bundle,
  int len,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int32, Int64)>(
  symbol: 'fdb_fs_named_query_get',
)
external int fdbFsNamedQueryGet(
  Pointer<Char> app,
  Pointer<Char> name,
  int source,
  int port,
);

@Native<Void Function(Int32)>(symbol: 'fdb_fs_set_logging')
external void fdbFsSetLogging(int enabled);

// --- Cloud Storage ---------------------------------------------------------

@Native<Int64 Function()>(symbol: 'fdb_have_storage')
external int fdbHaveStorage();

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_storage_init')
external int fdbStorageInit(Pointer<Char> app);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Int64,
    Int64,
  )
>(symbol: 'fdb_storage_put')
external int fdbStoragePut(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> bytes,
  int len,
  Pointer<Uint8> metadata,
  int metadataLen,
  int port,
  int progressPort,
);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Uint8>,
    Size,
    Int64,
    Int64,
  )
>(symbol: 'fdb_storage_put_file')
external int fdbStoragePutFile(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Char> file,
  Pointer<Uint8> metadata,
  int metadataLen,
  int port,
  int progressPort,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Char>, Int64, Int64)
>(symbol: 'fdb_storage_get_file')
external int fdbStorageGetFile(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Char> file,
  int port,
  int progressPort,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_storage_update_metadata')
external int fdbStorageUpdateMetadata(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> metadata,
  int metadataLen,
  int port,
);

@Native<Int64 Function(Int64, Int32)>(symbol: 'fdb_storage_task_control')
external int fdbStorageTaskControl(int task, int action);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Int64, Pointer<Char>, Int64)
>(symbol: 'fdb_storage_list')
external int fdbStorageList(
  Pointer<Char> app,
  Pointer<Char> path,
  int maxResults,
  Pointer<Char> pageToken,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64, Int64)>(
  symbol: 'fdb_storage_get',
)
external int fdbStorageGet(
  Pointer<Char> app,
  Pointer<Char> path,
  int capacity,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_storage_delete',
)
external int fdbStorageDelete(Pointer<Char> app, Pointer<Char> path, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_storage_metadata',
)
external int fdbStorageMetadata(
  Pointer<Char> app,
  Pointer<Char> path,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_storage_download_url',
)
external int fdbStorageDownloadUrl(
  Pointer<Char> app,
  Pointer<Char> path,
  int port,
);

// --- Cloud Functions -------------------------------------------------------

@Native<Int64 Function()>(symbol: 'fdb_have_functions')
external int fdbHaveFunctions();

@Native<Int64 Function(Pointer<Char>, Pointer<Char>)>(
  symbol: 'fdb_functions_init',
)
external int fdbFunctionsInit(Pointer<Char> app, Pointer<Char> region);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Char>)>(
  symbol: 'fdb_functions_use_emulator',
)
external int fdbFunctionsUseEmulator(
  Pointer<Char> app,
  Pointer<Char> region,
  Pointer<Char> origin,
);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    Int32,
    Pointer<Uint8>,
    Size,
    Int64,
  )
>(symbol: 'fdb_functions_call')
external int fdbFunctionsCall(
  Pointer<Char> app,
  Pointer<Char> region,
  Pointer<Char> target,
  int flags,
  Pointer<Uint8> args,
  int len,
  int port,
);

// --- Remote Config ---------------------------------------------------------

@Native<Int64 Function()>(symbol: 'fdb_have_remote_config')
external int fdbHaveRemoteConfig();

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_rc_init')
external int fdbRcInit(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Uint8>, Size, Int64)>(
  symbol: 'fdb_rc_set_defaults',
)
external int fdbRcSetDefaults(
  Pointer<Char> app,
  Pointer<Uint8> cbor,
  int len,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_rc_get_all')
external int fdbRcGetAll(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(
  symbol: 'fdb_rc_fetch_and_activate',
)
external int fdbRcFetchAndActivate(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_storage_use_emulator',
)
external int fdbStorageUseEmulator(
  Pointer<Char> app,
  Pointer<Char> host,
  int port,
);

@Native<Int64 Function()>(symbol: 'fdb_have_app_check')
external int fdbHaveAppCheck();

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_ac_use_debug_provider')
external int fdbAcUseDebugProvider(Pointer<Char> debugToken);

@Native<Int64 Function(Int64)>(symbol: 'fdb_ac_use_custom_provider')
external int fdbAcUseCustomProvider(int port);

@Native<Int64 Function(Int64, Pointer<Char>, Int64, Int64, Pointer<Char>)>(
  symbol: 'fdb_ac_supply_token',
)
external int fdbAcSupplyToken(
  int requestId,
  Pointer<Char> token,
  int expireMillis,
  int errorCode,
  Pointer<Char> message,
);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_ac_init')
external int fdbAcInit(Pointer<Char> app);

@Native<Int64 Function(Pointer<Char>, Int32, Int64)>(symbol: 'fdb_ac_get_token')
external int fdbAcGetToken(Pointer<Char> app, int forceRefresh, int port);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_ac_add_listener')
external int fdbAcAddListener(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_ac_remove_listener')
external int fdbAcRemoveListener(Pointer<Char> app);

@Native<Int64 Function(Pointer<Char>, Int64, Int64)>(symbol: 'fdb_rc_fetch')
external int fdbRcFetch(
  Pointer<Char> app,
  int cacheExpirationSeconds,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Int64)>(symbol: 'fdb_rc_activate')
external int fdbRcActivate(Pointer<Char> app, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Int64>, Size)>(
  symbol: 'fdb_rc_info',
)
external int fdbRcInfo(Pointer<Char> app, Pointer<Int64> out, int cap);

@Native<Int64 Function(Pointer<Char>, Pointer<Int64>, Size)>(
  symbol: 'fdb_rc_get_settings',
)
external int fdbRcGetSettings(Pointer<Char> app, Pointer<Int64> out, int cap);

@Native<Int64 Function(Pointer<Char>, Int64, Int64, Int64)>(
  symbol: 'fdb_rc_set_settings',
)
external int fdbRcSetSettings(
  Pointer<Char> app,
  int fetchTimeoutMs,
  int minimumIntervalMs,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>)>(
  symbol: 'fdb_rc_value_source',
)
external int fdbRcValueSource(Pointer<Char> app, Pointer<Char> key);

@Native<Int64 Function(Pointer<Char>, Int32)>(symbol: 'fdb_ac_set_auto_refresh')
external int fdbAcSetAutoRefresh(Pointer<Char> app, int enabled);

@Native<Int64 Function(Pointer<Char>, Int64)>(
  symbol: 'fdb_ac_limited_use_token',
)
external int fdbAcLimitedUseToken(Pointer<Char> app, int port);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_db_set')
external int fdbDbSet(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> cbor,
  int len,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_db_update')
external int fdbDbUpdate(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> cbor,
  int len,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_db_remove',
)
external int fdbDbRemove(Pointer<Char> app, Pointer<Char> path, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Char>, Size)>(
  symbol: 'fdb_db_push',
)
external int fdbDbPush(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Char> out,
  int cap,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_db_query_listen')
external int fdbDbQueryListen(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_db_child_listen')
external int fdbDbChildListen(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> spec,
  int specLen,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_db_on_disconnect_set')
external int fdbDbOnDisconnectSet(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> cbor,
  int len,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_db_on_disconnect_update')
external int fdbDbOnDisconnectUpdate(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> cbor,
  int len,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_db_on_disconnect_remove',
)
external int fdbDbOnDisconnectRemove(
  Pointer<Char> app,
  Pointer<Char> path,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_db_on_disconnect_cancel',
)
external int fdbDbOnDisconnectCancel(
  Pointer<Char> app,
  Pointer<Char> path,
  int port,
);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_db_go_offline')
external int fdbDbGoOffline(Pointer<Char> app);

@Native<Int64 Function(Pointer<Char>)>(symbol: 'fdb_db_go_online')
external int fdbDbGoOnline(Pointer<Char> app);

@Native<Int64 Function(Pointer<Char>, Int32)>(
  symbol: 'fdb_db_set_persistence_enabled',
)
external int fdbDbSetPersistenceEnabled(Pointer<Char> app, int enabled);

@Native<Int64 Function(Pointer<Char>, Int64)>(
  symbol: 'fdb_db_set_persistence_cache_size',
)
external int fdbDbSetPersistenceCacheSize(Pointer<Char> app, int bytes);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_db_use_emulator',
)
external int fdbDbUseEmulator(Pointer<Char> app, Pointer<Char> host, int port);

@Native<Int64 Function(Pointer<Char>, Pointer<Char>, Int64)>(
  symbol: 'fdb_db_txn_run',
)
external int fdbDbTxnRun(Pointer<Char> app, Pointer<Char> path, int port);

@Native<Int64 Function(Int64, Pointer<Uint8>, Size, Int32)>(
  symbol: 'fdb_db_txn_apply',
)
external int fdbDbTxnApply(int txnId, Pointer<Uint8> cbor, int len, int abort);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Uint8>,
    Size,
    Pointer<Char>,
    Int64,
  )
>(symbol: 'fdb_fs_sum')
external int fdbFsSum(
  Pointer<Char> app,
  Pointer<Char> collectionPath,
  Pointer<Uint8> spec,
  int specLen,
  Pointer<Char> field,
  int port,
);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Uint8>,
    Size,
    Pointer<Char>,
    Int64,
  )
>(symbol: 'fdb_fs_average')
external int fdbFsAverage(
  Pointer<Char> app,
  Pointer<Char> collectionPath,
  Pointer<Uint8> spec,
  int specLen,
  Pointer<Char> field,
  int port,
);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Int64,
  )
>(symbol: 'fdb_db_set_with_priority')
external int fdbDbSetWithPriority(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> cbor,
  int len,
  Pointer<Uint8> prio,
  int prioLen,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int64)
>(symbol: 'fdb_db_set_priority')
external int fdbDbSetPriority(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> prio,
  int prioLen,
  int port,
);

@Native<
  Int64 Function(Pointer<Char>, Pointer<Char>, Pointer<Uint8>, Size, Int32)
>(symbol: 'fdb_db_keep_synced')
external int fdbDbKeepSynced(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> spec,
  int specLen,
  int keep,
);

@Native<Int64 Function(Pointer<Char>)>(
  symbol: 'fdb_db_purge_outstanding_writes',
)
external int fdbDbPurgeOutstandingWrites(Pointer<Char> app);

@Native<
  Int64 Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Int64,
  )
>(symbol: 'fdb_db_on_disconnect_set_with_priority')
external int fdbDbOnDisconnectSetWithPriority(
  Pointer<Char> app,
  Pointer<Char> path,
  Pointer<Uint8> cbor,
  int len,
  Pointer<Uint8> prio,
  int prioLen,
  int port,
);

@Native<Int64 Function(Pointer<Char>, Int32, Int64)>(
  symbol: 'fdb_auth_id_token',
)
external int fdbAuthIdToken(Pointer<Char> app, int forceRefresh, int port);
