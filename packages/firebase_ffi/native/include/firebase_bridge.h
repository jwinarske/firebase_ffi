// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

// C ABI for the firebase_ffi transport prototype.
//
// Two of the native_comms channels, shaped the way a Realtime Database plugin
// would use them:
//
//   Channel A  — Dart calls in directly (fdb_set). A write is a small argument
//                list and a handoff; the FFI call is the whole cost on this
//                side, so it is measured as dispatch, not as round trip.
//
//   Channel B1 — C++ posts a serialized snapshot to a Dart ReceivePort as
//                Dart_CObject_kExternalTypedData. The Dart Uint8List's backing
//                store *is* the malloc'd buffer; nothing is copied after the
//                one serialization, which a DataSnapshot forces anyway because
//                it dies when the listener callback returns.
//
// Deliberately free of any Firebase dependency: this measures the transport,
// and entangling the SDK build would put its link environment in the way of the
// numbers. See README for what wiring the real Database adds.

#ifndef FIREBASE_DB_BRIDGE_H_
#define FIREBASE_DB_BRIDGE_H_

#include <stddef.h>
#include <stdint.h>

// The library is built with hidden visibility, so the ABI is opted in
// explicitly. Without this the symbols exist in the object file and are absent
// from the dynamic table, which the VM reports as an unresolved native
// function at the first call rather than as a link error.
#if defined(_WIN32)
#define FDB_EXPORT __declspec(dllexport)
#else
#define FDB_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Hands the VM's dart_api_dl function table to the library. Must be called
// once, before anything that posts to a port; Dart_PostCObject_DL is a null
// pointer until it returns.
FDB_EXPORT int64_t fdb_init_dart_api(void* dart_api_dl_data);

// ── Channel A ───────────────────────────────────────────────────────────────

// A write, shaped like DatabaseReference::SetValue: a path and an encoded
// payload the caller owns for the duration of the call. Returns a request id.
//
// The real implementation would hand `value` to the SDK and complete a Future;
// here it does the argument marshalling and returns, which is the part FFI
// changes. Network time is not this layer's to measure.
FDB_EXPORT int64_t fdb_set(const char* path, const uint8_t* value, size_t len);

// The floor for an FFI call: no work, no allocation. Subtracting this from
// fdb_set isolates argument marshalling from call overhead.
FDB_EXPORT int64_t fdb_noop(void);

// ── Channel B1 ──────────────────────────────────────────────────────────────

// Registers `port` as the sink for snapshots on `path` and returns a listener
// handle. Mirrors Query::AddValueListener, whose callbacks arrive on an SDK
// thread -- which is the point: Dart_PostCObject_DL is safe from any thread,
// so there is no marshal to a platform thread the way a method channel needs.
FDB_EXPORT int64_t fdb_listen(const char* path, int64_t port);

// Stops a listener. Safe to call once per handle.
FDB_EXPORT void fdb_unlisten(int64_t handle);

// Emits one synthetic snapshot of `value_bytes` payload to the listener's port,
// from a worker thread, exactly as a value event would arrive. `seq` is echoed
// in the header so Dart can pair a receipt with its send.
//
// The payload is a tagged tree flattened into one buffer -- the shape a
// Variant has to take to cross as a single external typed data object.
FDB_EXPORT void fdb_emit_snapshot(int64_t handle, int64_t seq, size_t value_bytes);

// Same payload, posted as a plain Dart_CObject_kTypedData instead of
// kExternalTypedData: the VM copies the bytes into a new Dart heap allocation.
// This is the comparison point -- it is what any codec-based channel does at
// minimum, before its own encode and decode.
FDB_EXPORT void fdb_emit_snapshot_copying(int64_t handle, int64_t seq, size_t value_bytes);

// Monotonic nanoseconds from the same clock the library timestamps with, so
// Dart can measure post-to-receive against a single time base.
FDB_EXPORT int64_t fdb_now_ns(void);

// ── v2: the real Database, present only when built with the SDK ─────────────
//
// fdb_have_firebase() reports whether this build linked it, so a caller can
// fall back to the synthetic transport path rather than failing to resolve a
// symbol that is not there.
FDB_EXPORT int64_t fdb_have_firebase(void);

// Creates the App and Database. Returns 0, or negative on failure. Safe to
// call more than once; later calls are no-ops.
FDB_EXPORT int64_t fdb_app_init(const char* app_id, const char* api_key,
                                const char* project_id,
                                const char* database_url,
                                const char* storage_bucket);

// A second app, by name, beside the default one. Returns 0, -1 if the SDK
// refused, -2 for an empty name, -3 if the name is taken.
FDB_EXPORT int64_t fdb_app_create(const char* name, const char* app_id,
                                  const char* api_key, const char* project_id,
                                  const char* database_url,
                                  const char* storage_bucket);

// Destroys an app made by fdb_app_create, and what each product holds on it.
//
//   Auth       a call still waiting is not answered
//   Database   transactions are aborted and waited for; a write still
//              pending fails as canceled, and each listener gets an error
//   Storage    transfers are canceled, other requests waited for
//   Functions  calls are waited for
//   Firestore  transactions are aborted and waited for; whatever else was
//              pending fails as canceled, and each listener gets an error
//
// Each wait is up to five seconds, which this blocks for. The default app is
// not deletable: every product holds it for the life of the process. Returns
// 0, -1 if there is no such app, -2 for an empty name, -4, with the app left
// as it was, if something outlasted its wait. A Storage request the SDK is
// retrying can do that for as long as its retry window.
FDB_EXPORT int64_t fdb_app_delete(const char* name);

