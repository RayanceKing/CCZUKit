import Foundation

public typealias CampusCardPasswordEncoder = @Sendable (_ password: String, _ keyboard: CampusCardKeyboard) throws -> String

public enum CampusCardAuthenticationMode: Sendable, Equatable {
    case oauth
    case webSessionCookies
}

@MainActor
public final class CampusCardApplication {
    public let client: DefaultHTTPClient
    public let basicAuthorization: String?
    public let passwordEncoder: CampusCardPasswordEncoder?
    public let authenticationMode: CampusCardAuthenticationMode
    public private(set) var accessToken: String?
    public private(set) var user: CampusCardUser?
    private var referer = CCZUConstants.CampusCard.loginReferer

    public init(
        client: DefaultHTTPClient,
        basicAuthorization: String? = CCZUConstants.CampusCard.oauthBasicAuthorization,
        passwordEncoder: CampusCardPasswordEncoder? = nil,
        authenticationMode: CampusCardAuthenticationMode = .oauth
    ) {
        self.client = client
        self.basicAuthorization = basicAuthorization
        self.passwordEncoder = passwordEncoder
        self.authenticationMode = authenticationMode
    }

    /// 访问 `/plat/login` 建立 WAF 与会话 Cookie（如 `sl-session`、`SESSION`、`locSession`）。
    /// 必须在拉取安全键盘与提交 OAuth 表单前调用，否则请求会被雷池 WAF 拦截。
    @discardableResult
    public func prepareWebSession() async throws -> String {
        var components = URLComponents(url: CCZUConstants.CampusCard.baseURL.appendingPathComponent(CCZUConstants.CampusCard.platLoginPath), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "synAccessSource", value: CCZUConstants.CampusCard.accessSource),
            URLQueryItem(name: "loginFrom", value: CCZUConstants.CampusCard.accessSource),
            URLQueryItem(name: "type", value: "logout")
        ]
        var headers = CCZUConstants.CampusCard.browserHeaders(document: true)
        headers["Upgrade-Insecure-Requests"] = "1"
        let (data, response) = try await client.get(url: components.url!, headers: headers)
        try validateResponse(data: data, response: response)
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// 访问登录后的 H5 首页 `/plat/shouyeUser`，确认会话可用并切换后续 Referer。
    @discardableResult
    public func openHomePage() async throws -> String {
        let url = CCZUConstants.CampusCard.baseURL.appendingPathComponent(CCZUConstants.CampusCard.shouyeUserPath)
        var headers = CCZUConstants.CampusCard.browserHeaders(referer: CCZUConstants.CampusCard.loginReferer, document: true)
        headers["Upgrade-Insecure-Requests"] = "1"
        let (data, response) = try await client.get(url: url, headers: headers)
        try validateResponse(data: data, response: response)
        referer = CCZUConstants.CampusCard.homeReferer
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// 首页应用/组件配置（`/berserker-app/appScheme/info?type=user&serviceType=h5`）
    public func getHomeSchemeInfo() async throws -> [String: Any] {
        let url = makeURL(
            path: CCZUConstants.CampusCard.homeSchemeInfoPath,
            query: [
                URLQueryItem(name: "type", value: "user"),
                URLQueryItem(name: "serviceType", value: CCZUConstants.CampusCard.accessSource),
                URLQueryItem(name: "synAccessSource", value: CCZUConstants.CampusCard.accessSource)
            ]
        )
        let (data, response) = try await client.get(url: url, headers: bearerHeaders())
        try validateResponse(data: data, response: response)
        let result = try decode(CampusCardSchemeResponse.self, from: data)
        guard result.code == 200, result.success else {
            throw CCZUError.unknown(result.message ?? "一卡通首页配置查询失败")
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = object["data"] as? [String: Any] else {
            throw CCZUError.invalidResponse
        }
        return payload
    }

    public func getNumberKeyboard() async throws -> CampusCardKeyboard {
        let url = makeURL(
            path: CCZUConstants.CampusCard.numberKeyboardPath,
            query: [
                URLQueryItem(name: "type", value: "Standard"),
                URLQueryItem(name: "order", value: "0"),
                URLQueryItem(name: "synAccessSource", value: CCZUConstants.CampusCard.accessSource)
            ]
        )
        let (data, response) = try await client.get(url: url, headers: baseHeaders())
        try validateResponse(data: data, response: response)
        let result = try decode(CampusCardKeyboardResponse.self, from: data)
        guard result.code == 200 else { throw CCZUError.unknown("获取一卡通安全键盘失败") }
        return result.data
    }

    @discardableResult
    public func login(password: String) async throws -> CampusCardUser {
        try await prepareWebSession()
        let keyboard = try await getNumberKeyboard()
        let encodedPassword = try passwordEncoder?(password, keyboard) ?? keyboard.encrypt(password: password)
        let fallbackPassword = password + "$1$" + (keyboard.uuid ?? "")
        return try await login(encodedPassword: encodedPassword, fallbackPassword: fallbackPassword)
    }

    @discardableResult
    public func login(encodedPassword: String) async throws -> CampusCardUser {
        try await prepareWebSession()
        return try await login(encodedPassword: encodedPassword, fallbackPassword: nil)
    }

    private func login(encodedPassword: String, fallbackPassword: String?) async throws -> CampusCardUser {
        let url = makeURL(path: CCZUConstants.CampusCard.oauthTokenPath)
        let result = try await requestAccessToken(url: url, password: encodedPassword)
        let tokenResponse: CampusCardTokenResponse
        do {
            try validateResponse(data: result.data, response: result.response)
            tokenResponse = try decode(CampusCardTokenResponse.self, from: result.data)
        } catch {
            guard let fallbackPassword, result.response.statusCode == 400 else { throw error }
            let fallback = try await requestAccessToken(url: url, password: fallbackPassword)
            try validateResponse(data: fallback.data, response: fallback.response)
            tokenResponse = try decode(CampusCardTokenResponse.self, from: fallback.data)
        }
        accessToken = tokenResponse.accessToken
        let user = try await getCurrentUser()
        _ = try await openHomePage()
        return user
    }

    private func requestAccessToken(url: URL, password: String) async throws -> (data: Data, response: HTTPURLResponse) {
        let fields = [
            ("username", client.account.username),
            ("password", password),
            ("grant_type", "password"),
            ("scope", "all"),
            ("loginFrom", "h5"),
            ("logintype", "snoNew"),
            ("device_token", "h5"),
            ("synAccessSource", CCZUConstants.CampusCard.accessSource)
        ]
        return try await client.post(url: url, headers: authHeaders(), body: formEncoded(fields))
    }

    public func getCurrentUser() async throws -> CampusCardUser {
        let url = makeURL(
            path: CCZUConstants.CampusCard.currentUserPath,
            query: [URLQueryItem(name: "synAccessSource", value: CCZUConstants.CampusCard.accessSource)]
        )
        let (data, response) = try await client.get(url: url, headers: bearerHeaders())
        try validateResponse(data: data, response: response)
        let result = try decode(CampusCardUserResponse.self, from: data)
        guard result.code == 200, result.success else {
            throw CCZUError.unknown(result.message ?? "一卡通用户信息查询失败")
        }
        user = result.data
        return result.data
    }

    public func getFeeItem(feeItemID: Int) async throws -> CampusFeeItem {
        let url = makeURL(
            path: CCZUConstants.CampusCard.feeItemPath,
            query: [
                URLQueryItem(name: "feeitemid", value: String(feeItemID)),
                URLQueryItem(name: "synAccessSource", value: CCZUConstants.CampusCard.accessSource)
            ]
        )
        let (data, response) = try await client.get(url: url, headers: chargeHeaders())
        try validateResponse(data: data, response: response)
        let result = try decode(CampusFeeItemResponse.self, from: data)
        guard result.code == 200, result.message == "success", let feeItem = result.feeItem else {
            throw CCZUError.unknown(result.message)
        }
        return feeItem
    }

    public func getFeeOptions(
        feeItemID: Int,
        level: Int,
        campus: CampusFeeOption? = nil,
        building: CampusFeeOption? = nil
    ) async throws -> [CampusFeeOption] {
        guard (0...2).contains(level) else { throw CCZUError.unknown("电费选项级别必须为 0、1 或 2") }
        if level >= 1, campus == nil { throw CCZUError.missingData("查询楼栋前需要选择校区") }
        if level >= 2, building == nil { throw CCZUError.missingData("查询房间前需要选择楼栋") }

        var fields: [(String, String)] = [
            ("feeitemid", String(feeItemID)),
            ("type", "select"),
            ("level", String(level))
        ]
        if let campus { fields.append(("xiaoqu_id", campus.value)) }
        if let building { fields.append(("loudong_id", building.value)) }
        let (data, response) = try await client.post(
            url: makeURL(path: CCZUConstants.CampusCard.feeOptionsPath),
            headers: chargeHeaders(contentType: "application/x-www-form-urlencoded"),
            body: formEncoded(fields)
        )
        try validateResponse(data: data, response: response)
        let result = try decode(CampusFeeOptionsResponse.self, from: data)
        guard result.code == 200, result.message == "success" else {
            throw CCZUError.unknown(result.message)
        }
        return result.map.data
    }

    public func queryElectricity(
        feeItemID: Int,
        campus: CampusFeeOption,
        building: CampusFeeOption,
        room: CampusFeeOption
    ) async throws -> CampusElectricityResult {
        let fields = [
            ("feeitemid", String(feeItemID)),
            ("type", CCZUConstants.CampusCard.electricityQueryType),
            ("level", "3"),
            ("xiaoqu_id", campus.value),
            ("loudong_id", building.value),
            ("room_id", room.value)
        ]
        let (data, response) = try await client.post(
            url: makeURL(path: CCZUConstants.CampusCard.feeOptionsPath),
            headers: chargeHeaders(contentType: "application/x-www-form-urlencoded"),
            body: formEncoded(fields)
        )
        try validateResponse(data: data, response: response)
        let result = try decode(CampusElectricityResult.self, from: data)
        guard result.code == 200, result.message == "success" else {
            throw CCZUError.unknown(result.message)
        }
        return result
    }

    public func queryWaterCard(scene: String = "recharge") async throws -> CampusCardBalanceResponse {
        let url = makeURL(
            path: CCZUConstants.CampusCard.queryWaterCardPath,
            query: [
                URLQueryItem(name: "scene", value: scene),
                URLQueryItem(name: "synAccessSource", value: CCZUConstants.CampusCard.accessSource)
            ]
        )
        let (data, response) = try await client.get(url: url, headers: bearerHeaders())
        try validateResponse(data: data, response: response)
        let result = try decode(CampusCardBalanceResponse.self, from: data)
        guard result.code == 200, result.success else {
            throw CCZUError.unknown(result.message ?? "一卡通查询失败")
        }
        return result
    }

    private struct CampusCardTokenResponse: Decodable {
        let accessToken: String
        enum CodingKeys: String, CodingKey { case accessToken = "access_token" }
    }

    private struct CampusCardUserResponse: Decodable {
        let code: Int
        let success: Bool
        let data: CampusCardUser
        let message: String?
        enum CodingKeys: String, CodingKey { case code, success, data, message = "msg" }
    }

    private struct CampusFeeItemResponse: Decodable {
        let message: String
        let code: Int
        let feeItem: CampusFeeItem?
        enum CodingKeys: String, CodingKey { case message = "msg", code, feeItem = "feeitem" }
    }

    private struct CampusCardSchemeResponse: Decodable {
        let code: Int
        let success: Bool
        let message: String?
        enum CodingKeys: String, CodingKey { case code, success, message = "msg" }
    }

    private func baseHeaders() -> [String: String] {
        CCZUConstants.CampusCard.browserHeaders(referer: referer)
    }

    private func authHeaders() throws -> [String: String] {
        guard let basicAuthorization, !basicAuthorization.isEmpty else {
            throw CCZUError.missingData("登录一卡通需要配置 OAuth Basic Authorization")
        }
        var headers = baseHeaders()
        headers["Origin"] = CCZUConstants.CampusCard.baseURL.absoluteString
        headers["Authorization"] = basicAuthorization
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        return headers
    }

    private func bearerHeaders() throws -> [String: String] {
        if authenticationMode == .webSessionCookies {
            return baseHeaders()
        }
        guard let accessToken else { throw CCZUError.notLoggedIn }
        var headers = baseHeaders()
        headers["synjones-auth"] = "bearer \(accessToken)"
        return headers
    }

    private func chargeHeaders(contentType: String? = nil) throws -> [String: String] {
        var headers: [String: String]
        if authenticationMode == .webSessionCookies {
            headers = baseHeaders()
        } else {
            guard let basicAuthorization, !basicAuthorization.isEmpty else {
                throw CCZUError.missingData("查询电费需要配置 charge Basic Authorization")
            }
            headers = try bearerHeaders()
            headers["Authorization"] = basicAuthorization
        }
        headers["Origin"] = CCZUConstants.CampusCard.baseURL.absoluteString
        headers["Referer"] = "\(CCZUConstants.CampusCard.baseURL.absoluteString)/charge-app/"
        if let contentType { headers["Content-Type"] = contentType }
        return headers
    }

    private func makeURL(path: String, query: [URLQueryItem] = []) -> URL {
        var components = URLComponents(url: CCZUConstants.CampusCard.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.isEmpty ? nil : query
        return components.url!
    }

    private func formEncoded(_ fields: [(String, String)]) -> Data {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._*")
        let encoded = fields.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    private func validateResponse(data: Data, response: HTTPURLResponse) throws {
        guard (200..<300).contains(response.statusCode) else {
            let html = String(data: data, encoding: .utf8) ?? ""
            if response.statusCode == 403 && (html.contains("safeline") || html.contains("slg-title")) {
                throw CCZUError.loginFailed("一卡通请求被雷池 WAF 拦截，请确认使用伪装 UA 且网络环境可访问 yktwx.cczu.edu.cn")
            }
            throw CCZUError.networkError(NSError(domain: "HTTP", code: response.statusCode))
        }
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw CCZUError.decodingError(error) }
    }
}