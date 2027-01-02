# firebase-cpp-sdk patches

Muxed by platform. A build applies `common/` and the directory for the
platform it targets, sorted by filename across both (see the end of this file).

| directory | applies to |
| --- | --- |
| `common/` | every platform |
| `linux/` | desktop Linux |
| `macos/` | macOS (none at 14.3.0) |
| `windows/` | Windows |

Each patch that fixes an upstream bug names its issue on an `Upstream:` line
just above the diff, so the link travels with the file, into an emb augment
or anywhere else it is copied. A patch that is ours alone says `Upstream: none`
and why.

The install rules (`common/0004`) apply everywhere: they were generalized once
macOS needed them, and now branch internally on the two things that actually
differ — `-Wl,--start-group`, which is GNU ld only, and the platform's secure
store, which is libsecret and libuuid on Linux and the Keychain on macOS. The
result is published through the generated package config as
`firebase_cpp_sdk_SYSTEM_LIBS`, so a consumer links what the SDK needs without
hardcoding it.

`common/0008` adds Firestore's sum and average on desktop: `Query::Sum`,
`Query::Average` and `AggregateQuerySnapshot::value()`. The C++ SDK offers
only `Count()`, though the vendored core already carries any aggregation to
the server; this exposes it and changes nothing in the core. A feature, not a
fix. Upstream has firebase/firebase-cpp-sdk#1703 asking for sum and #1705 as
a work-in-progress PR without the desktop path.

`common/0009` stops `Repo`'s constructor abandoning setup when it cannot place
a persistence cache. The return is before `server_sync_tree_` is built and
nothing else sets it, so the Database is handed out with a null member and the
first write faults. Windows against the RTDB emulator reaches it: the url is
`http://127.0.0.1:9000/?ns=<project>`, and `AppDataDir` creates each
`/`-separated segment as a directory, so `:` and `?` — reserved in NTFS paths —
fail. The directory is read only under `if (persistence_enabled_)`, which is
off here, so the abandoned setup was over a path nothing used. Common rather
than windows-only: the null member is reachable on any platform through the
same block's other two returns. Reported upstream as
firebase/firebase-cpp-sdk#1981, with the fix in #2034.

`common/0011` makes `~UserSecureManager` wait for the scheduler. Every manager
shares one, and a task keeps a future handle into its manager until the
scheduler destroys the task, after it has run. With a second App's Auth alive
the scheduler outlives the manager being destroyed, so the handle's destructor
raced the manager's and called through a null. Deleting a named app that had
an Auth hit it, on macOS, where the Keychain is slow enough to line the two
up. Reported upstream as firebase/firebase-cpp-sdk#1969.