// The Database calls take the app first: null or empty for the default one,
// else the name fdb_app_create was given. Each app's Database is created on
// first use, from the database url the app was given, and a call on an app
// with none answers -1. No Database keeps a disk cache.
//
// DatabaseReference::SetValue with a string payload.
FDB_EXPORT int64_t fdb_db_set_string(const char* app, const char* path,
                                     const char* value);

// Query::AddValueListener. Snapshots arrive on the port in the same framing
// fdb_emit_snapshot uses, with a serialized Variant as the payload.
/* The value operations. fdb_db_set_string above stays because the transport
 * benchmark measures it and is fire-and-forget by design; these answer on a
 * port, because an app that cannot tell whether a write landed cannot retry.
 *
 *   set     SetValue, replacing whatever was there
 *   update  UpdateChildren -- writes the named children, leaves the rest.
 *           Not SetValue with a partial map, which would delete the rest.
 *   remove  RemoveValue
 *
 * There is no one-shot read. DatabaseReference::GetValue on desktop is a
 * single-shot listener that completes on the first event, and for a path with
 * nothing cached that event is the empty local state -- it answers null for
 * data that exists on the server. Reads go through fdb_db_listen, which does
 * receive the server's value.
 *   push    PushChild, whose key is generated locally with no request, so it
 *           is returned rather than posted. Returns the key length, or
 *           negative; -4 means the buffer was too small.
 */
FDB_EXPORT int64_t fdb_db_set(const char* app, const char* path,
                              const uint8_t* cbor, size_t len, int64_t port);
FDB_EXPORT int64_t fdb_db_update(const char* app, const char* path,
                                 const uint8_t* cbor, size_t len, int64_t port);
FDB_EXPORT int64_t fdb_db_remove(const char* app, const char* path,
                                 int64_t port);

/* A priority orders a node among its siblings, and orderByPriority reads it.
 *
 * set_with_priority writes both in one operation, because that is what the SDK
 * does: setting a value and then its priority is two writes, and a listener
 * sees the node between them in the old order.
 *
 * keep_synced holds a location in cache with no listener attached, so a later
 * read is served locally. It answers immediately -- the SDK takes the
 * instruction rather than completing an operation.
 *
 * purge_outstanding_writes drops writes that have not reached the server and
 * fails their futures, which is the point: an app that gave up needs to hear
 * that a write will not land rather than wait. */
FDB_EXPORT int64_t fdb_db_set_with_priority(const char* app, const char* path,
                                            const uint8_t* cbor, size_t len,
                                            const uint8_t* prio,
                                            size_t prio_len, int64_t port);
FDB_EXPORT int64_t fdb_db_set_priority(const char* app, const char* path,
                                       const uint8_t* prio, size_t prio_len,
                                       int64_t port);
FDB_EXPORT int64_t fdb_db_keep_synced(const char* app, const char* path,
                                      const uint8_t* spec, size_t spec_len,
                                      int32_t keep);
FDB_EXPORT int64_t fdb_db_purge_outstanding_writes(const char* app);
FDB_EXPORT int64_t fdb_db_push(const char* app, const char* path, char* out,
                               size_t cap);

/* What the server should do if this client goes away without saying goodbye.
 *
 * Registered with the server now and carried out by it on disconnect, which is
 * the only cleanup that survives a device losing power rather than shutting
 * down: nothing on the device gets to run at that point.
 *
 * What completes on `port` is the registration. Whether the server later
 * carries it out is not something a client can observe, and reporting it as
 * though it were the write would claim more than is known.
 *
 * cancel drops every registration for the path, not only the last.
 */
FDB_EXPORT int64_t fdb_db_on_disconnect_set(const char* app, const char* path,
                                            const uint8_t* cbor, size_t len,
                                            int64_t port);
FDB_EXPORT int64_t fdb_db_on_disconnect_update(const char* app,
                                               const char* path,
                                               const uint8_t* cbor, size_t len,
                                               int64_t port);
FDB_EXPORT int64_t fdb_db_on_disconnect_set_with_priority(
    const char* app, const char* path, const uint8_t* cbor, size_t len,
    const uint8_t* prio, size_t prio_len, int64_t port);
FDB_EXPORT int64_t fdb_db_on_disconnect_remove(const char* app,
                                               const char* path, int64_t port);
FDB_EXPORT int64_t fdb_db_on_disconnect_cancel(const char* app,
                                               const char* path, int64_t port);

/* Drops the connection and restores it. Bound because it is the only way to
 * see a disconnect handler actually run -- registering one is easy to verify,
 * and whether the server carries it out is the part that matters. */
/* Transactions.
 *
 * The SDK calls its handler on its own thread and wants a decision before that
 * call returns; the handler lives in Dart. So the SDK's thread is parked while
 * the current value goes to `port`, and fdb_db_txn_apply wakes it with the
 * answer -- the same shape the Firestore transactions use.
 *
 * Each attempt arrives with an increasing seq. The SDK re-runs the handler
 * when the value changed underneath, so a handler must expect to run more than
 * once and must not carry state between attempts.
 *
 * The terminal event has seq 0 and carries the committed value; a negative seq
 * carries the reason it failed.
 *
 * The parked thread is the database's own scheduler thread, so a handler that
 * tried to make another database call would be waiting on the thread it has
 * stopped. Handlers decide from the value they are given and nothing else.
 *
 * fdb_db_txn_apply: `abort` non-zero abandons the transaction. Otherwise the
 * CBOR is the new value, and a null pointer with len 0 writes null.
 */
