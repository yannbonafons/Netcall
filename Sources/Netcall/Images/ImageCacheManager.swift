//
//  ImageCacheManager.swift
//  Netcall
//
//  Created by Yann Bonafons on 10/05/2026.
//

import CryptoKit
import Foundation
import UIKit
import PrintUI

/// Entry point for image fetching. MainActor-isolated so that memory cache lookups are synchronous,
/// network calls are delegated to the injected `NetCallClientProtocol`.
public final class ImageCacheManager: NetCallImageClientProtocol {
    // MARK: - Properties
    public static let defaultCountLimit = 100

    private let client: NetCallClientProtocol
    private let memoryCache = NSCache<NSString, UIImage>()
    private var sharedImageHeaders: [String: String]
    private var activeImageFetchTasks: [String: Task<UIImage?, Never>] = [:]

    // MARK: - Init
    /// Initialize an ImageCacheManager. By default, you can already use the shared instance. Use this init only if you need a specific configuration
    /// - Parameters:
    ///   - client: client used to perform image requests
    ///   - sharedImageHeaders: headers for image fetching
    ///   - countLimit: maximum number of images kept in memory
    public init(client: NetCallClientProtocol,
                sharedImageHeaders: [String: String] = [:],
                countLimit: Int = ImageCacheManager.defaultCountLimit) {
        self.client = client
        self.sharedImageHeaders = sharedImageHeaders
        memoryCache.countLimit = countLimit
    }

    // MARK: - Shared
    public static let shared: NetCallImageClientProtocol = ImageCacheManager(client: NetCallClient.shared)

    // MARK: - Public functions
    public func setImageSharedHeader(name: String, value: String?) {
        if let value {
            sharedImageHeaders[name] = value
        } else {
            sharedImageHeaders.removeValue(forKey: name)
        }
    }

    public func cachedImage(for urlString: String) -> UIImage? {
        memoryCache.object(forKey: urlString as NSString)
    }

    public func fetchImage(from urlString: String, useDisk: Bool) async -> UIImage? {
        if let cached = cachedImage(for: urlString) {
            return cached
        }

        if let inFlightTask = activeImageFetchTasks[urlString] {
            return await inFlightTask.value
        }

        let task = Task<UIImage?, Never> {
            await self.loadImage(from: urlString, useDisk: useDisk)
        }
        activeImageFetchTasks[urlString] = task

        let image = await task.value
        activeImageFetchTasks[urlString] = nil
        return image
    }

    public func preloadImages(from urlStrings: [String], useDisk: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            for urlString in urlStrings {
                group.addTask {
                    _ = await self.fetchImage(from: urlString, useDisk: useDisk)
                }
            }
        }
    }

    // MARK: - Private functions
    /// Disk first (if enabled), then network. Decoding and disk I/O run off the MainActor.
    private func loadImage(from urlString: String, useDisk: Bool) async -> UIImage? {
        let diskPath = Self.cachePath(for: urlString)

        if useDisk, let diskImage = await Self.loadFromDisk(diskPath) {
            memoryCache.setObject(diskImage, forKey: urlString as NSString)
            return diskImage
        }

        do {
            let data = try await client.requestData(
                requestInfo: .get(url: .fullURL(urlString),
                                  queryItems: [],
                                  headerParam: NetCallRequestInfo.HeaderParam(headers: sharedImageHeaders,
                                                                              useSharedHeaders: false),
                                  callParam: NetCallRequestInfo.CallParam(timeoutInterval: 10,
                                                                          retryPolicy: NetCallRequestInfo.CallParam.RetryPolicy.default))
            )

            guard let fetchedImage = await Self.decodeImage(from: data) else {
                throw URLError(.cannotDecodeContentData)
            }
            memoryCache.setObject(fetchedImage, forKey: urlString as NSString)

            if useDisk {
                Task(priority: .utility) {
                    await Self.writeToDisk(data, at: diskPath)
                }
            }
            return fetchedImage
        } catch let error {
            logError("Failed to fetch image",
                     error: error,
                     category: LogCategory.image.rawValue)
            return nil
        }
    }

    /// SHA256 of the URL: stable across launches (unlike `hashValue`, which is randomly seeded per process)
    nonisolated static func cachePath(for imageURLString: String) -> URL {
        let folder = URL.cachesDirectory
        let digest = SHA256.hash(data: Data(imageURLString.utf8))
        let fileName = digest.map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(fileName)
    }

    @concurrent
    private static func decodeImage(from data: Data) async -> UIImage? {
        UIImage(data: data)
    }

    @concurrent
    private static func loadFromDisk(_ url: URL) async -> UIImage? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            return UIImage(data: try Data(contentsOf: url))
        } catch {
            logError("Failed to read image from disk",
                     error: error,
                     category: LogCategory.image.rawValue)
            return nil
        }
    }

    /// Stores the original payload: no re-encoding cost, no quality loss, transparency preserved
    @concurrent
    private static func writeToDisk(_ data: Data, at url: URL) async {
        do {
            try data.write(to: url)
        } catch {
            logError("Failed to write image to disk",
                     error: error,
                     category: LogCategory.image.rawValue)
        }
    }
}
