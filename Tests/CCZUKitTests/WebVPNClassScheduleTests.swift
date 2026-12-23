import Foundation
import XCTest
@testable import CCZUKit

private final class ScheduleMockProtocol: URLProtocol, @unchecked Sendable {
    static var getBody: String = ""
    static var postBody: String = ""
    static var requests: [URLRequest] = []
    static var bodies: [String?] = []
    static let lock = NSLock()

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
        let isPost = request.httpMethod == "POST"
        Self.lock.unlock()
        let body = isPost ? Self.postBody : Self.getBody
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": isPost ? "text/plain; charset=utf-8" : "text/html; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@available(macOS 10.15, iOS 13.0, watchOS 6.0, tvOS 13.0, *)
final class WebVPNClassScheduleTests: XCTestCase {

    private func fixture(_ name: String, extension ext: String = "txt") throws -> String {
        guard let url = Bundle.module.url(
            forResource: name, withExtension: ext, subdirectory: "Fixtures"
        ) else {
            XCTFail("缺少测试固件 \(name).\(ext)")
            throw XCTSkip("缺少测试固件")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - GET 页面解析

    func testParseFormStateFromRealGETPage() throws {
        let html = try fixture("cx_kb_xsgrkb_get", extension: "html")
        let state = WebVPNClassScheduleParser.parseFormState(from: html)

        XCTAssertFalse(state.viewState.isEmpty)
        XCTAssertEqual(state.viewStateGenerator, "A15E92FB")
        XCTAssertEqual(state.formAction, "./cx_kb_xsgrkb.aspx")
        XCTAssertEqual(state.selectedTerm, "26-27-1")
        XCTAssertEqual(state.className, "计算机231")
        XCTAssertEqual(state.studentName, "李思雨")
        XCTAssertEqual(state.termOptions.count, 61)
        XCTAssertEqual(state.termOptions.first, "26-27-1")
        XCTAssertTrue(state.termOptions.contains("25-26-2"))
        XCTAssertEqual(state.hiddenFields["__VIEWSTATEENCRYPTED"], "")
        XCTAssertEqual(state.hiddenFields["__SCROLLPOSITIONX"], "0")
    }

    func testParseSelectedCoursesFromRealGETPage() throws {
        let html = try fixture("cx_kb_xsgrkb_get", extension: "html")
        let courses = WebVPNClassScheduleParser.parseSelectedCourses(from: html)

        XCTAssertEqual(courses.count, 13)
        let first = try XCTUnwrap(courses.first)
        XCTAssertEqual(first.courseCode, "4A151063")
        XCTAssertEqual(first.courseName, "问题求解与程序设计(上)")
        XCTAssertEqual(first.courseModule, "")
        XCTAssertEqual(first.category, "B1")
        XCTAssertEqual(first.credits, 3)
        XCTAssertTrue(first.teacher.contains("张伟"))
        XCTAssertEqual(first.selectionCategory, "辅导重修")
        XCTAssertEqual(first.className, "计算机231")
        XCTAssertEqual(first.planRowIndex, 0)

        let last = try XCTUnwrap(courses.last)
        XCTAssertEqual(last.courseCode, "53012101")
        XCTAssertEqual(last.courseName, "高等数学(一)(下)")
        XCTAssertEqual(last.selectionCategory, "跟班重修")
        XCTAssertEqual(last.className, "西太湖重修班")
        XCTAssertEqual(last.planRowIndex, 12)
    }

    func testParseWeekMatrixFromRealGETPage() throws {
        let html = try fixture("cx_kb_xsgrkb_get", extension: "html")
        let matrix = WebVPNClassScheduleParser.parseWeekMatrix(from: html)

        XCTAssertEqual(matrix.count, 12)
        XCTAssertTrue(matrix.allSatisfy { $0.count == 7 })
        // 第 2 节星期六
        XCTAssertEqual(matrix[1][5], "高等数学(一)(下) X立德楼1阶  4-15/")
        // 第 3 节星期五
        XCTAssertEqual(matrix[2][4], "形势与政策(7) X立德楼8阶  7-8,/")
        // 第 6 节星期四
        XCTAssertEqual(matrix[5][3], "石化智能信息系统工程 X立德楼1阶  1-10/")
        // 第 10 节星期四
        XCTAssertEqual(matrix[9][3], "中外经典音乐剧鉴赏 X立德楼1阶   4-13/")
        // 空白格
        XCTAssertEqual(matrix[0][0], "")
    }

    func testParseWeekCellsFromRealGETPage() throws {
        let html = try fixture("cx_kb_xsgrkb_get", extension: "html")
        let cells = WebVPNClassScheduleParser.parseWeekCells(from: html)

        XCTAssertEqual(cells.count, 11)
        let politics = try XCTUnwrap(cells.first { $0.name == "形势与政策(7)" })
        XCTAssertEqual(politics.location, "X立德楼8阶")
        XCTAssertEqual(politics.weeks, [7, 8])
        XCTAssertEqual(politics.dayOfWeek, 5)
        XCTAssertEqual(politics.timeSlot, 3)
        XCTAssertEqual(politics.raw, "形势与政策(7) X立德楼8阶  7-8,/")

        let math = try XCTUnwrap(cells.first { $0.name == "高等数学(一)(下)" })
        XCTAssertEqual(math.location, "X立德楼1阶")
        XCTAssertEqual(math.weeks, Array(4...15))
        XCTAssertEqual(math.dayOfWeek, 6)
        XCTAssertEqual(math.timeSlot, 2)

        let music = try XCTUnwrap(cells.first { $0.name == "中外经典音乐剧鉴赏" })
        XCTAssertEqual(music.weeks, Array(4...13))
        XCTAssertEqual(music.dayOfWeek, 4)
        XCTAssertEqual(music.timeSlot, 10)

        // 与 ParsedCourse 模型对接
        let parsed = cells.map { $0.toParsedCourse() }
        XCTAssertEqual(parsed.count, 11)
        XCTAssertEqual(parsed.first?.dayOfWeek, 6)
        XCTAssertEqual(parsed.first?.timeSlot, 2)
    }

    // MARK: - Delta 响应解析

    func testParseDeltaFromRealPOSTResponse() throws {
        let body = try fixture("cx_kb_xsgrkb_post_delta")
        let delta = WebVPNClassScheduleParser.parseDelta(body)

        XCTAssertEqual(delta.panels.count, 5)
        XCTAssertEqual(delta.formAction, "./cx_kb_xsgrkb.aspx")
        XCTAssertEqual(delta.pageTitle, "教务管理信息系统")
        XCTAssertNil(delta.asyncPostBackError)
        XCTAssertEqual(delta.hiddenFields["__VIEWSTATEGENERATOR"], "A15E92FB")
        XCTAssertEqual(delta.hiddenFields["__SCROLLPOSITIONX"], "0")
        XCTAssertFalse(delta.hiddenFields["__VIEWSTATE"]?.isEmpty ?? true)
        XCTAssertNotNil(delta.panels["UpdatePanel1"])
        XCTAssertNotNil(delta.panels["UpdatePanel4"])
    }

    func testParseSelectedCoursesAndWeekCellsFromDeltaPanels() throws {
        let body = try fixture("cx_kb_xsgrkb_post_delta")
        let delta = WebVPNClassScheduleParser.parseDelta(body)

        let courses = WebVPNClassScheduleParser.parseSelectedCourses(
            from: try XCTUnwrap(delta.panels["UpdatePanel1"])
        )
        let cells = WebVPNClassScheduleParser.parseWeekCells(
            from: try XCTUnwrap(delta.panels["UpdatePanel4"])
        )
        let matrix = WebVPNClassScheduleParser.parseWeekMatrix(
            from: try XCTUnwrap(delta.panels["UpdatePanel4"])
        )

        XCTAssertEqual(courses.count, 13)
        XCTAssertEqual(courses[0].courseCode, "4A151063")
        XCTAssertEqual(cells.count, 11)
        XCTAssertEqual(matrix.count, 12)
    }

    func testParseEmptySemesterDelta() throws {
        let body = try fixture("cx_kb_xsgrkb_post_empty_delta")
        let delta = WebVPNClassScheduleParser.parseDelta(body)

        let courses = WebVPNClassScheduleParser.parseSelectedCourses(
            from: try XCTUnwrap(delta.panels["UpdatePanel1"])
        )
        let cells = WebVPNClassScheduleParser.parseWeekCells(
            from: try XCTUnwrap(delta.panels["UpdatePanel4"])
        )
        let matrix = WebVPNClassScheduleParser.parseWeekMatrix(
            from: try XCTUnwrap(delta.panels["UpdatePanel4"])
        )

        XCTAssertTrue(courses.isEmpty)
        XCTAssertTrue(cells.isEmpty)
        XCTAssertEqual(matrix.count, 12)
        XCTAssertTrue(matrix.allSatisfy { $0.allSatisfy { $0.isEmpty } })
    }

    // MARK: - 单元格与表单编码

    func testParseCellEntriesWithMultipleCoursesAndOddEvenWeeks() {
        let text = "工程经济学 W18阶 9-14,/计算方法 W15阶 单 7-8,11-14,/"
        let cells = WebVPNClassScheduleParser.parseCellEntries(text, dayOfWeek: 2, timeSlot: 5)

        XCTAssertEqual(cells.count, 2)
        XCTAssertEqual(cells[0].name, "工程经济学")
        XCTAssertEqual(cells[0].location, "W18阶")
        XCTAssertEqual(cells[0].weeks, [9, 10, 11, 12, 13, 14])

        XCTAssertEqual(cells[1].name, "计算方法")
        XCTAssertEqual(cells[1].location, "W15阶")
        XCTAssertEqual(cells[1].weeks, [7, 11, 13])
    }

    func testFormEncodingMatchesRealCapture() throws {
        let html = try fixture("cx_kb_xsgrkb_get", extension: "html")
        let state = WebVPNClassScheduleParser.parseFormState(from: html)
        let capturedRequest = try fixture("cx_kb_xsgrkb_post_request")

        let fields: [(String, String)] = [
            ("ScriptManager1", CCZUConstants.WebVPN.asyncPostTrigger),
            ("__EVENTTARGET", ""),
            ("__EVENTARGUMENT", ""),
            ("__VIEWSTATE", state.viewState),
            ("__VIEWSTATEGENERATOR", state.viewStateGenerator),
            ("__SCROLLPOSITIONX", "0"),
            ("__SCROLLPOSITIONY", "0"),
            ("__VIEWSTATEENCRYPTED", ""),
            ("DDxq", "26-27-1"),
            ("Txtbj", state.className),
            ("Txtxm", state.studentName),
            ("TextBox1", ""),
            ("__ASYNCPOST", "true"),
            ("Btcx", "查询")
        ]

        let encoded = String(data: WebVPNClassScheduleParser.encodeForm(fields), encoding: .utf8)
        XCTAssertEqual(encoded, capturedRequest.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func testURLConstruction() {
        let base = CCZUConstants.WebVPN.academicBaseURL
        let schedule = WebVPNClassScheduleParser.makeScheduleURL(baseURL: base)
        XCTAssertEqual(
            schedule.absoluteString,
            "https://zmvpn.cczu.edu.cn/http/webvpn21c60628fdeb03afee2f4aebb0f093c332533f7384128c8fa6659febd3bdb89b/web_jxrw/cx_kb_xsgrkb.aspx"
        )
        let query = WebVPNClassScheduleParser.makeQueryURL(scheduleURL: schedule, baseURL: base)
        XCTAssertEqual(query.absoluteString, schedule.absoluteString + "?enlink-vpn")

        let direct = CCZUConstants.WebVPN.academicDirectBaseURL
        let directSchedule = WebVPNClassScheduleParser.makeScheduleURL(baseURL: direct)
        XCTAssertEqual(directSchedule.absoluteString, "http://jxgl.cczu.edu.cn/web_jxrw/cx_kb_xsgrkb.aspx")
        XCTAssertEqual(
            WebVPNClassScheduleParser.makeQueryURL(scheduleURL: directSchedule, baseURL: direct).absoluteString,
            directSchedule.absoluteString
        )
    }

    func testDecodeEntities() {
        XCTAssertEqual(WebVPNClassScheduleParser.decodeEntities("&nbsp;高等数学&amp;实验&#39;A&#x42;"), " 高等数学&实验'AB")
    }

    // MARK: - 端到端服务流程

    func testFetchWebVPNClassScheduleEndToEnd() async throws {
        ScheduleMockProtocol.getBody = try fixture("cx_kb_xsgrkb_get", extension: "html")
        ScheduleMockProtocol.postBody = try fixture("cx_kb_xsgrkb_post_delta")
        ScheduleMockProtocol.lock.lock()
        ScheduleMockProtocol.requests = []
        ScheduleMockProtocol.bodies = []
        ScheduleMockProtocol.lock.unlock()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScheduleMockProtocol.self]
        let client = DefaultHTTPClient(
            account: Account(username: "2300000001", password: "password"),
            configuration: configuration
        )
        // 预设已登录状态，避免触发真实 SSO 登录
        await client.properties.set("SSOLoginConnectType", value: .string(SSOLoginConnectType.webvpn.rawValue))

        let result = try await client.fetchWebVPNClassSchedule()

        XCTAssertEqual(result.term, "26-27-1")
        XCTAssertEqual(result.className, "计算机231")
        XCTAssertEqual(result.studentName, "李思雨")
        XCTAssertEqual(result.availableTerms.count, 61)
        XCTAssertEqual(result.selectedCourses.count, 13)
        XCTAssertEqual(result.weekCells.count, 11)
        XCTAssertEqual(result.weekMatrix.count, 12)
        XCTAssertEqual(result.parsedCourses.count, 11)
        XCTAssertFalse(result.viewState.isEmpty)

        ScheduleMockProtocol.lock.lock()
        let requests = ScheduleMockProtocol.requests
        let bodies = ScheduleMockProtocol.bodies
        ScheduleMockProtocol.lock.unlock()
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].httpMethod, "GET")
        XCTAssertEqual(requests[1].httpMethod, "POST")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "X-MicrosoftAjax"), "Delta=true")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "X-Requested-With"), "XMLHttpRequest")
        let postBody = try XCTUnwrap(bodies[1])
        XCTAssertTrue(postBody.contains("ScriptManager1=UpdatePanel3%7CBtcx"))
        XCTAssertTrue(postBody.contains("__ASYNCPOST=true"))
        XCTAssertTrue(postBody.contains("Btcx=%E6%9F%A5%E8%AF%A2"))
        XCTAssertEqual(requests[1].url?.query, "enlink-vpn")
    }
}