FDB_EXPORT int64_t fdb_db_txn_run(const char* app, const char* path,
                                  int64_t port);
FDB_EXPORT int64_t fdb_db_txn_apply(int64_t txn_id, const uint8_t* cbor,
                                    size_t len, int32_t abort);

FDB_EXPORT int64_t fdb_db_go_offline(const char* app);
FDB_EXPORT int64_t fdb_db_go_online(const char* app);

/* The on-disk cache, and its size in bytes. Both take effect only before the
 * app's first database operation, and are ignored after it, as on Android.
 * -1 when the app has no database. */
FDB_EXPORT int64_t fdb_db_set_persistence_enabled(const char* app,
                                                  int32_t enabled);
FDB_EXPORT int64_t fdb_db_set_persistence_cache_size(const char* app,
                                                     int64_t bytes);

/* Point the app's Database at a local emulator; before its first operation,
 * which is when the SDK fixes the url. -1 when the app has no database, -2 for
 * a bad host or port, -3 once the Database is in use. */
FDB_EXPORT int64_t fdb_db_use_emulator(const char* app, const char* host,
                                       int64_t port);

FDB_EXPORT int64_t fdb_db_listen(const char* app, const char* path,
                                 int64_t port);

/* The same, with a query applied. `spec` is a CBOR map, or null for the whole
 * node:
 *
 *   {"orderBy": "child"|"key"|"value"|"priority",
 *    "orderByPath": "a/b",                      -- with orderBy "child"
 *    "startAt": v, "startAtKey": "k",
 *    "endAt":   v, "endAtKey":   "k",
 *    "equalTo": v, "equalToKey": "k",
 *    "limitToFirst": n, "limitToLast": n}
 *
 * Returns a handle for fdb_db_unlisten, or -3 for a spec this ABI cannot
 * apply -- refused rather than run as a weaker query, which would deliver more
 * than was asked for and report nothing wrong. A key it does not understand,
 * equalTo combined with a bound, and both limits at once are all refused for
 * that reason.
 */
FDB_EXPORT int64_t fdb_db_query_listen(const char* app, const char* path,
                                       const uint8_t* spec, size_t spec_len,
                                       int64_t port);

/* Child events rather than whole-node snapshots: a value listener reports the
 * entire node on every change, so a caller cannot tell which child moved, or
 * see a removal at all once the node is gone.
 *
 * Each event is a CBOR map {"type", "key", "prev", "value"}, where type is
 * 0 added, 1 changed, 2 moved, 3 removed, and `prev` is the key of the sibling
 * before this one in the query's ordering -- null for the first. That is what
 * lets a caller keep an ordered list without re-reading the node.
 *
 * Handles are negative, so fdb_db_unlisten serves both kinds without the
 * caller having to say which it started, and below -1000 so they cannot be
 * confused with the -1, -2 and -3 a failure returns.
 */
FDB_EXPORT int64_t fdb_db_child_listen(const char* app, const char* path,
                                       const uint8_t* spec, size_t spec_len,
                                       int64_t port);
FDB_EXPORT void fdb_db_unlisten(int64_t handle);

// ── v2: authentication ──────────────────────────────────────────────────────
//
// Sign-in happens on the same firebase::App the Database uses; the SDK routes
// the credential through it, so an outstanding listener re-authorizes with no
// further call. Both sign-ins are asynchronous and post
// [ok, code, message, uid, user] to `port` when they complete, `user` being
// the CBOR fdb_auth_current_user describes, or null.
//
// Every call takes the app it acts on first: null or empty for the default
// app, else a name fdb_app_create was given. Each app has its own Auth, its
// own signed-in user and its own listeners, and fdb_auth_init has to run for
// each. A call on an app it has not run for returns -1, and fdb_auth_init
// returns -1 for a name that is no app.
FDB_EXPORT int64_t fdb_auth_init(const char* app);

/* Point Auth at a local emulator; after fdb_auth_init, before signing in.
 * Returns -1 if Auth is not initialized, -2 for a bad host or port. */
FDB_EXPORT int64_t fdb_auth_use_emulator(const char* app, const char* host,
                                         int64_t port);
