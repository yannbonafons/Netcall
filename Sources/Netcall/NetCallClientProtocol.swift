//
//  NetCallClientProtocol.swift
//  Netcall
//
//  Created by Yann Bonafons on 05/04/2026.
//

import UIKit

public protocol NetCallClientProtocol {
    /// Fetch
    func fetchRemoteData<T: Codable & Sendable>(requestInfo: NetCallRequestInfo, decoder: JSONDecoder) async throws -> T

    /// Raw data
    func requestData(requestInfo: NetCallRequestInfo) async throws -> Data

    /// Fire-and-forget (204, etc.)
    func request(requestInfo: NetCallRequestInfo) async throws

    /// Request lifecycle
    func cancelAll() async
}

extension NetCallClientProtocol {
    /// Convenience: uses a default `JSONDecoder`.
    public func fetchRemoteData<T: Codable & Sendable>(requestInfo: NetCallRequestInfo) async throws -> T {
        try await fetchRemoteData(requestInfo: requestInfo, decoder: JSONDecoder())
    }
}

public protocol NetCallConfigurationProtocol {
    /// Confugure  all headers
    func updateSharedHeaders(_ headers: [String: String]) async
    
    /// Set a specific header
    func setSharedHeader(name: String, value: String?) async
    
    /// Set base URL (domain use on all NetCallClientProtocol requests)
    func updateBaseURL(_ baseURL: String?) async
    
    /// Set a refresh hook that will be called on a 401 error. This is the opportunity to refresh an auth token
    func setUnauthorizedRefreshHook(_ hook: NetCallUnauthorizedRefreshHook?) async
}

public protocol NetCallImageClientProtocol {
    /// Synchronously returns the image if it is already in memory cache. Never hits disk or network.
    /// Use it to render an image on the first frame (e.g. in a SwiftUI `body`) and avoid placeholder flicker.
    func cachedImage(for urlString: String) -> UIImage?

    /// Fetch an image. The fetched image will be store in cache (and optionally on the disk)
    /// If `fetchImage` or `preloadImages`is called several times with the same `urlString`, request will be done just once
    func fetchImage(from urlString: String, useDisk: Bool) async -> UIImage?
    
    /// Preload an array of images and store them in cache (and optionally on the disk)
    /// If `fetchImage` or `preloadImages`is called several times with the same `urlString`, request will be done just once
    func preloadImages(from urlStrings: [String], useDisk: Bool) async

    /// Set a specific header for image fetching
    func setImageSharedHeader(name: String, value: String?)
}
