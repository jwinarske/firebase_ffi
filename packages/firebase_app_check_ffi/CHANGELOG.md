# Changelog

## 0.3.0

### Breaking

- Needs `firebase_app_check` 0.5 and its platform interface 0.5, whose
  `activate()` takes `providerWeb` in place of `webProvider` and drops
  `androidProvider` and `appleProvider`.  An app on 0.4 stays on 0.2.0.

### Changed

- Takes `firebase_core` 5 and `cloud_functions` 7 as well as 4 and 6.

## 0.2.0

### Breaking

- Needs `firebase_ffi` 0.2.0, which builds against Firebase C++ SDK 14.2.0
  with its patch set. An SDK built for 0.1.x has to be rebuilt.

### Added

- Named apps. `FirebaseAppCheck.instanceFor(app:)` has its own token, cache
  and `onTokenChange`; `activate()` on it binds that app. Deleting the app
  ends its `onTokenChange`.
- `FirebaseAppCheckFfi.useCustomProviderForApps()`, a custom provider whose
  callback is told which `FirebaseApp` is asking.

### Changed

- The example imports `package:material_ui` in place of
  `package:flutter/material.dart`, which Flutter 3.50 deprecates. It needs
  Flutter 3.47 or later.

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

- `FirebaseAppCheckFfi`, registered on Linux through `dartPluginClass`, so an app using
  `firebase_app_check` reaches the Firebase C++ SDK unchanged.
