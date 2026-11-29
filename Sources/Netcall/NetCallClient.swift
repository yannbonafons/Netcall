import Foundation
import PrintUI

public typealias NetCallProtocol = NetCallClientProtocol & NetCallConfigurationProtocol

/// NetCallClient class used to execute http requests
public actor NetCallClient: NetCallProtocol {
    // MARK: - Properties
    let session: URLSession
    var sharedHeaders: [String: String]
    var baseURL: URL?
    var activeNetworkTasks: [UUID: Task<(Data, URLResponse), Error>]
    var unauthorizedRefreshHook: NetCallUnauthorizedRefreshHook?
    var unauthorizedRefreshTask: Task<Void, Error>?

    // MARK: - Init
    /// Initialize a NetCallClient. By default, you can already use the shared instance. Use this init only if you need a specific configuration
    /// - Parameters:
    ///   - session: URLSession. You can use NetCallClient.defaultNecallSession
    ///   - sharedHeaders: headers for API calls
    ///   - baseURL: domain for API calls
    public init(session: URLSession,
                sharedHeaders: [String: String] = [:],
                baseURL: URL? = nil) {
        self.session = session
        self.sharedHeaders = sharedHeaders
        self.baseURL = baseURL
        self.activeNetworkTasks = [:]
        self.unauthorizedRefreshHook = nil
        self.unauthorizedRefreshTask = nil
    }

    // MARK: - Shared
    public static let shared: NetCallProtocol = NetCallClient(session: defaultNecallSession)
    
    /// You can use this URLSession if you need to instanciate a NetCallClient
    public static var defaultNecallSession: URLSession {
        let conf = URLSessionConfiguration.default
        conf.allowsExpensiveNetworkAccess = true
        conf.httpMaximumConnectionsPerHost = 60
        conf.timeoutIntervalForRequest = 30
        return URLSession(configuration: conf)
    }
    
    // MARK: - Public static functions
    public static func disableLogging() {
        LoggerManager.instance.disableDefaultSubsystem()
    }
    
    // MARK: - Public functions
    public func updateSharedHeaders(_ headers: [String: String]) {
        self.sharedHeaders = headers
    }
    
    public func setSharedHeader(name: String, value: String?) {
        if let value {
            sharedHeaders[name] = value
        } else {
            sharedHeaders.removeValue(forKey: name)
        }
    }
    
    public func updateBaseURL(_ baseURL: String?) {
        if let baseURL {
            self.baseURL = URL(string: baseURL)
        } else {
            self.baseURL = nil
        }
    }
    
    public func cancelAll() {
        for task in activeNetworkTasks.values {
            task.cancel()
        }
        activeNetworkTasks.removeAll()
        
        unauthorizedRefreshTask?.cancel()
        unauthorizedRefreshTask = nil
    }
    
    public func setUnauthorizedRefreshHook(_ hook: NetCallUnauthorizedRefreshHook?) {
        unauthorizedRefreshHook = hook
    }
    
    /// Executes an HTTP request and decodes the JSON response.
    /// - Parameters:
    ///   - requestInfo: NetCallRequestInfo
    ///   - decoder: JSONDecoder to use for decoding
    /// - Returns: Decoded response payload
    public func fetchRemoteData<T: Codable & Sendable>(
        requestInfo: NetCallRequestInfo,
        decoder: JSONDecoder = JSONDecoder()
    ) async throws -> T {
        let data = try await requestData(requestInfo: requestInfo)
        
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw mapDecodingError(error)
        }
    }
    
    /// Executes an HTTP request without reading the response body.
    public func request(requestInfo: NetCallRequestInfo) async throws {
        _ = try await requestData(requestInfo: requestInfo)
    }
    
    /// Executes an HTTP request and returns the raw response data.
    public func requestData(requestInfo: NetCallRequestInfo) async throws -> Data {
        var retryCount = 0
        var hasWaitedForUnauthorizedRefresh = false
        
        while true {
            do {
                let (data, response) = try await executeNetworkRequest(requestInfo: requestInfo)
                let outcome = try await handleResponse(
                    data: data,
                    response: response,
                    requestInfo: requestInfo,
                    retryCount: &retryCount,
                    hasWaitedForUnauthorizedRefresh: &hasWaitedForUnauthorizedRefresh
                )
                
                if case .success(let payload) = outcome {
                    if requestInfo.callParam.printCall {
                        logInfo("Request success",
                                metadata: ["request info": requestInfo.description],
                                category: LogCategory.data.rawValue)
                    }
                    return payload
                } else {
                    logInfo("Retry request",
                            metadata: ["urlTarget": requestInfo.urlTarget.description,
                                       "retry count": "\(retryCount)"],
                            category: LogCategory.data.rawValue)
                }
            } catch {
                // `handleRequestFailure` only throws once retries are exhausted: that is the only real failure
                do {
                    try await handleRequestFailure(error,
                                                   retryCount: &retryCount,
                                                   callParam: requestInfo.callParam)
                } catch {
                    logError("Failed to request data",
                             error: error,
                             metadata: ["urlTarget": requestInfo.urlTarget.description,
                                        "retry count": "\(retryCount)"],
                             category: LogCategory.data.rawValue)
                    throw error
                }
                logInfo("Retry request",
                        metadata: ["urlTarget": requestInfo.urlTarget.description,
                                   "retry count": "\(retryCount)",
                                   "error": error.localizedDescription],
                        category: LogCategory.data.rawValue)
            }
        }
    }
}
