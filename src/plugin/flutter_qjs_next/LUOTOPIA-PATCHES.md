# Vendored runtime

Obtained from flutter_qjs_next 1.5.1 at https://pub.dev/api/archives/flutter_qjs_next-1.5.1.tar.gz. (archive SHA-256: `9e27b5acc54f2d19d8ea630a6bb0dec7ea75fb353ef4fe8cf9b07b343553acce`). This runtime-only copy retains the upstream license and native QuickJS licenses while excluding documentation, examples, benchmarks, and maintenance scripts.

Local changes:

1. `lib/quickjs/quickjs_runtime2.dart`: `close()` releases the context and runtime without running queued JavaScript jobs. Otherwise, a self-rescheduling Promise would cause disposal to drain indefinitely and block native heap release. Bounded job execution is managed by the host, and disposal must never run untrusted work.
2. Native registration is enabled only on Android; on other platforms, the host explicitly rejects external execution while builtin plugins continue to function. Upstream's Windows C sources failed MSVC/clang-cl verification due to GNU attributes and POSIX headers, so they are excluded to avoid breaking the existing Windows app. Execution on Apple and Linux platforms requires separate validation before being enabled.
3. The Android NDK is pinned to `28.2.13676358`, matching the host Flutter 3.38.5 default, instead of implicitly downloading AGP's different default NDK.
4. `cxx/ffi.cpp`: the optional `mallopt(M_PURGE)` heap trim is compiled only for Android API 28+ targets. The library keeps its API 21 minimum, returning 0 for this unused optimization on lower targets, while standard context and runtime freeing remains unchanged. NDK 28 headers expose `mallopt` at API 26 and `M_PURGE` at API 28.

Do not upgrade until the hostile-loop and disposal integration tests pass on the replacement version, and never silently revert to upstream's unbounded job draining.
