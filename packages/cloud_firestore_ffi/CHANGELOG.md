# Changelog

## Unreleased

### Added

- `Filter.or` and `Filter.and` in `where`, chained with AND as on the other
  platforms, in queries, listeners and aggregates.
- `snapshotsInSync`, `enableNetwork`, `disableNetwork`,
  `waitForPendingWrites`, `clearPersistence`, `terminate`, `loadBundle`,
  `namedQueryGet` and `setLoggingEnabled`.  A Firestore made again after
  `terminate` keeps the emulator the old one had.

### Fixed

- The library documentation said queries, transactions, batches and
  aggregates were not bound.  They have been for a while.

## 0.2.1

### Changed

- Takes `firebase_core` 5, `cloud_firestore` 7 and `firebase_auth` 7
  as well as 4, 6 and 6.

## 0.2.0

### Breaking

- Needs `firebase_ffi` 0.2.0, which builds against Firebase C++ SDK 14.2.0
  with its patch set. An SDK built for 0.1.x has to be rebuilt.

### Added

- `FirebaseFirestore.instanceFor(app:)` serves a named app, which reads and
  writes as its own user. Deleting the app fails its open transactions and
  pending calls, and sends each of its listeners an error.

### Changed

- The example imports `package:material_ui` in place of
  `package:flutter/material.dart`, which Flutter 3.50 deprecates. It needs
  Flutter 3.47 or later.

### Fixed

- `runTransaction()` ran a handler that threw up to five times. It now runs
  once.

## 0.1.1

### Changed

- Requires `firebase_ffi` ^0.1.1. That release stops `google-services.json`
  being rejected when the project has no Realtime Database, and fixes the first
  Database write faulting on Windows.
- The README installs from pub.dev rather than from a path.

## 0.1.0

First release. Prototype: the API follows the platform interface, but the
binding underneath is young and what it refuses may change.

### Added

- `CloudFirestoreFfi`, registered on Linux through `dartPluginClass`, so an app using
  `cloud_firestore` reaches the Firebase C++ SDK unchanged.
