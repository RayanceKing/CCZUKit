import Foundation

public typealias LibrarySeatRequestSigner = @Sendable (_ url: URL, _ requestID: String, _ requestDate: String) throws -> String

@MainActor
public final class LibrarySeatApplication {
    public let client: DefaultHTTPClient
    public let requestSigner: LibrarySeatRequestSigner?
    public private(set) var token: String?
    public private(set) var user: LibraryUser?

    public init(client: DefaultHTTPClient, requestSigner: LibrarySeatRequestSigner? = nil) {
        self.client = client
        self.requestSigner = requestSigner
    }

    /// 使用图书馆专用账号创建客户端。
    ///
    /// 该客户端拥有独立的 DefaultHTTPClient 和 Cookie 会话，不会读取或覆盖教务应用的账号。
    public convenience init(credentials: LibrarySeatCredentials, requestSigner: LibrarySeatRequestSigner? = nil) {
        self.init(
            client: DefaultHTTPClient(username: credentials.username, password: credentials.password),
            requestSigner: requestSigner
        )
    }

    public convenience init(username: String, password: String, requestSigner: LibrarySeatRequestSigner? = nil) {
        self.init(
            credentials: LibrarySeatCredentials(username: username, password: password),
            requestSigner: requestSigner
        )
    }

    @discardableResult
    public func login() async throws -> LibraryUser {
        clearCASCookies()
        do {
            return try await performLogin()
        } catch CCZUError.seatAccountMismatch {
            // 极端情况下仍复用了旧会话，再清一次并强制重试。
            clearCASCookies()
            token = nil
            user = nil
            return try await performLogin()
        }
    }

    private func performLogin() async throws -> LibraryUser {
        let casToken = try await obtainCASToken()
        let authURL = try makeURL(path: CCZUConstants.LibrarySeat.ssoAuthPath, query: ["token": casToken])
        var authHeaders = baseHeaders(for: authURL)
        authHeaders["Content-Type"] = "application/json"
        let (authData, authResponse) = try await client.postJSON(
            url: authURL,
            headers: signedHeaders(authHeaders, url: authURL),
            json: ["token": casToken]
        )
        guard authResponse.statusCode == 200 else {
            throw CCZUError.loginFailed("座位系统登录 HTTP 状态码: \(authResponse.statusCode)")
        }
        let auth = try decode(LibraryAPIResponse<LibraryToken>.self, from: authData)
        token = auth.data.token
        let loggedInUser = try await getUser()
        let expected = client.account.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let actual = loggedInUser.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !expected.isEmpty, !actual.isEmpty, expected != actual {
            throw CCZUError.seatAccountMismatch
        }
        return loggedInUser
    }

    /// 清除座位系统与 CAS 的旧会话 Cookie，确保用输入账号重新走登录表单。
    private func clearCASCookies() {
        let storage = HTTPCookieStorage.shared
        for cookie in storage.cookies ?? [] {
            let name = cookie.name.lowercased()
            let domain = cookie.domain.lowercased()
            guard domain.contains("cczu.edu.cn") else { continue }
            // CASTGC/TGC 可能挂在父域 `.cczu.edu.cn` 上，必须按名字清理，
            // 否则 CAS 仍会凭旧 TGT 直接签发其他账号的 ticket。
            let isCASLoginCookie = name == "castgc" || name == "tgc" || name == "rememberme"
            let isSeatSessionCookie = (domain.contains("zuowei.cczu.edu.cn") || domain.contains("sso.cczu.edu.cn"))
                && (name == "jsessionid" || name == "rememberme")
            if isCASLoginCookie || isSeatSessionCookie {
                storage.deleteCookie(cookie)
            }
        }
    }

    public func getBuildings() async throws -> [LibraryBuilding] {
        let filters = try await getFilters()
        return filters.buildings
    }

    public func getRooms() async throws -> [LibraryRoom] {
        let filters = try await getFilters()
        return filters.rooms
    }

