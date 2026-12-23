import Foundation
import XCTest
@testable import CCZUKit

private final class CardBalanceMockProtocol: URLProtocol, @unchecked Sendable {
    struct MockResponse {
        let body: String
        let url: URL?
        let statusCode: Int
        let headers: [String: String]

        init(
            body: String,
            url: URL? = nil,
            statusCode: Int = 200,
            headers: [String: String] = ["Content-Type": "application/json;charset=UTF-8"]
        ) {
            self.body = body
            self.url = url
            self.statusCode = statusCode
            self.headers = headers
        }
    }

    struct Snapshot {
        let requests: [URLRequest]
        let bodies: [String?]
    }

    static var handler: ((URLRequest, String?) -> MockResponse)?
    static var requests: [URLRequest] = []
    static var bodies: [String?] = []
    static let lock = NSLock()

    static func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(requests: requests, bodies: bodies)
    }

    static func reset(handler: @escaping (URLRequest, String?) -> MockResponse) {
        lock.lock()
        requests = []
        bodies = []
        Self.handler = handler
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var bodyString: String?
        if let data = request.httpBody {
            bodyString = String(data: data, encoding: .utf8)
        } else if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(buffer, maxLength: 4096)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
            buffer.deallocate()
            stream.close()
            bodyString = String(data: data, encoding: .utf8)
        }

        Self.lock.lock()
        Self.requests.append(request)
        Self.bodies.append(bodyString)
        let handler = Self.handler
        Self.lock.unlock()

        let mock = handler?(request, bodyString) ?? MockResponse(body: "")
        let response = HTTPURLResponse(
            url: mock.url ?? request.url!,
            statusCode: mock.statusCode,
            httpVersion: nil,
            headerFields: mock.headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(mock.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@available(macOS 10.15, iOS 13.0, watchOS 6.0, tvOS 13.0, *)
final class WebVPNCardBalanceTests: XCTestCase {

    private let casToLoginURLString = "https://zmvpn.cczu.edu.cn/http/webvpnb4628df0d7b77a6d0f08dfc00aa8d59c2c964ac696c57b03b13c3b6f0ee2cb8c/pc/casToLogin.html?token=cas_userCache:11111111-2222-3333-4444-555555555555&zh=2300000002&url=/pc/index.html"

    private func fixture(_ name: String, extension ext: String = "json") throws -> String {
        guard let url = Bundle.module.url(
            forResource: name, withExtension: ext, subdirectory: "Fixtures"
        ) else {
            XCTFail("缺少测试固件 \(name).\(ext)")
            throw XCTSkip("缺少测试固件")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func makeClient() async -> DefaultHTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CardBalanceMockProtocol.self]
        let client = DefaultHTTPClient(
            account: Account(username: "2300000002", password: "password"),
            configuration: configuration
        )
        await client.properties.set(
            "SSOLoginConnectType",
            value: .string(SSOLoginConnectType.webvpn.rawValue)
        )
        return client
    }

    // MARK: - 解析

    func testParseCardBalanceFromRealResponse() throws {
        let json = try fixture("ywtb_syykt_response")
        let card = try WebVPNCardBalanceParser.parseCardBalance(fromJSON: json)

        XCTAssertEqual(card.balance, 88.5)
        XCTAssertEqual(card.monthlyConsumption, 23.1)
        XCTAssertEqual(card.totalAssets, 88.5)
        XCTAssertEqual(card.detailURL, "http://ywtb.cczu.edu.cn/pc/ykt/ykt.html")
    }

    func testParseYWTBTokenFromCasToLoginURL() throws {
        let url = try XCTUnwrap(URL(string: casToLoginURLString))
        XCTAssertEqual(
            WebVPNCardBalanceParser.parseYWTBToken(from: url),
            "cas_userCache:11111111-2222-3333-4444-555555555555"
        )
        XCTAssertEqual(WebVPNCardBalanceParser.parseYWTBLoginName(from: url), "2300000002")
    }

    func testParseYWTBTokenFromHTMLFallback() {
        let html = #"<a href="casToLogin.html?token=cas_userCache:abc-123&zh=2300000002&url=/pc/index.html">"#
        XCTAssertEqual(
            WebVPNCardBalanceParser.parseYWTBToken(fromHTML: html),
            "cas_userCache:abc-123"
        )
    }

    func testParseInvalidCodeThrowsInvalidToken() throws {
        let json = #"{"msg":"token已失效","code":"401","data":null}"#
        XCTAssertThrowsError(try WebVPNCardBalanceParser.parseCardBalance(fromJSON: json)) { error in
            XCTAssertEqual(
                error as? WebVPNCardBalanceParser.ParseError,
                .invalidToken("token已失效")
            )
        }
    }

    // MARK: - 接口调用

    func testGetCardBalanceWithCachedTokenEndToEnd() async throws {
        let client = await makeClient()
        let token = "cas_userCache:11111111-2222-3333-4444-555555555555"
        await client.properties.set(
            CCZUConstants.SSO.ywtbTokenPropertyKey,
            value: .string(token)
        )
        let fixtureJSON = try fixture("ywtb_syykt_response")
        CardBalanceMockProtocol.reset { _, _ in
            CardBalanceMockProtocol.MockResponse(body: fixtureJSON)
        }

        let message = try await client.getWebVPNCardBalance()

        XCTAssertEqual(message.status, 0)
        XCTAssertEqual(message.message.count, 1)
        let card = try XCTUnwrap(message.message.first)
        XCTAssertEqual(card.balance, 88.5)
        XCTAssertEqual(card.monthlyConsumption, 23.1)
        XCTAssertEqual(card.totalAssets, 88.5)

        let snapshot = CardBalanceMockProtocol.snapshot()
        XCTAssertEqual(snapshot.requests.count, 1)
        let request = try XCTUnwrap(snapshot.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "token"), token)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Requested-With"), "XMLHttpRequest")
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "zmvpn.cczu.edu.cn")
        XCTAssertTrue(url.path.hasSuffix("/ydmh/common/post/syykt"))
        XCTAssertEqual(url.query, "enlink-vpn")
    }

    func testGetCardBalanceAcquiresTokenFromCasToLogin() async throws {
        let client = await makeClient()
        let fixtureJSON = try fixture("ywtb_syykt_response")
        let casURL = try XCTUnwrap(URL(string: casToLoginURLString))

        CardBalanceMockProtocol.reset { request, _ in
            if request.url?.path.hasSuffix("/pc/toIndex.html") == true {
                return CardBalanceMockProtocol.MockResponse(
                    body: "<html><title>登录中...</title></html>",
                    url: casURL,
                    headers: ["Content-Type": "text/html; charset=utf-8"]
                )
            }
            return CardBalanceMockProtocol.MockResponse(body: fixtureJSON)
        }

        let message = try await client.getWebVPNCardBalance()
        XCTAssertEqual(message.message.first?.balance, 88.5)

        let snapshot = CardBalanceMockProtocol.snapshot()
        XCTAssertEqual(snapshot.requests.count, 2)
        XCTAssertTrue(snapshot.requests[0].url?.path.hasSuffix("/pc/toIndex.html") ?? false)
        XCTAssertEqual(
            snapshot.requests[1].value(forHTTPHeaderField: "token"),
            "cas_userCache:11111111-2222-3333-4444-555555555555"
        )
        let storedToken = await client.properties.get(CCZUConstants.SSO.ywtbTokenPropertyKey)?.stringValue
        XCTAssertEqual(storedToken, "cas_userCache:11111111-2222-3333-4444-555555555555")
        let storedName = await client.properties.get("YWTBLoginName")?.stringValue
        XCTAssertEqual(storedName, "2300000002")
    }

    func testGetCardBalanceRetriesAfterInvalidToken() async throws {
        let client = await makeClient()
        await client.properties.set(
            CCZUConstants.SSO.ywtbTokenPropertyKey,
            value: .string("cas_userCache:expired")
        )
        let fixtureJSON = try fixture("ywtb_syykt_response")
        let casURL = try XCTUnwrap(URL(string: casToLoginURLString))

        CardBalanceMockProtocol.reset { request, _ in
            if request.url?.path.hasSuffix("/pc/toIndex.html") == true {
                return CardBalanceMockProtocol.MockResponse(
                    body: "<html></html>",
                    url: casURL,
                    headers: ["Content-Type": "text/html; charset=utf-8"]
                )
            }
            if request.value(forHTTPHeaderField: "token") == "cas_userCache:expired" {
                return CardBalanceMockProtocol.MockResponse(
                    body: #"{"msg":"token已失效","code":"401","data":null}"#
                )
            }
            return CardBalanceMockProtocol.MockResponse(body: fixtureJSON)
        }
        let message = try await client.getWebVPNCardBalance()
        XCTAssertEqual(message.message.first?.monthlyConsumption, 23.1)

        let snapshot = CardBalanceMockProtocol.snapshot()
        XCTAssertEqual(snapshot.requests.count, 3)
        XCTAssertEqual(snapshot.requests[0].value(forHTTPHeaderField: "token"), "cas_userCache:expired")
        XCTAssertTrue(snapshot.requests[1].url?.path.hasSuffix("/pc/toIndex.html") ?? false)
        XCTAssertEqual(
            snapshot.requests[2].value(forHTTPHeaderField: "token"),
            "cas_userCache:11111111-2222-3333-4444-555555555555"
        )
    }

    func testGetCardBalanceThrowsWhenTokenStillInvalid() async throws {
        let client = await makeClient()
        await client.properties.set(
            CCZUConstants.SSO.ywtbTokenPropertyKey,
            value: .string("cas_userCache:expired")
        )
        let casURL = try XCTUnwrap(URL(string: casToLoginURLString))
        CardBalanceMockProtocol.reset { request, _ in
            if request.url?.path.hasSuffix("/pc/toIndex.html") == true {
                return CardBalanceMockProtocol.MockResponse(
                    body: "<html></html>",
                    url: casURL,
                    headers: ["Content-Type": "text/html; charset=utf-8"]
                )
            }
            return CardBalanceMockProtocol.MockResponse(
                body: #"{"msg":"查询失败","code":"500","data":null}"#
            )
        }

        do {
            _ = try await client.getWebVPNCardBalance()
            XCTFail("应当抛出错误")
        } catch let error as CCZUError {
            guard case .ssoLoginFailed(let message) = error else {
                XCTFail("错误类型不符: \(error)")
                return
            }
            XCTAssertEqual(message, "查询失败")
        }
        let snapshot = CardBalanceMockProtocol.snapshot()
        XCTAssertEqual(snapshot.requests.count, 3)
    }
}
