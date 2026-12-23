import Foundation

/// HTTP客户端协议
public protocol HTTPClient: Sendable {
    var account: Account { get }
    var session: URLSession { get }
    var properties: PropertyStorage { get }

    func request(url: URL, method: String, headers: [String: String]?, body: Data?) async throws -> (Data, HTTPURLResponse)
}

/// 属性存储
public actor PropertyStorage {
    private var storage: [String: Property] = [:]

    public init() {}

    public func get(_ key: String) -> Property? {
        return storage[key]
    }

    public func set(_ key: String, value: Property) {
        storage[key] = value
    }

    public func remove(_ key: String) {
        storage.removeValue(forKey: key)
    }
}

/// 默认HTTP客户端实现
public final class DefaultHTTPClient: HTTPClient, @unchecked Sendable {
    public let account: Account
    public let session: URLSession
    public let properties: PropertyStorage
    /// 每个客户端独立的 Cookie 存储。
    ///
    /// 不能使用 `HTTPCookieStorage.shared`：图书馆选座等独立系统的 CAS 登录会清理 /
    /// 覆盖 `cczu.edu.cn` 下的 TGT/Cookie，导致教务 SSO 会话被其他账号覆盖。
    public let cookieStorage: HTTPCookieStorage
    /// 雷池 WAF 会拦截 TLS 1.3 客户端指纹（URLSession 默认协商 TLS 1.3），
    /// 而对 TLS 1.2 + 浏览器 UA 放行。yktwx 专用会话强制上限为 TLS 1.2，
    /// 并与主会话共用 Cookie 存储，保证 `sl-session` 等 WAF Cookie 自动续传。
    private let tls12Session: URLSession

    public init(account: Account, configuration: URLSessionConfiguration = .default) {
        self.account = account

        // 调用方自带独立 Cookie 存储（如 .ephemeral）时沿用；否则改为独立的 ephemeral 会话，
        // 让每个客户端拥有互不干扰的内存 Cookie 存储。
        let resolvedConfiguration: URLSessionConfiguration
        if let storage = configuration.httpCookieStorage, storage !== HTTPCookieStorage.shared {
            resolvedConfiguration = configuration
        } else {
            let isolated = URLSessionConfiguration.ephemeral
            isolated.protocolClasses = configuration.protocolClasses
            isolated.httpAdditionalHeaders = configuration.httpAdditionalHeaders
            isolated.requestCachePolicy = configuration.requestCachePolicy
            isolated.allowsCellularAccess = configuration.allowsCellularAccess
            resolvedConfiguration = isolated
        }
        resolvedConfiguration.timeoutIntervalForRequest = 20
        resolvedConfiguration.timeoutIntervalForResource = 30
        resolvedConfiguration.httpCookieAcceptPolicy = .always
        resolvedConfiguration.httpShouldSetCookies = true

        let session = URLSession(configuration: resolvedConfiguration)
        self.session = session
        self.cookieStorage = session.configuration.httpCookieStorage ?? HTTPCookieStorage.shared
        self.properties = PropertyStorage()

        let tls12Config = URLSessionConfiguration.ephemeral
        tls12Config.protocolClasses = resolvedConfiguration.protocolClasses
        tls12Config.httpAdditionalHeaders = resolvedConfiguration.httpAdditionalHeaders
        tls12Config.requestCachePolicy = resolvedConfiguration.requestCachePolicy
        tls12Config.allowsCellularAccess = resolvedConfiguration.allowsCellularAccess
        tls12Config.timeoutIntervalForRequest = resolvedConfiguration.timeoutIntervalForRequest
        tls12Config.timeoutIntervalForResource = resolvedConfiguration.timeoutIntervalForResource
        tls12Config.httpCookieStorage = self.cookieStorage
        tls12Config.httpCookieAcceptPolicy = .always
        tls12Config.httpShouldSetCookies = true
        tls12Config.tlsMaximumSupportedProtocolVersion = .TLSv12
        self.tls12Session = URLSession(configuration: tls12Config)
    }

    public convenience init(username: String, password: String) {
        self.init(account: Account(username: username, password: password))
    }

    func session(for url: URL) -> URLSession {
        url.host?.lowercased() == CCZUConstants.CampusCard.baseURL.host?.lowercased()
            ? tls12Session
            : session
    }

    public func request(
        url: URL,
        method: String = "GET",
        headers: [String: String]? = nil,
        body: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body

        // 添加默认headers
        for (key, value) in CCZUConstants.defaultHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }

        // 添加自定义headers
        if let headers = headers {
            for (key, value) in headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
        }
        do {
            let (data, response) = try await session(for: url).data(for: request)
            guard let response = response as? HTTPURLResponse else { throw CCZUError.invalidResponse }
            if url.host == CCZUConstants.Jwqywx.loginURL.host {
                try TeachingResponseValidator.validate(data: data, response: response)
            }
            return (data, response)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CCZUError.networkError(error)
        }

    }

    // 发送 JSON（支持 Any 结构体, 以 JSONSerialization 组装）
    public func postJSON(url: URL, headers: [String: String] = [:], anyJSON: [String: Any]) async throws -> (Data, HTTPURLResponse) {
        var headers = headers
        headers["Content-Type"] = "application/json;charset=utf-8"
        let body = try JSONSerialization.data(withJSONObject: anyJSON, options: [])
        return try await post(url: url, headers: headers, body: body)
    }
}

extension HTTPClient {
    /// GET请求
    public func get(url: URL, headers: [String: String]? = nil) async throws -> (Data, HTTPURLResponse) {
        return try await request(url: url, method: "GET", headers: headers, body: nil)
    }

    /// POST请求
    public func post(url: URL, headers: [String: String]? = nil, body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        return try await request(url: url, method: "POST", headers: headers, body: body)
    }

    /// POST JSON请求
    public func postJSON<T: Encodable>(url: URL, headers: [String: String]? = nil, json: T) async throws -> (Data, HTTPURLResponse) {
        var allHeaders = headers ?? [:]
        allHeaders["Content-Type"] = "application/json"

        let jsonData = try JSONEncoder().encode(json)
        return try await post(url: url, headers: allHeaders, body: jsonData)
    }

    /// POST Form请求
    public func postForm(url: URL, headers: [String: String]? = nil, form: [String: String]) async throws -> (Data, HTTPURLResponse) {
        let fields = form.map { ($0.key, $0.value) }
        return try await postForm(url: url, headers: headers, fields: fields)
    }

    /// POST Form请求（保留字段顺序）
    public func postForm(url: URL, headers: [String: String]? = nil, fields: [(String, String)]) async throws -> (Data, HTTPURLResponse) {
        var allHeaders = headers ?? [:]
        allHeaders["Content-Type"] = "application/x-www-form-urlencoded"

        let formString = fields.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.1)" }
            .joined(separator: "&")
        let formData = formString.data(using: .utf8)

        return try await post(url: url, headers: allHeaders, body: formData)
    }

    /// POST Form请求（formData 别名）
    public func postForm(url: URL, headers: [String: String]? = nil, formData: [String: String]) async throws -> (Data, HTTPURLResponse) {
        return try await postForm(url: url, headers: headers, form: formData)
    }

    public func postMultipart(
        url: URL,
        headers: [String: String]? = nil,
        fields: [String: String],
        boundary: String = "Boundary-\(UUID().uuidString)"
    ) async throws -> (Data, HTTPURLResponse) {
        var allHeaders = headers ?? [:]
        allHeaders["Content-Type"] = "multipart/form-data; boundary=\(boundary)"

        var body = Data()
        for (name, value) in fields {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return try await post(url: url, headers: allHeaders, body: body)
    }
}
