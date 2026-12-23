import XCTest
@testable import CCZUKit

private final class CampusCardMockProtocol: URLProtocol, @unchecked Sendable {
    static var requestHandler: ((URLRequest) -> (Int, String))?

    static func bodyData(for request: URLRequest) -> Data? {
      if let httpBody = request.httpBody { return httpBody }
      guard let stream = request.httpBodyStream else { return nil }
      stream.open()
      defer { stream.close() }
      var data = Data()
      var buffer = [UInt8](repeating: 0, count: 1024)
      while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        data.append(buffer, count: count)
      }
      return data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let (status, body) = Self.requestHandler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
final class CampusCardTests: XCTestCase {
  func testLoginUsesKeyboardPasswordAndFallsBackWithUUID() async throws {
    let keyboard = #"{"code":200,"data":{"uuid":"keyboard-id","numberKeyboard":"9876543210","lowerLetterKeyboard":"zyxwvutsrqponmlkjihgfedcba","upperLetterKeyboard":"ZYXWVUTSRQPONMLKJIHGFEDCBA","numberKeyboardImage":[]}}"#
    var tokenRequestBodies: [[String: String]] = []
    var tokenRequestHeaders: [String: String] = [:]
    var allRequestHeaders: [[String: String]] = []
    CampusCardMockProtocol.requestHandler = { request in
      allRequestHeaders.append(Dictionary(uniqueKeysWithValues: (request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) }))
      switch request.url?.path {
      case "/plat/login", "/plat/shouyeUser":
        return (200, "<html><body>ok</body></html>")
      case "/berserker-secure/keyboard":
        return (200, keyboard)
      case "/berserker-auth/oauth/token":
        let body = CampusCardMockProtocol.bodyData(for: request) ?? Data()
        let form = String(decoding: body, as: UTF8.self)
        let fields = URLComponents(string: "https://local.invalid/?\(form)")?.queryItems ?? []
        tokenRequestBodies.append(Dictionary(fields.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first }))
        tokenRequestHeaders = Dictionary(uniqueKeysWithValues: (request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) })
        if tokenRequestBodies.count == 1 {
          return (400, #"{"code":8017,"message":"密码格式错误"}"#)
        }
        return (200, #"{"access_token":"campus-token","token_type":"bearer"}"#)
      case "/berserker-base/user":
        return (200, #"{"code":200,"success":true,"data":{"id":7,"account":"student","name":"Student","sno":"student"},"msg":"操作成功"}"#)
      default:
        return (404, #"{}"#)
      }
    }
    defer { CampusCardMockProtocol.requestHandler = nil }

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [CampusCardMockProtocol.self]
    let client = DefaultHTTPClient(
      account: Account(username: "student", password: "password"),
      configuration: configuration
    )
    let app = CampusCardApplication(client: client)
    let user = try await app.login(password: "Az9")

    XCTAssertEqual(user.account, "student")
    XCTAssertEqual(tokenRequestBodies.count, 2)
    XCTAssertEqual(tokenRequestBodies.first?["password"], "Pg0$1$keyboard-id")
    XCTAssertEqual(tokenRequestBodies.last?["password"], "Az9$1$keyboard-id")
    XCTAssertEqual(tokenRequestBodies.last?["username"], "student")
    XCTAssertEqual(tokenRequestBodies.last?["grant_type"], "password")
    XCTAssertEqual(tokenRequestHeaders["authorization"], CCZUConstants.CampusCard.oauthBasicAuthorization)
    XCTAssertEqual(tokenRequestHeaders["synjones-agent"], "h5")
    XCTAssertEqual(tokenRequestHeaders["user-agent"], CCZUConstants.CampusCard.userAgent)
    XCTAssertEqual(tokenRequestHeaders["sec-fetch-site"], "same-origin")
    XCTAssertEqual(tokenRequestHeaders["sec-gpc"], "1")
    XCTAssertEqual(tokenRequestHeaders["referer"], CCZUConstants.CampusCard.loginReferer)
    XCTAssertTrue(allRequestHeaders.allSatisfy { $0["user-agent"] == CCZUConstants.CampusCard.userAgent })
    XCTAssertEqual(allRequestHeaders.count, 6)
  }

  func testWAFBlockThrowsLoginFailed() async throws {
    CampusCardMockProtocol.requestHandler = { request in
      if request.url?.path == "/plat/login" {
        return (403, "<html><title id=\"slg-title\"></title>Protected By 雷池 WAF</html>")
      }
      return (200, "{}")
    }
    defer { CampusCardMockProtocol.requestHandler = nil }
    let client = DefaultHTTPClient(account: .default, configuration: {
      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = [CampusCardMockProtocol.self]
      return config
    }())
    let app = CampusCardApplication(client: client)
    do {
      _ = try await app.login(password: "Az9")
      XCTFail("Expected WAF login failure")
    } catch CCZUError.loginFailed(let reason) {
      XCTAssertTrue(reason.contains("WAF"))
    }
  }

    func testDecodesWaterCardBalance() throws {
        let data = Data("""
        {
          "code": 200,
          "success": true,
          "data": {
            "retcode": "0",
            "card": [{
              "account": "123456",
              "name": "Test User",
              "db_balance": 360,
              "acc_status": 0,
              "cardtype": "正式卡",
              "sno": "2400000000"
            }]
          },
          "msg": "操作成功"
        }
        """.utf8)

        let response = try JSONDecoder().decode(CampusCardBalanceResponse.self, from: data)
        XCTAssertTrue(response.success)
        XCTAssertEqual(response.cards.first?.account, "123456")
        XCTAssertEqual(response.cards.first?.balance, 360)
        XCTAssertEqual(response.cards.first?.studentNumber, "2400000000")
    }

    func testDecodesElectricityOptionsAndResult() throws {
        let optionsData = Data("""
        {
          "msg": "success",
          "code": 200,
          "map": {
            "total": [{"code": "xiaoqu_id", "level": 1, "name": "校区"}],
            "data": [{"name": "西太湖校区", "value": "23&西太湖校区"}]
          }
        }
        """.utf8)
        let options = try JSONDecoder().decode(CampusFeeOptionsResponse.self, from: optionsData)
        XCTAssertEqual(options.map.data.first?.name, "西太湖校区")
        XCTAssertEqual(options.map.data.first?.value, "23&西太湖校区")

        let resultData = Data("""
        {
          "msg": "success",
          "code": 200,
          "map": {
            "showData": {"剩余电量": "331.95"},
            "data": {
              "room_id": "10121001&1001",
              "allAmp": "331.95",
              "xiaoqu_id": "1&西太湖校区",
              "loudong_id": "12&12栋"
            }
          },
          "surplusCharge": null
        }
        """.utf8)
        let result = try JSONDecoder().decode(CampusElectricityResult.self, from: resultData)
        XCTAssertEqual(result.remainingElectricity, "331.95")
        XCTAssertEqual(result.roomID, "10121001&1001")
    }

    func testDecodesDynamicKeyboardImages() throws {
        let data = Data("""
        {
          "code": 200,
          "data": {
            "uuid": "keyboard-id",
            "numberKeyboard": "9876543210",
            "lowerLetterKeyboard": "zyxwvutsrqponmlkjihgfedcba",
            "upperLetterKeyboard": "ZYXWVUTSRQPONMLKJIHGFEDCBA",
            "numberKeyboardImage": ["AQID"],
            "lowerLetterKeyboardImage": [],
            "upperLetterKeyboardImage": []
          }
        }
        """.utf8)
        let response = try JSONDecoder().decode(CampusCardKeyboardResponse.self, from: data)
        let keyboard = response.data
        XCTAssertEqual(keyboard.numberKeyboard, "9876543210")
        XCTAssertEqual(keyboard.numberKeyboardImage, [Data([1, 2, 3])])
        XCTAssertEqual(try keyboard.encrypt(password: "Az9"), "Pg0$1$keyboard-id")
    }

    func testCookieAuthenticationDoesNotManuallyInjectCookieOrOAuthHeaders() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        let cookieStorage = configuration.httpCookieStorage!
        let cookie = HTTPCookie(properties: [
            .domain: "yktwx.cczu.edu.cn",
            .path: "/",
            .name: "session",
            .value: "test-session",
            .secure: "TRUE"
        ])!
        cookieStorage.setCookie(cookie)

        configuration.protocolClasses = [CampusCardMockProtocol.self]
        var capturedRequest: URLRequest?
        CampusCardMockProtocol.requestHandler = { request in
            capturedRequest = request
            return (200, #"{"msg":"success","code":200,"map":{"data":[]}}"#)
        }
        defer { CampusCardMockProtocol.requestHandler = nil }

        let client = DefaultHTTPClient(account: .default, configuration: configuration)
        let app = CampusCardApplication(client: client, authenticationMode: .webSessionCookies)
        _ = try await app.getFeeOptions(feeItemID: 429, level: 0)

        XCTAssertNil(capturedRequest?.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(capturedRequest?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(capturedRequest?.value(forHTTPHeaderField: "synjones-auth"))
    }

    func testYKTWXSessionForcesTLS12AndSharesCookieStorage() {
        let client = DefaultHTTPClient(username: "u", password: "p")
        let yktwxURL = CCZUConstants.CampusCard.baseURL
            .appendingPathComponent(CCZUConstants.CampusCard.shouyeUserPath)

        let yktwxSession = client.session(for: yktwxURL)
        XCTAssertTrue(yktwxSession.configuration.tlsMaximumSupportedProtocolVersion == .TLSv12)
        XCTAssertTrue(yktwxSession.configuration.httpCookieStorage === client.cookieStorage)
        XCTAssertTrue(client.session(for: CCZUConstants.Jwqywx.gradesURL) !== yktwxSession)
        XCTAssertFalse(client.session(for: CCZUConstants.Jwqywx.gradesURL).configuration.tlsMaximumSupportedProtocolVersion == .TLSv12)
    }
}
