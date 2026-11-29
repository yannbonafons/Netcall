# Netcall

Lightweight Swift networking library wrapping `URLSession`. Actor-based, fully `Sendable`, async/await only.

## Features

- **Actor-isolated client** — thread-safe by design (`NetCallClient` is an `actor`)
- **HTTP methods** — GET, POST, PUT, PATCH, DELETE
- **Base URL + path components** or full URLs
- **Shared headers** — set once, applied to every request (overridable per-request)
- **Retry policy** — configurable max retries, delay, exponential backoff
- **401 handling** — automatic token refresh via `unauthorizedRefreshHook`, with request coalescing
- **Request cancellation** — `cancelAll()` to cancel in-flight requests
- **Typed errors** — `NetCallError` maps HTTP status codes, network errors, and decoding failures
- **Image loading** — `ImageCacheManager` with memory + optional disk cache, request deduplication and synchronous memory lookup (no placeholder flicker)

## Requirements

- iOS 18+
- Swift 6.0
- Xcode 26+

## Installation

### Swift Package Manager

```swift
dependencies: [
    .package(url: "https://github.com/yannbonafons/Netcall", from: "2.1.0")
]
```

## Quick Start

```swift
import Netcall

// Configure the shared client
let client = NetCallClient.shared
await client.updateBaseURL("https://api.example.com")
await client.updateSharedHeaders(["Authorization": "Bearer token"])

// GET request
let users: [User] = try await client.fetchRemoteData(
    requestInfo: .get(url: .pathComponent("/users"))
)

// POST request with JSON body
let newUser: User = try await client.fetchRemoteData(
    requestInfo: .post(
        url: .pathComponent("/users"),
        body: try .json(CreateUserRequest(name: "John"))
    )
)

// With retry policy
let data: MyResponse = try await client.fetchRemoteData(
    requestInfo: .get(
        url: .fullURL("https://other-api.com/data"),
        callParam: .init(retryPolicy: .init(maxRetry: 3))
    )
)

// 401 auto-refresh
await client.setUnauthorizedRefreshHook {
    // Refresh your token here
    let newToken = try await refreshToken()
    await client.setSharedHeader(name: "Authorization", value: "Bearer \(newToken)")
}
```

### Custom instance

Need a specific configuration instead of `.shared`? Instantiate your own client (use `NetCallClient.defaultNecallSession` if you don't need a custom `URLSession`):

```swift
let client = NetCallClient(
    session: NetCallClient.defaultNecallSession,
    sharedHeaders: ["Authorization": "Bearer token"],
    baseURL: URL(string: "https://api.example.com")
)
```

## Images

`ImageCacheManager` is the entry point for images. It is `@MainActor`: memory cache lookups are synchronous, while network requests are delegated to the injected `NetCallClientProtocol`. Decoding and disk I/O run off the main thread.

- **Memory cache** — `NSCache`, limited to `ImageCacheManager.defaultCountLimit` images by default
- **Disk cache** — opt-in per call with `useDisk`, stored in the Caches directory (persists across launches)
- **Deduplication** — concurrent `fetchImage` / `preloadImages` calls for the same URL perform a single request
- **Image headers** — dedicated headers; the client's shared API headers are **not** sent with image requests

```swift
let images = ImageCacheManager.shared
images.setImageSharedHeader(name: "X-Api-Key", value: "key")

// Preload (e.g. before displaying a list)
await images.preloadImages(from: urls, useDisk: true)

// Fetch: memory -> disk -> network
let image = await images.fetchImage(from: url, useDisk: true)

// Synchronous memory lookup, never hits disk or network
let cached = images.cachedImage(for: url)
```

### SwiftUI usage

Read the memory cache synchronously in `body` so an already-loaded image is displayed on the first frame (no placeholder flicker in scroll views):

```swift
struct RemoteImage: View {
    let url: String
    @State private var loadedImage: UIImage?
    private let images = ImageCacheManager.shared

    var body: some View {
        Group {
            if let image = loadedImage ?? images.cachedImage(for: url) {
                Image(uiImage: image).resizable()
            } else {
                ProgressView()
            }
        }
        .task(id: url) {
            guard images.cachedImage(for: url) == nil else { return }
            loadedImage = await images.fetchImage(from: url, useDisk: true)
        }
    }
}
```

### Custom instance

```swift
let images = ImageCacheManager(
    client: myClient,
    sharedImageHeaders: ["X-Api-Key": "key"],
    countLimit: 200
)
```

## Logging

Netcall logs through [PrintUI](https://github.com/yannbonafons/PrintUI) (3.0+), using two categories: `data` (requests) and `image` (image loading).

- Failed requests and failed image fetches are logged at `.error` level, with the underlying error forwarded to providers through `LogEvent.error` (it is not part of the metadata).
- Successful requests are only logged for calls created with `CallParam(printCall: true)`.
- Retries are logged at `.info` level; only the final failure (retries exhausted) is logged at `.error`.
- Register your own `LogProvider` with `LoggerManager.instance.setProviders(providers:)`, or silence Netcall with `NetCallClient.disableLogging()` (global, irreversible for the process).

## Migrating from 1.x

Image APIs moved from `NetCallClient` to `ImageCacheManager`:

| 1.x | 2.0 |
| --- | --- |
| `await NetCallClient.shared.fetchImage(from:useDisk:)` | `await ImageCacheManager.shared.fetchImage(from:useDisk:)` |
| `await NetCallClient.shared.preloadImages(from:useDisk:)` | `await ImageCacheManager.shared.preloadImages(from:useDisk:)` |
| `await NetCallClient.shared.setImageSharedHeader(name:value:)` | `ImageCacheManager.shared.setImageSharedHeader(name:value:)` (synchronous) |
| `NetCallClient(session:sharedHeaders:sharedImageHeaders:baseURL:)` | `NetCallClient(session:sharedHeaders:baseURL:)` + `ImageCacheManager(client:sharedImageHeaders:countLimit:)` |
| — | `ImageCacheManager.shared.cachedImage(for:)` (new) |

`NetCallProtocol` no longer includes `NetCallImageClientProtocol`, which is now `@MainActor`-isolated. Images cached on disk by 1.x are not reused (the file naming changed).

## Example App: NetcallApp

Launch the Example app located in the `Example/` folder for a working demo.

## License

MIT — see [LICENSE](LICENSE).
