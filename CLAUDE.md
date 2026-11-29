# Netcall

Lightweight Swift networking library wrapping `URLSession`.

## Project structure

```
Sources/Netcall/
  NetCallClient.swift          # Actor-based HTTP client (singleton via .shared)
  NetcallClient+Helpers.swift  # Internal request/response/retry/401 helpers
  NetCallClientProtocol.swift  # Public protocols (client, configuration, images)
  NetCallRequestInfo.swift     # Enum modeling HTTP requests (GET/POST/PUT/PATCH/DELETE)
  NetCallError.swift           # Typed errors for HTTP responses
  NetCallUnauthorizedRefreshHook.swift  # 401 refresh hook type
  LogCategory.swift            # PrintUI log categories (image, data)
  Images/ImageCacheManager.swift  # MainActor image entry point (memory/disk cache, dedup)
Tests/NetcallTests/         # Swift Testing framework
Example/NetcallApp/         # Demo app (Xcode project via project.yml)
```

## Stack

- Swift 6, strict concurrency (`actor`, `Sendable`)
- SPM (swift-tools-version: 6.2)
- Minimum deployment: iOS 18
- Testing framework: Swift Testing (`import Testing`)
- Approachable concurrency: YES
- Default actor isolation: MainActor
- Strict concurrency checking: Complete
- SwiftLint via SPM build tool plugin
- Logging via PrintUI 3.x (`logInfo` / `logError(_:error:category:)`)

## Architecture

- `NetCallClient` is an **actor** (thread-safe by design), accessed via `NetCallClient.shared`, or instantiate your own with the public `init(session:sharedHeaders:baseURL:)` (use `NetCallClient.defaultNecallSession` for the session if you don't need a custom one)
- `NetCallProtocol` = `NetCallClientProtocol` (`fetchRemoteData`, `requestData`, `request`, `cancelAll`) & `NetCallConfigurationProtocol` (header/baseURL management, auth hook)
- `ImageCacheManager` — **MainActor** class conforming to `NetCallImageClientProtocol`, accessed via `ImageCacheManager.shared` or `init(client:sharedImageHeaders:countLimit:)`
  - Injected `NetCallClientProtocol` performs the network calls (image headers only, `useSharedHeaders: false`)
  - `cachedImage(for:)` — synchronous memory lookup, for first-frame rendering in SwiftUI
  - `fetchImage` / `preloadImages` — memory → disk (if `useDisk`) → network; concurrent calls for the same URL are coalesced
  - Decoding and disk I/O are `@concurrent` (never on the main thread); disk file name = SHA256 of the URL (CryptoKit), original data stored as-is
- `NetCallRequestInfo` — enum with cases: `get`, `post`, `put`, `patch`, `delete`
  - `URLTarget` — `.pathComponent(String)` (resolved against `baseURL`) or `.fullURL(String)`
  - `HeaderParam` — per-request headers + `useSharedHeaders` flag (default: `true`)
  - `CallParam` — optional `timeoutInterval`, `RetryPolicy` (maxRetry, delay, backoff, retryOnUnauthorized), `isRefreshCall`
  - `Body` — `.json(Data)` / `.raw(Data, contentType:)` + convenience `.json(_:encoder:)` for `Encodable`
- `NetCallError` — typed errors: `badRequest`, `responseFormat`, `unauthorized`, `clientError(code:)`, `serverError(code:)`, `cancelled`, `networkError(code:)`, `decodingError(message:)`, `customError(message:error:)`
- **401 handling** — `setUnauthorizedRefreshHook` registers a callback; on 401, concurrent requests coalesce into a single refresh task, then retry
- **Retry** — configurable via `CallParam.RetryPolicy` with exponential backoff; retries on network/server errors (+ optionally on 401)

## Logging

- PrintUI (`import PrintUI`), categories in `LogCategory` (`.data`, `.image`), always pass `category: LogCategory.x.rawValue`
- Errors: `logError("message", error: error, category:)` — never stringify the error into `metadata` (providers read `LogEvent.error`)
- Success logs only when `CallParam.printCall` is true; retries are logged at info level, `logError` only on the final failure; disk cache I/O failures are logged too
- `NetCallClient.disableLogging()` is global and irreversible: tests that call it must run last (single test in the `Logging` suite)

## Conventions

- MARK: comments to organize file sections
- Doc comments (`///`) on public API
- No force unwraps — use `guard let` / `throw`
- async/await only, no Combine or completion handlers
- camelCase variables, PascalCase types