    public func getFloors(buildingId: Int) async throws -> [LibraryFloor] {
        let url = try authenticatedURL(path: "\(CCZUConstants.LibrarySeat.floorsPath)/\(buildingId)")
        let (data, response) = try await client.post(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        return try decode(LibraryAPIResponse<[LibraryFloor]>.self, from: data).data
    }

    public func getRoomLayout(roomId: Int, date: String, begin: Int) async throws -> LibraryRoomLayout {
        let url = try authenticatedURL(
            path: "\(CCZUConstants.LibrarySeat.layoutPath)/\(roomId)/\(date)",
            query: ["id": String(roomId), "date": date, "begin": String(begin)]
        )
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        return try decode(LibraryAPIResponse<LibraryRoomLayout>.self, from: data).data
    }

    /// 获取某个馆区指定日期的各阅览室余座统计。
    public func getRoomStats(buildingId: Int, date: String) async throws -> [LibraryRoomStat] {
        let url = try authenticatedURL(
            path: "\(CCZUConstants.LibrarySeat.statsPath)/\(buildingId)/\(date)",
            query: ["buildingId": String(buildingId), "date": date]
        )
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        return try decode(LibraryAPIResponse<[LibraryRoomStat]>.self, from: data).data
    }

    public func getStartTimes(seatId: Int, date: String) async throws -> [LibrarySeatTime] {
        let url = try authenticatedURL(
            path: "/rest/v2/startTimesForSeat/\(seatId)/\(date)",
            query: ["seatId": String(seatId), "date": date]
        )
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        // 座位不可用时服务端返回 data:null（常伴随 status:fail），按空时段处理。
        return try decodeSeatTimes(from: data)?.startTimesValue ?? []
    }

    public func getEndTimes(seatId: Int, date: String, start: Int) async throws -> [LibrarySeatTime] {
        let url = try authenticatedURL(
            path: "/rest/v2/endTimesForSeat/\(seatId)/\(date)/\(start)",
            query: ["seatId": String(seatId), "date": date, "start": String(start)]
        )
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        return try decodeSeatTimes(from: data)?.endTimesValue ?? []
    }

    /// 宽松解码时段响应：允许 data 为 null / status 为 fail，不抛格式异常。
    private func decodeSeatTimes(from data: Data) throws -> SeatTimesData? {
        struct Envelope: Decodable {
            let data: SeatTimesData?
        }
        return (try JSONDecoder().decode(Envelope.self, from: data)).data
    }

    /// 兼容旧接口：只返回背景图。完整点选流程请用 `getCaptchaChallenge()`。
    public func getCaptcha() async throws -> LibraryCaptcha {
        LibraryCaptcha(imageData: try await getCaptchaChallenge().imageData)
    }

    /// 获取点选验证码挑战（含提示图、背景图、需点击的个点数）。
    /// challenge.token 即预约时 `reserveSeat(authId:)` 需要的 authId。
    public func getCaptchaChallenge() async throws -> LibraryCaptchaChallenge {
        let seatToken = try seatToken()
        let username = user?.username ?? client.account.username
        guard var components = URLComponents(string: "\(CCZUConstants.LibrarySeat.baseURL.absoluteString)/cap/captcha/\(seatToken)") else {
            throw CCZUError.invalidResponse
        }
        components.queryItems = [URLQueryItem(name: "username", value: username)]
        guard let url = components.url else { throw CCZUError.invalidResponse }
        let (data, response) = try await client.post(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)

        struct CaptchaResponse: Decodable {
            let status: String
            let token: String?
            let wordCheckCount: Int?
            let wordImage: String?
            let image: String?
        }
        let raw = try decode(CaptchaResponse.self, from: data)
        guard raw.status.uppercased() == "OK", let token = raw.token else {
            throw CCZUError.captchaInvalid
        }
        return LibraryCaptchaChallenge(
            token: token,
            wordCheckCount: max(1, raw.wordCheckCount ?? 1),
            wordImageData: Self.decodedCaptchaImage(raw.wordImage),
            imageData: Self.decodedCaptchaImage(raw.image)
        )
    }

    /// 校验点选结果，返回可直接传给 `reserveSeat(authId:)` 的 token。
    public func verifyCaptcha(challenge: LibraryCaptchaChallenge, points: [LibraryCaptchaPoint]) async throws -> String {
        guard let currentUser = user else { throw CCZUError.notLoggedIn }
        let encodedPoints = try JSONEncoder().encode(points).base64EncodedString()
        guard var components = URLComponents(string: "\(CCZUConstants.LibrarySeat.baseURL.absoluteString)/cap/checkCaptcha") else {
            throw CCZUError.invalidResponse
        }
        components.queryItems = [
            URLQueryItem(name: "a", value: encodedPoints),
            URLQueryItem(name: "token", value: challenge.token),
            URLQueryItem(name: "userId", value: String(currentUser.id)),
            URLQueryItem(name: "username", value: currentUser.username)
        ]
        guard let url = components.url else { throw CCZUError.invalidResponse }
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)

        struct CheckResponse: Decodable { let status: String }
        let result = try decode(CheckResponse.self, from: data)
        guard result.status.uppercased() == "OK" else { throw CCZUError.captchaInvalid }
        return challenge.token
    }