FDB_EXPORT int64_t fdb_auth_sign_in_anonymously(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_auth_sign_in_with_custom_token(const char* app,
                                                      const char* token,
                                                      int64_t port);

/* Signs in with a provider's credential. `spec` is a CBOR map: providerId, and
 * whichever of email, secret, idToken, accessToken and rawNonce the provider
 * takes; a null value is an absent one. Bound: password, google.com,
 * facebook.com, github.com, twitter.com, and any other id as generic OAuth.
 * A map that lacks what its provider needs is answered on `port` as
 * kAuthErrorInvalidCredential. -1 Auth not initialized, -2 not such a map. */
FDB_EXPORT int64_t fdb_auth_sign_in_with_credential(const char* app,
                                                    const uint8_t* spec,
                                                    size_t spec_len,
                                                    int64_t port);

/* Creates a password account and signs in as it. -1 Auth not initialized,
 * -2 a null argument. */
FDB_EXPORT int64_t fdb_auth_create_user_with_email_and_password(
    const char* app, const char* email, const char* password, int64_t port);
FDB_EXPORT int64_t fdb_auth_sign_out(const char* app);
FDB_EXPORT int64_t fdb_auth_current_uid(const char* app, char* out, size_t cap);

/* The signed-in user as a CBOR map: uid, email, displayName, photoUrl,
 * phoneNumber, providerId, isAnonymous, isEmailVerified, creationTimestamp,
 * lastSignInTimestamp, providerData. A string the account does not have is
 * left out. Returns the encoded size and writes it only when it fits in `cap`;
 * 0 nobody signed in, -1 Auth not initialized, -2 the user did not encode. */
FDB_EXPORT int64_t fdb_auth_current_user(const char* app, uint8_t* out,
                                         size_t cap);

/* Posts who is signed in to `port`, now and on every change: the CBOR
 * fdb_auth_current_user writes, or null for nobody. kind 0 is the auth-state
 * listener, kind 1 the ID-token listener, which also reports a refreshed
 * token. One port per kind; port 0 stops it. Returns -1 if Auth is not
 * initialized, -2 for an unknown kind. */
FDB_EXPORT int64_t fdb_auth_listen(const char* app, int32_t kind, int64_t port);

/* Account management. Each answers on `port`: [ok, code, message] for the
 * calls that return nothing, and [ok, code, message, uid, user] as a sign-in
 * does for link, reauthenticate and unlink. With nobody signed in the answer
 * is kAuthErrorNoSignedInUser. Returns -1 if Auth is not initialized, -2 for a
 * null argument or a `spec` that is not a credential map.
 *
 * update_profile leaves a null field as it is and removes an empty one.
 * `spec` is the map fdb_auth_sign_in_with_credential takes. */
FDB_EXPORT int64_t fdb_auth_send_password_reset_email(const char* app,
                                                      const char* email,
                                                      int64_t port);
FDB_EXPORT int64_t fdb_auth_user_reload(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_auth_user_delete(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_auth_user_send_email_verification(const char* app,
                                                         int64_t port);
FDB_EXPORT int64_t fdb_auth_user_verify_before_update_email(const char* app,
                                                            const char* email,
                                                            int64_t port);
FDB_EXPORT int64_t fdb_auth_user_update_password(const char* app,
                                                 const char* password,
                                                 int64_t port);
FDB_EXPORT int64_t fdb_auth_user_update_profile(const char* app,
                                                const char* display_name,
                                                const char* photo_url,
                                                int64_t port);
FDB_EXPORT int64_t fdb_auth_user_link_with_credential(const char* app,
                                                      const uint8_t* spec,
                                                      size_t spec_len,
                                                      int64_t port);
FDB_EXPORT int64_t fdb_auth_user_reauthenticate(const char* app,
                                                const uint8_t* spec,
                                                size_t spec_len, int64_t port);
FDB_EXPORT int64_t fdb_auth_user_unlink(const char* app,
                                        const char* provider_id, int64_t port);

/* The signed-in user's ID token, for talking to a Firebase REST endpoint
 * directly. Answers [ok, code, token] on `port`; the token rides in the
 * message field because it is a string and that is the shape every other auth
 * answer uses. Asynchronous: the SDK refreshes an expired token, which is a
 * network call. -2 when nobody is signed in. */
FDB_EXPORT int64_t fdb_auth_id_token(const char* app, int32_t force_refresh,
                                     int64_t port);

// Header at the front of every snapshot buffer. Dart reads these fields
// straight out of the typed data; only the value bytes after it are payload.
typedef struct {
  uint32_t magic;    // 0xFDB50000
  uint32_t version;  // 1
  int64_t seq;       // echoes fdb_emit_snapshot's seq
  int64_t posted_ns; // fdb_now_ns() at the moment of posting
  uint32_t value_len;
  // Bytes of child-order payload following the value, or 0. Database's value
  // is a Variant map, which the C++ SDK sorts by key, so a query's ordering is
  // gone by the time it is serialized. DataSnapshot::children() keeps it, and
  // this carries it alongside: nested arrays of [key, sub-order | null], one
  // per level, in the order the query produced.
  uint32_t order_len;
} FdbSnapshotHeader;

/* --- Posting results back to Dart --------------------------------------- */

/* Both Firestore and Storage answer a call by posting to a port rather than
 * returning: the SDK completes on its own thread and Dart_PostCObject_DL is
 * safe from any of them. These are the two shapes those answers take, shared
 * so a second module does not grow a second copy of them.
 *
 * Outcome: [ok:bool, code:int, message:string] -- a call that either worked or
 * did not. The strings are copied by Dart_PostCObject_DL, so they may be
 * stack-local here.
 */
FDB_EXPORT void fdb_post_outcome(int64_t port, int ok, int64_t code,
                                 const char* message);

/* Buffer: a snapshot header followed by `len` bytes, handed to Dart as
 * external typed data -- the GC frees it, and nothing here may touch it
 * afterwards. Takes ownership of nothing: it copies `bytes` into a buffer it
 * mallocs, because the SDK's own buffer is not ours to give away.
 */
FDB_EXPORT void fdb_post_buffer(int64_t port, int64_t seq,
                                const uint8_t* bytes, size_t len);

/* Buffer, adopting an already-malloc'd payload rather than copying it. `owned`
 * must come from malloc and is freed by the Dart GC. This is the path a
 * download takes: the bytes are written once, into the buffer that is handed
 * over, with no second copy at any size.
 */
FDB_EXPORT void fdb_post_buffer_owned(int64_t port, int64_t seq,
                                      uint8_t* owned, size_t len);

/* --- Remote Config --------------------------------------------------------
 *
 * Defaults in and values out as one CBOR map each, rather than a getter per
 * type: the SDK's typed getters coerce silently, and a map keeps whatever type
 * a value actually has.
 *
 * Every call takes the app first: null or empty for the default app, else the
 * name fdb_app_create was given. Each app has its own Remote Config, persisted
 * by the SDK under the app's name. */
FDB_EXPORT int64_t fdb_have_remote_config(void);
FDB_EXPORT int64_t fdb_rc_init(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_rc_set_defaults(const char* app, const uint8_t* cbor,
                                       size_t len, int64_t port);
FDB_EXPORT int64_t fdb_rc_get_all(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_rc_fetch_and_activate(const char* app, int64_t port);

/* Fetch and activate separately. An app that fetches on a schedule and
 * activates at a safe moment cannot express that with only the combined call.
 * A negative cache_expiration_seconds means the configured interval; zero is a
 * real value meaning always fetch, and is not the same thing. */
FDB_EXPORT int64_t fdb_rc_fetch(const char* app,
                                int64_t cache_expiration_seconds, int64_t port);
FDB_EXPORT int64_t fdb_rc_activate(const char* app, int64_t port);

/* Synchronous, because the SDK answers these from memory and the platform
 * interface's lastFetchTime and lastFetchStatus are plain getters.
 *
 *   fdb_rc_info      [fetch_time_ms, last_fetch_status,
 *                     last_fetch_failure_reason, throttled_end_time_ms]
 *   fdb_rc_settings  [fetch_timeout_ms, minimum_fetch_interval_ms]
 *
 * Both return the number written, or negative. */
FDB_EXPORT int64_t fdb_rc_info(const char* app, int64_t* out, size_t cap);

/* Where a key's value came from, as the SDK's own ValueSource: 0 static,
 * 1 remote, 2 default. That order is the SDK's and is not the order Dart's
 * ValueSource uses, so the mapping is by name on the Dart side rather than by
 * index. GetAll does not report a source, and a caller that cannot tell a
 * default from a fetched value cannot tell whether a fetch took effect. */
FDB_EXPORT int64_t fdb_rc_value_source(const char* app, const char* key);
FDB_EXPORT int64_t fdb_rc_get_settings(const char* app, int64_t* out,
                                       size_t cap);
FDB_EXPORT int64_t fdb_rc_set_settings(const char* app,
                                       int64_t fetch_timeout_ms,
                                       int64_t minimum_interval_ms,
                                       int64_t port);

/* Point Storage at a local emulator; after fdb_storage_init, before the first
 * operation, which is what the SDK's own documentation asks for. Returns -1 if
 * Storage is not initialized, -2 for a bad host or port. */
FDB_EXPORT int64_t fdb_storage_use_emulator(const char* app, const char* host,
                                            int64_t port);

/* Every Storage call takes the app first: null or empty for the default app,
 * else the name fdb_app_create was given. fdb_storage_init(app) must have run
 * for it, and -1 is the answer when it has not.
 *
 * Uploads and file downloads are tasks. Each call returns a task id, above
 * zero, or a negative error: -1 Storage not initialized, -2 a bad argument,
 * -3 metadata that does not decode. With a `progress_port`, each progress
 * report arrives there as [state, bytes_transferred, total_bytes]; zero asks
 * for none, and such a task cannot be controlled.
 *
 * `metadata` is a CBOR map of what to set on the object, or empty for nothing:
 * contentType, cacheControl, contentDisposition, contentEncoding,
 * contentLanguage, and custom, a map of text to text. */
#define FDB_STORAGE_TASK_RUNNING 0
#define FDB_STORAGE_TASK_PAUSED 1
/* The result arrives on `port` as the other metadata calls answer. */
FDB_EXPORT int64_t fdb_storage_put(const char* app, const char* path,
                                   const uint8_t* bytes, size_t len,
                                   const uint8_t* metadata, size_t metadata_len,
                                   int64_t port, int64_t progress_port);
FDB_EXPORT int64_t fdb_storage_put_file(const char* app, const char* path,
                                        const char* file,
                                        const uint8_t* metadata,
                                        size_t metadata_len, int64_t port,
                                        int64_t progress_port);
/* Downloads the object to `file`. The result is [ok, code, message], and on
 * success the code is the number of bytes written. */
FDB_EXPORT int64_t fdb_storage_get_file(const char* app, const char* path,
                                        const char* file, int64_t port,
                                        int64_t progress_port);

/* Sets the fields `metadata` names and answers with the object's metadata
 * afterwards. Not a task: returns 0, or negative as above. */
FDB_EXPORT int64_t fdb_storage_update_metadata(const char* app,
                                               const char* path,
                                               const uint8_t* metadata,
                                               size_t metadata_len,
                                               int64_t port);

/* Returns 1 when the action took effect and 0 when it did not: the transfer
 * has not started reporting, has finished, or was not in a state to take it.
 * -1 for a task id that is not known, -2 for an action that is not. A cancelled
 * transfer fails with the SDK's kErrorCancelled. */
#define FDB_STORAGE_TASK_PAUSE 0
#define FDB_STORAGE_TASK_RESUME 1
#define FDB_STORAGE_TASK_CANCEL 2
FDB_EXPORT int64_t fdb_storage_task_control(int64_t task, int32_t action);

/* One page of what is under `path`, as a CBOR map: prefixes and items are
 * arrays of full paths, nextPageToken is present when there is another page.
 * `max_results` is 1 to 1000, or 0 for the backend's default. */
FDB_EXPORT int64_t fdb_storage_list(const char* app, const char* path,
                                    int64_t max_results, const char* page_token,
                                    int64_t port);

/* --- App Check ------------------------------------------------------------
 *
 * A token is not consumed through this ABI. Once a provider is installed, the
 * desktop SDK's Firestore, Database, Storage and Functions pick it up through
 * the app's function registry and attach it themselves.
 *
 * Both installers are callable before fdb_app_init -- the factory is a static
 * on AppCheck, not a property of an App -- and that ordering matters: a
 * provider installed after another product has already made a request has
 * missed it.
 *
 * Desktop has two providers and no third. App Attest, DeviceCheck and Play
 * Integrity are stubs off iOS and Android.
 *
 *   debug   the SDK's own. An empty token leaves it reading
 *           APP_CHECK_DEBUG_TOKEN from the environment.
 *   custom  the token comes from Dart. fdb_ac_use_custom_provider registers
 *           the port a request arrives on; each request's seq is the id to
 *           answer with fdb_ac_supply_token, and its payload is the name of
 *           the app asking, empty for the default app.
 *
 * Which provider is process-wide; the custom provider makes one per app.
 * fdb_ac_init and the calls after it take the app: null or empty for the
 * default app, else the name fdb_app_create was given.
 *
 * A parked request is Dart's to fail -- pass a non-zero error_code -- because
 * nothing here times one out, and an unanswered request leaves the SDK
 * waiting.
 */
FDB_EXPORT int64_t fdb_have_app_check(void);
FDB_EXPORT int64_t fdb_ac_use_debug_provider(const char* debug_token);
FDB_EXPORT int64_t fdb_ac_use_custom_provider(int64_t port);
FDB_EXPORT int64_t fdb_ac_supply_token(int64_t request_id, const char* token,
                                       int64_t expire_millis,
                                       int64_t error_code,
                                       const char* message);
FDB_EXPORT int64_t fdb_ac_init(const char* app);

/* The token itself, for a caller attaching it to something this library does
 * not speak. Posted as the token bytes with the absolute expiry, milliseconds
 * since epoch, in seq; a negative seq is the negated error code and the
 * payload is the message. Token changes reach `port` in the same shape. */
FDB_EXPORT int64_t fdb_ac_get_token(const char* app, int32_t force_refresh,
                                    int64_t port);

/* Whether the SDK refreshes a token on its own before it expires. Off is the
 * right default for a device that attests expensively -- a TPM signature on a
 * timer is not free -- so the app decides rather than having it decided. */
FDB_EXPORT int64_t fdb_ac_set_auto_refresh(const char* app, int32_t enabled);

/* A token for a single use: not cached, not shared. Answered in the same shape
 * as fdb_ac_get_token. A custom provider serves this without implementing
 * anything further, because the SDK's GetLimitedUseToken defaults to
 * GetToken. */
FDB_EXPORT int64_t fdb_ac_limited_use_token(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_ac_add_listener(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_ac_remove_listener(const char* app);

/* --- Cloud Functions ------------------------------------------------------
 *
 * Arguments and results are firebase::Variant, encoded with the same CBOR
 * codec the Realtime Database uses. A result arrives on `port` as a snapshot
 * buffer; a negative seq carries the reason as CBOR text.
 *
 * `app` is null or empty for the default app, else the name fdb_app_create
 * was given.
 *
 * One instance per app and region. fdb_functions_init creates the one for
 * `region`, empty meaning us-central1. Everywhere else an empty `region` means
 * the first instance created on that app, and a region never initialized on it
 * returns -1. */
FDB_EXPORT int64_t fdb_have_functions(void);
FDB_EXPORT int64_t fdb_functions_init(const char* app, const char* region);
FDB_EXPORT int64_t fdb_functions_use_emulator(const char* app,
                                              const char* region,
                                              const char* origin);

/* `target` is a full URL rather than a name. */
#define FDB_FUNCTIONS_CALL_URL 1
/* Ask App Check for a limited-use token for this call. */
#define FDB_FUNCTIONS_CALL_LIMITED_USE 2

/* -2 no target, -3 arguments that do not decode, -4 unknown flags. */
FDB_EXPORT int64_t fdb_functions_call(const char* app, const char* region,
                                      const char* target, int32_t flags,
                                      const uint8_t* args, size_t len,
                                      int64_t port);

/* --- Firestore ---------------------------------------------------------- */

/* Every call that starts something takes the app first: null or empty for the
 * default app, else the name fdb_app_create was given. fdb_fs_init(app) must
 * have run for it, and -1 is the answer when it has not. A listener or a
 * transaction is then known by its id alone. */

/* Firestore values that CBOR has no native type for travel as tagged items.
 * These tag numbers are private to this project: they are not IANA-registered,
 * and nothing outside this ABI should assume them.
 *
 *   40000  timestamp   [seconds:int, nanoseconds:int]
 *   40001  geopoint    [latitude:double, longitude:double]
 *   40002  reference   text, the document path
 *
 * Timestamps are a pair rather than RFC 8949 tag 1, whose payload is a single
 * number: a float64 epoch cannot hold Firestore's nanosecond precision, and
 * silently rounding a timestamp is worse than carrying two integers.
 *
 * Blobs need no tag -- CBOR has a byte string.
 *
 * Sentinels are write-only. Firestore never returns them, so the decoder
 * rejects them rather than inventing a value for something that is an
 * instruction to the server.
 *
 *   40010  delete            null
 *   40011  server timestamp  null
 *   40012  array union       [values...]
 *   40013  array remove      [values...]
 *   40014  increment int     [int]
 *   40015  increment double  [double]
 *
 * The increments carry a one-element array rather than a bare number: Dart's
 * CBOR package drops tags when it normalizes an integer to a small int, so a
 * tagged bare int arrives untagged and reads as an ordinary value.
 */
#define FDB_CBOR_TAG_TIMESTAMP 40000
#define FDB_CBOR_TAG_GEOPOINT 40001
#define FDB_CBOR_TAG_REFERENCE 40002
#define FDB_CBOR_TAG_DELETE 40010
#define FDB_CBOR_TAG_SERVER_TIMESTAMP 40011
#define FDB_CBOR_TAG_ARRAY_UNION 40012
#define FDB_CBOR_TAG_ARRAY_REMOVE 40013
#define FDB_CBOR_TAG_INCREMENT_INT 40014
#define FDB_CBOR_TAG_INCREMENT_DOUBLE 40015

/* Creates the Firestore instance on the shared App. Returns 0, or -1 when
 * fdb_app_init has not run, or -2 if the instance cannot be created. */
FDB_EXPORT int64_t fdb_fs_init(const char* app);

/* Point Firestore at a local emulator; after fdb_fs_init, before the first
 * operation, because settings freeze once the client starts. Returns -1 if
 * Firestore is not initialized, -2 for a bad host or port. */
FDB_EXPORT int64_t fdb_fs_use_emulator(const char* app, const char* host,
                                       int64_t port);

/* Writes `doc_path` from a CBOR-encoded map. `merge` non-zero merges rather
 * than replaces. The outcome is posted to `port` as [ok, code, message]. */
FDB_EXPORT int64_t fdb_fs_set(const char* app, const char* doc_path,
                              const uint8_t* cbor, size_t len, int32_t merge,
                              int64_t port);

/* Reads `doc_path`. Posts the document as a snapshot buffer on `port`: the
 * usual header, then a CBOR map, or an empty payload when it does not exist. */
FDB_EXPORT int64_t fdb_fs_get(const char* app, const char* doc_path,
                              int64_t port);

/* Deletes `doc_path`. Outcome posted as for fdb_fs_set. */
/* Runs a query over a collection. `spec` is a CBOR map, or null for a plain
 * read of the collection:
 *
 *   {"where":   [[field, op, value], ...],
 *    "filter":  node,
 *    "orderBy": [[field, "asc"|"desc"], ...],
 *    "limit": n, "limitToLast": n}
 *
 * "filter" is a composite filter. A node is a [field, op, value] triple, as in
 * "where", or a map with one key, "and" or "or", over a non-empty array of
 * nodes.
 *
 * Results arrive on `port` as a snapshot buffer whose payload is a CBOR array
 * of {"id", "path", "data"}. Returns -1 if Firestore is not initialized, -2 for
 * a null path, -3 for a spec this ABI cannot apply — which is refused rather
 * than run as a weaker query, since that would return more documents and no
 * error. */
FDB_EXPORT int64_t fdb_fs_query(const char* app, const char* collection_path,
                                const uint8_t* spec, size_t spec_len,
                                int64_t port);

/* The same query, watched. Returns a listener id for fdb_fs_unlisten, or the
 * same negative codes as fdb_fs_query. Results arrive on `port` with an
 * increasing seq, in the same shape a one-shot query returns. */
FDB_EXPORT int64_t fdb_fs_query_listen(const char* app,
                                       const char* collection_path,
                                       const uint8_t* spec, size_t spec_len,
                                       int64_t port);

/* Transactions.
 *
 * fdb_fs_txn_begin starts one and returns its id. Attempts arrive on `port`
 * with an increasing seq -- the SDK retries, so the handler runs again for
 * each. seq 0 is the terminal event; a negative seq carries the reason.
 *
 * Reads go through fdb_fs_txn_get, which is served by the SDK's own thread:
 * the Transaction belongs to it. Writes are buffered by the caller and applied
 * in one go at fdb_fs_txn_commit, because a write already handed to the SDK
 * could not be taken back if a later line of the handler threw. */
/* Commits buffered writes atomically. Same CBOR shape as a transaction's
 * writes. Answers on `port` with [ok, code, message]. */
/* Counts what a query matches, without fetching it. Same spec as
 * fdb_fs_query; the count arrives on `port` as a CBOR integer. */
FDB_EXPORT int64_t fdb_fs_count(const char* app, const char* collection_path,
                                const uint8_t* spec, size_t spec_len,
                                int64_t port);

/* Sum and average over `field`, computed by the server. Same spec as
 * fdb_fs_query. The answer arrives on `port` as a CBOR double -- a sum of
 * integers included, since narrowing it back is the caller's call and not
 * this layer's guess.
 *
 * A sum of int64 values larger than 2^53 loses precision on the way through a
 * double. Firestore itself answers such a sum as an integer; this ABI does
 * not, because one return shape is worth more here than the last few bits of
 * a sum that large.
 *
 * -4 for a field path the SDK rejects, as fdb_fs_query returns for the same
 * reason.
 *
 * Needs the SDK patch that exposes them: upstream's Query has Count and
 * nothing else, and the alternative is downloading every document to add a
 * column. */
FDB_EXPORT int64_t fdb_fs_sum(const char* app, const char* collection_path,
                              const uint8_t* spec, size_t spec_len,
                              const char* field, int64_t port);
FDB_EXPORT int64_t fdb_fs_average(const char* app, const char* collection_path,
                                  const uint8_t* spec, size_t spec_len,
                                  const char* field, int64_t port);

FDB_EXPORT int64_t fdb_fs_batch_commit(const char* app, const uint8_t* writes,
                                       size_t len, int64_t port);

FDB_EXPORT int64_t fdb_fs_txn_begin(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_fs_txn_get(int64_t txn_id, const char* doc_path,
                                 int64_t port);
FDB_EXPORT int64_t fdb_fs_txn_commit(int64_t txn_id, const uint8_t* writes,
                                    size_t len);
FDB_EXPORT int64_t fdb_fs_txn_abort(int64_t txn_id);

FDB_EXPORT int64_t fdb_fs_delete(const char* app, const char* doc_path,
                                 int64_t port);

/* Watches `doc_path`, posting a snapshot buffer per change. Returns a listener
 * id for fdb_fs_unlisten, or a negative value on failure. */
FDB_EXPORT int64_t fdb_fs_listen(const char* app, const char* doc_path,
                                 int64_t port);

/* Stops a listener started by fdb_fs_listen, fdb_fs_query_listen or
 * fdb_fs_sync_listen. */
FDB_EXPORT int64_t fdb_fs_unlisten(int64_t listener_id);

/* Posts an empty snapshot buffer with an increasing seq each time every
 * listener on the app is in sync with the same change. Returns a listener id
 * for fdb_fs_unlisten. */
FDB_EXPORT int64_t fdb_fs_sync_listen(const char* app, int64_t port);

/* Network and lifecycle. Each answers on `port` with [ok, code, message]. */
FDB_EXPORT int64_t fdb_fs_enable_network(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_fs_disable_network(const char* app, int64_t port);
FDB_EXPORT int64_t fdb_fs_wait_for_pending_writes(const char* app,
                                                  int64_t port);
/* Only before the first operation, or after fdb_fs_terminate and a new
 * fdb_fs_init: the SDK refuses it on a running Firestore. */
FDB_EXPORT int64_t fdb_fs_clear_persistence(const char* app, int64_t port);

/* Ends the app's Firestore and deletes it, so that fdb_fs_init can make a
 * new one. Pending calls and listeners are answered as canceled. Returns 0,
 * or -1 when an open transaction did not end in time. */
FDB_EXPORT int64_t fdb_fs_terminate(const char* app);

/* Loads a bundle into the cache. Progress arrives on `port` as snapshot
 * buffers with an increasing seq, each a CBOR map of taskState
 * ("running" or "success"), documentsLoaded, totalDocuments, bytesLoaded and
 * totalBytes. A failure is a negative seq carrying the reason. */
FDB_EXPORT int64_t fdb_fs_load_bundle(const char* app, const uint8_t* bundle,
                                      size_t len, int64_t port);

/* Runs a query a loaded bundle named. `source` is 0 for the default, 1 for
 * the server, 2 for the cache. The result arrives as fdb_fs_query's does. */
FDB_EXPORT int64_t fdb_fs_named_query_get(const char* app, const char* name,
                                          int32_t source, int64_t port);

/* Firestore's log verbosity, for every app: debug when enabled, else the
 * SDK's default. */
FDB_EXPORT void fdb_fs_set_logging(int32_t enabled);

/* Whether this build linked Firestore. */
FDB_EXPORT int32_t fdb_have_firestore(void);

#ifdef __cplusplus
namespace firebase {
class App;
}
// The shared App, for translation units inside this library only.
FDB_EXPORT firebase::App* fdb_current_app(void);

/* The default app for a null or empty name, else the one fdb_app_create made
 * under it. Null if there is none. */
FDB_EXPORT firebase::App* fdb_app_named(const char* name);

/* Deletes a named app's Auth, if it has one. fdb_app_delete calls this before
 * the app goes. */
void fdb_auth_release(const char* app);

/* Lets go of a named app's App Check: its listener, its custom provider, and
 * any token request still parked with Dart, which fails. fdb_app_delete calls
 * this after the other products have let go and before the app goes. */
void fdb_ac_release(const char* app);

/* Deleting a named app, for a product that has to be idle on it first: one
 * whose requests cannot have their instance deleted from under them, or whose
 * deletion would wait on something only the caller can end. fdb_app_delete asks
 * each to quiesce, and only when all have does it release them.
 *
 * quiesce stops anything new starting on the app and waits for what is
 * running: 0 when nothing is, -1 when something outlasts the wait, and then
 * the app is as it was. resume undoes a quiesce that answered 0. release
 * deletes the instances, after a quiesce that answered 0. All three do nothing
 * for an app the product has no instance on. */
int64_t fdb_db_quiesce(const char* app);
void fdb_db_resume(const char* app);
void fdb_db_release(const char* app);
int64_t fdb_storage_quiesce(const char* app);
void fdb_storage_resume(const char* app);
void fdb_storage_release(const char* app);
int64_t fdb_functions_quiesce(const char* app);
void fdb_functions_resume(const char* app);
void fdb_functions_release(const char* app);
int64_t fdb_fs_quiesce(const char* app);
void fdb_fs_resume(const char* app);
void fdb_fs_release(const char* app);
int64_t fdb_rc_quiesce(const char* app);
void fdb_rc_resume(const char* app);
void fdb_rc_release(const char* app);
}  // extern "C"
#endif

#endif  // FIREBASE_DB_BRIDGE_H_