`common/0014` keeps the host out of Firestore's dependencies. Firestore does
`find_package(re2 QUIET)`, and a distribution's `re2Config.cmake` does
`find_dependency(absl)`, so on a host with re2 and abseil installed gRPC,
protobuf and utf8_range linked that abseil instead of building their own. On
Fedora that was about a hundred `libabsl_*.so` the library needed at runtime,
and a flatpak runtime has none of them (#147). The patch stops the lookup of
re2, which gRPC builds itself either way, disables `find_package(absl)` for the
whole build so anything else that reaches for one fails at configure, and turns
off gRPC's libsystemd, which it links for server socket activation when the
host has it. `common/0004` used to
publish whatever abseil the build found; it now refuses to install one that is
not the build's own. Not upstream.

`common/0016` releases the Firestore core before its cleanup notifier.
`~FirestoreInternal` left both to member destruction, which destroys the
notifier first. Deleting Firestore runs the notifier's `CleanupAll()`, which
resets every Promise registered then and never runs again; the worker queue
goes on until it is disposed, and a pending write's callback moved on it
registers its Promise afresh. When the core went, that Promise unregistered
from the freed notifier: a double free on Linux, 0xC0000409 on Windows, from
deleting an App with a write in flight. Reported upstream as
firebase/firebase-cpp-sdk#1973.

`common/0018` makes Firestore link when built with Clang. firebase-ios-sdk's
`ordered_code.h` declares `AppendBytes<INVERT>` and `index_byte_encoder.h`
calls it, but it is defined only in `ordered_code.cc`, with no explicit
instantiation. GCC happens to leave an out-of-line copy there; Clang inlines
every use in that file and emits none, and `libfirestore_core.a` keeps an
undefined reference. The SDK patches Firestore's source with
`cmake/external/firestore.patch.txt`; this adds a second patch file beside it
that instantiates both specializations, and chains it after the first. emb's
`flatpak-sdk` provider builds with Clang. Reported upstream as
firebase/firebase-ios-sdk#17105.

`common/0020` lets leveldb build from a local source tree.
`check_use_local_directory()` turns a dependency's download off when its
`<NAME>_SOURCE_DIR` exists, and leveldb is not in its list, so a build with
every source already on disk still clones leveldb and needs network.
Without `LEVELDB_SOURCE_DIR` nothing changes.  meta-flutter's
firebase-cpp-sdk recipe builds offline and needs it.  Sent upstream as
firebase/firebase-cpp-sdk#2023.

`common/0026` to `common/0028` do the same for Firestore, so it builds with
no network at configure time.  `0026` lets `FIRESTORE_SOURCE_DIR` name a
supplied firebase-ios-sdk tree, with no download; the supplier applies the
`firestore*.patch.txt` files the rule lists.  `0027` and `0028` add two of
those for firebase-ios-sdk: its download superbuild is skipped when
`FIREBASE_EXTERNAL_SOURCE_DIR` points at supplied sources, and
`FIREBASE_PYTHON_USE_VIRTUALENV=OFF` uses the host Python with no virtualenv
or pip.  Each is off unless asked for.  meta-flutter's recipe uses all three.
Not upstream yet.

The rest sit in `linux/`. `linux/0001` drops the GCC-only
`-Wno-maybe-uninitialized` the top-level CMakeLists.txt sets for any non-MSVC,
non-Apple compiler, which Clang rejects, and `linux/0003` makes the SDK and its
pinned dependencies build with CMake 4, GCC 15 and a current libstdc++; both
are part of firebase/firebase-cpp-sdk#1979. `linux/0019` names riscv64 and
riscv32, told apart by `__riscv_xlen`, in the Linux architecture check, which
otherwise stops the build at `#error Unknown Linux architecture`.  Sent
upstream as firebase/firebase-cpp-sdk#2022.

Dropped at 14.3.0, which has each upstream: `common/0002` (#1978),
`common/0007` (#1980), `common/0012` (#1970), `common/0013` (#1971),
`common/0015` (#1972), `common/0017` (#1974), and `linux/0005` (arm) and
`macos/0006` (`HOME` for sub-builds).

One patch is for an SDK pinned dependency rather than the SDK, and sits
beside this directory.  Nothing here applies it: the SDK fetches the
dependencies during its own build, so a consumer that supplies their sources
patches them.  meta-flutter's recipe does.

- `../zlib/0001` backports zlib's `_TIME_BITS` fix from v1.3 to the pinned
  v1.2.11.  A 32-bit build with 64-bit `time_t` (`_TIME_BITS=64`, as
  oe-core sets for 32-bit arm) fails in `gzguts.h` without it.
  firebase/firebase-cpp-sdk#2024 proposes moving the pin to 1.3.1.

`../boringssl/0001`, which generated `err_data.c` without Go module mode, went
at 14.3.0: its BoringSSL pin builds from pregenerated sources and runs no Go.

Patches are applied **sorted by filename across both directories**, not
directory by directory. The numbering is a dependency order — each patch's
hunks are cut against a tree with the earlier ones applied — so applying all of
`common/` before a platform's would reorder them and fail on context.

Windows is supported as of the MSVC branch in `common/0004`: archives are
`*.lib` rather than `*.a`, credentials go through wincred in advapi32, and
MSVC's linker makes repeated passes so the archive cycles need no group
directive — there is no `--start-group` to replace there.

The Windows build follows the SDK's own `desktop.yml`: long-path support
enabled before checkout, the architecture named explicitly because the Visual
Studio generator's default varies by machine, and the MSVC runtime pinned to
static. It is built without vcpkg, like the other two platforms — the SDK
fetches its own dependencies, and `external/vcpkg` is a submodule absent from
the release tarball.