    private static func decodedCaptchaImage(_ value: String?) -> Data {
        guard let value, !value.isEmpty else { return Data() }
        let encoded = value.split(separator: ",", maxSplits: 1).last.map(String.init) ?? value
        return Data(base64Encoded: encoded) ?? Data()
    }

    public func searchSeats(roomId: Int, date: String, begin: Int, end: Int, batch: Int = 999, page: Int = 1) async throws -> [LibrarySeat] {
        let url = try authenticatedURL(
            path: "\(CCZUConstants.LibrarySeat.searchSeatsPath)/\(date)/\(begin)/\(end)",
            query: [
                "date": date, "roomId": String(roomId), "begin": String(begin),
                "end": String(end), "batch": String(batch), "page": String(page)
            ]
        )
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        // searchSeats 返回体只有 {"data":{"seats":{...}}}，没有 status/code/message 外层字段，
        // 不能用 LibraryAPIResponse（它强制解码 status）。这里用宽松 envelope 只取 data。
        struct Envelope: Decodable {
            let data: SeatSearchData?
        }
        let seatsData = try decode(Envelope.self, from: data).data
        let seats = seatsData.map { Array($0.seats.values) } ?? []
        // 服务端返回的是字典，直接取 values 顺序是随机的（Hash 顺序），
        // 按座位号自然数排序展示：2 < 10 < 100，相同座位号再按 id 稳定排列。
        return seats.sorted { lhs, rhs in
            let result = lhs.name.compare(rhs.name, options: [.numeric])
            return result == .orderedSame ? lhs.id < rhs.id : result == .orderedAscending
        }
    }

    /// 获取「我的预约」记录（含进行中与历史记录）。
    ///
    /// 座位系统网页端「我的预约」实际请求的是预约历史接口
    /// `GET /rest/v2/history/{page}/{pageSize}?page=&pageSize=&token=`，
    /// 返回 `{"status":"success","data":{"count":17,"reservations":[...]}}`。
    public func getReservations(pageSize: Int = 50) async throws -> [LibraryReservation] {
        struct ReservationHistoryPage: Decodable, Sendable {
            let count: Int?
            let reservations: [LibraryReservation]?
        }

        let pageSize = max(1, pageSize)
        var collected: [LibraryReservation] = []
        var page = 1
        while page <= 20 {
            let url = try authenticatedURL(
                path: "\(CCZUConstants.LibrarySeat.historyPath)/\(page)/\(pageSize)",
                query: ["page": String(page), "pageSize": String(pageSize)]
            )
            let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
            try validate(response)
            let history = try decode(LibraryAPIResponse<ReservationHistoryPage?>.self, from: data).data
            let items = history?.reservations ?? []
            collected.append(contentsOf: items)
            let total = history?.count ?? collected.count
            // 已取完或本页不足一页（或无数据）时结束翻页。
            if items.isEmpty || items.count < pageSize || collected.count >= total {
                break
            }
            page += 1
        }
        return collected
    }

    @discardableResult
    public func reserveSeat(
        seatId: Int,
        date: String,
        startTime: Int,
        endTime: Int,
        authId: String
    ) async throws -> LibraryReservation {
        let currentUser = try await getUser()
        let url = try authenticatedURL(path: CCZUConstants.LibrarySeat.freeBookPath, includeToken: false)
        let fields = [
            "startTime": String(startTime),
            "endTime": String(endTime),
            "seat": String(seatId),
            "date": date,
            "token": try seatToken(),
            "userId": String(currentUser.id),
            "username": currentUser.username,
            "authid": authId
        ]
        let (data, response) = try await client.postMultipart(
            url: url,
            headers: signedHeaders(baseHeaders(for: url), url: url),
            fields: fields
        )
        try validate(response)
        return try decode(LibraryAPIResponse<LibraryReservation>.self, from: data).data
    }

    public func cancelReservation(id: Int) async throws -> LibraryCancelResult {
        let url = try authenticatedURL(
            path: "\(CCZUConstants.LibrarySeat.cancelPath)/\(id)",
            query: ["id": String(id)]
        )
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        return try decode(LibraryAPIResponse<LibraryCancelResult>.self, from: data).data
    }

    private func getUser() async throws -> LibraryUser {
        let url = try authenticatedURL(path: CCZUConstants.LibrarySeat.userPath)
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        let value = try decode(LibraryAPIResponse<LibraryUser>.self, from: data).data
        user = value
        return value
    }

    private struct LibraryToken: Decodable, Sendable { let token: String }
    private struct SeatSearchData: Decodable, Sendable { let seats: [String: LibrarySeat] }
    private struct SeatTimesData: Decodable, Sendable {
        let startTimes: [LibrarySeatTime]?
        let endTimes: [LibrarySeatTime]?

        var startTimesValue: [LibrarySeatTime] { startTimes ?? [] }
        var endTimesValue: [LibrarySeatTime] { endTimes ?? [] }
    }
    private struct LibraryFilters: Decodable, Sendable {
        let buildings: [LibraryBuilding]
        let rooms: [LibraryRoom]
    }

    private func getFilters() async throws -> LibraryFilters {
        let url = try authenticatedURL(path: CCZUConstants.LibrarySeat.filtersPath)
        let (data, response) = try await client.get(url: url, headers: signedHeaders(baseHeaders(for: url), url: url))
        try validate(response)
        return try decode(LibraryAPIResponse<LibraryFilters>.self, from: data).data
    }

    private func obtainCASToken() async throws -> String {
        // 先访问座位系统 CAS 入口，让服务端在会话中记录 redirectUrl；
        // 否则 CAS 完成后只会落到中间页，URL 上没有 token。
        var entryComponents = URLComponents(string: CCZUConstants.LibrarySeat.casEntry)!
        entryComponents.queryItems = [URLQueryItem(name: "redirectUrl", value: CCZUConstants.LibrarySeat.vueService)]
        guard let entryURL = entryComponents.url else { throw CCZUError.loginFailed("无法构造座位系统认证入口") }
        _ = try await client.get(url: entryURL)

        // 关键：即使 CAS 仍有有效 TGT，也必须用 renew=true 强制展示登录表单，
        // 否则 CAS 会直接 302 到 service 并签发旧账号的 ticket，
        // 输入的新账号密码根本不会提交（抓包里就没有任何 POST /sso/login）。
        guard var loginComponents = URLComponents(string: "http://sso.cczu.edu.cn/sso/login") else {
            throw CCZUError.loginFailed("无法构造统一认证登录地址")
        }
        loginComponents.queryItems = [
            URLQueryItem(name: "service", value: CCZUConstants.LibrarySeat.ssoService),
            URLQueryItem(name: "renew", value: "true")
        ]
        guard let loginURL = loginComponents.url else { throw CCZUError.loginFailed("无法构造统一认证登录地址") }

        let (pageData, _) = try await client.get(url: loginURL)
        guard let html = String(data: pageData, encoding: .utf8) else { throw CCZUError.invalidResponse }
        let form = hiddenValues(from: html)
        guard let loginTicket = form["lt"], !loginTicket.isEmpty,
              let execution = form["execution"], !execution.isEmpty else {
            throw CCZUError.loginFailed("统一认证页面缺少 lt 或 execution 参数")
        }

        let fields: [(String, String)] = [
            ("username", client.account.username),
            ("password", Data(client.account.password.utf8).base64EncodedString()),
            ("lt", loginTicket),
            ("execution", execution),
            ("_eventId", "submit")
        ]
        let (_, response) = try await client.postForm(url: loginURL, fields: fields)
        if let token = tokenFromURL(response.url) { return token }
        if let location = response.value(forHTTPHeaderField: "Location"), let url = URL(string: location), let token = tokenFromURL(url) {
            return token
        }
        throw CCZUError.invalidCredentials
    }

    private func tokenFromURL(_ url: URL?) -> String? {
        guard let fragment = url?.fragment, let question = fragment.firstIndex(of: "?") else { return nil }
        let query = String(fragment[fragment.index(after: question)...])
        return URLComponents(string: "https://seat.invalid/?\(query)")?.queryItems?.first(where: { $0.name == "token" })?.value
    }

    private func hiddenValues(from html: String) -> [String: String] {
        let inputPattern = #"<input\b[^>]*>"#
        let attributePattern = #"([A-Za-z_:][A-Za-z0-9_:.-]*)\s*=\s*(?:[\"']([^\"']*)[\"']|([^\s>]+))"#
        guard let inputRegex = try? NSRegularExpression(pattern: inputPattern, options: .caseInsensitive),
              let attributeRegex = try? NSRegularExpression(pattern: attributePattern, options: .caseInsensitive) else {
            return [:]
        }

        var result: [String: String] = [:]
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for inputMatch in inputRegex.matches(in: html, range: range) {
            let input = (html as NSString).substring(with: inputMatch.range)
            let inputRange = NSRange(input.startIndex..<input.endIndex, in: input)
            var attributes: [String: String] = [:]

            for attributeMatch in attributeRegex.matches(in: input, range: inputRange) {
                let nsInput = input as NSString
                let name = nsInput.substring(with: attributeMatch.range(at: 1)).lowercased()
                let quotedValue = attributeMatch.range(at: 2)
                let unquotedValue = attributeMatch.range(at: 3)
                let valueRange = quotedValue.location != NSNotFound ? quotedValue : unquotedValue
                attributes[name] = valueRange.location == NSNotFound ? "" : nsInput.substring(with: valueRange)
            }

            guard let name = attributes["name"], !name.isEmpty,
                  let value = attributes["value"] else { continue }
            if attributes["type"]?.lowercased() == "hidden" || name == "lt" || name == "execution" || name == "pages" {
                result[name] = value
            }
        }
        return result
    }

    private func seatToken() throws -> String {
        guard let token else { throw CCZUError.notLoggedIn }
        return token
    }

    private func authenticatedURL(path: String, query: [String: String] = [:], includeToken: Bool = true) throws -> URL {
        var query = query
        if includeToken { query["token"] = try seatToken() }
        return try makeURL(path: path, query: query)
    }

    private func makeURL(path: String, query: [String: String] = [:]) throws -> URL {
        guard var components = URLComponents(url: CCZUConstants.LibrarySeat.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw CCZUError.invalidResponse
        }
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw CCZUError.invalidResponse }
        return url
    }

    private func baseHeaders(for url: URL) -> [String: String] {
        var headers = CCZUConstants.defaultHeaders
        headers["Accept"] = "*/*"
        headers["Referer"] = CCZUConstants.LibrarySeat.referer
        headers["Origin"] = CCZUConstants.LibrarySeat.baseURL.absoluteString
        headers["loginType"] = CCZUConstants.LibrarySeat.loginType
        return headers
    }

    private func signedHeaders(_ headers: [String: String], url: URL) throws -> [String: String] {
        var result = headers
        let requestID = UUID().uuidString
        let requestDate = String(Int(Date().timeIntervalSince1970 * 1000))
        result["X-request-id"] = requestID
        result["X-request-date"] = requestDate
        if let requestSigner {
            result["X-hmac-request-key"] = try requestSigner(url, requestID, requestDate)
        }
        return result
    }

    private func validate(_ response: HTTPURLResponse) throws {
        guard (200..<300).contains(response.statusCode) else { throw CCZUError.networkError(NSError(domain: "HTTP", code: response.statusCode)) }
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw CCZUError.decodingError(error) }
    }
}
