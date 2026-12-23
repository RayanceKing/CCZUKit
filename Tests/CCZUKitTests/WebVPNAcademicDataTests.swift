import Foundation
import XCTest
@testable import CCZUKit

private final class AcademicMockProtocol: URLProtocol, @unchecked Sendable {
    struct MockResponse {
        let body: String
        let url: URL?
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

        let mock = handler?(request, bodyString) ?? MockResponse(body: "", url: nil)
        let response = HTTPURLResponse(
            url: mock.url ?? request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "text/html; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(mock.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@available(macOS 10.15, iOS 13.0, watchOS 6.0, tvOS 13.0, *)
final class WebVPNAcademicDataTests: XCTestCase {

    private func fixture(_ name: String, extension ext: String = "txt") throws -> String {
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
        configuration.protocolClasses = [AcademicMockProtocol.self]
        let client = DefaultHTTPClient(
            account: Account(username: "2300000001", password: "password"),
            configuration: configuration
        )
        await client.properties.set(
            "SSOLoginConnectType",
            value: .string(SSOLoginConnectType.webvpn.rawValue)
        )
        return client
    }

    private func resetMock(handler: @escaping (URLRequest, String?) -> AcademicMockProtocol.MockResponse) {
        AcademicMockProtocol.reset(handler: handler)
    }

    // MARK: - 成绩页解析

    func testParseGradePageFromRealGET() throws {
        let html = try fixture("cx_cj_xh_get", extension: "html")
        let state = WebVPNAcademicParser.parseGradePage(from: html)

        XCTAssertEqual(state.viewState, "VIEWSTATE_GRADE_GET")
        XCTAssertEqual(state.viewStateGenerator, "69F67E8A")
        XCTAssertEqual(state.formAction, "./cx_cj_xh.aspx")
        XCTAssertNil(state.selectedTerm)
        XCTAssertEqual(state.termOptions.count, 10)
        XCTAssertEqual(state.termOptions.first?.value, "1")
        XCTAssertEqual(state.termOptions.first?.title, "第1学期")
        XCTAssertEqual(state.averageGradePoint, "3.40")
        XCTAssertEqual(state.totalCredits, "126.50")

        XCTAssertEqual(state.grades.count, 99)
        let first = try XCTUnwrap(state.grades.first)
        XCTAssertEqual(first.studentId, "2300000001")
        XCTAssertEqual(first.studentName, "李思雨")
        XCTAssertEqual(first.term, 1)
        XCTAssertEqual(first.courseName, "计算机科学与技术导论")
        XCTAssertEqual(first.courseTypeName, "学科基础必修")
        XCTAssertEqual(first.courseCredits, 1.0)
        XCTAssertEqual(first.examGrade, "60")
        XCTAssertEqual(first.grade, 60)
        XCTAssertEqual(first.examType, "期末总评")
        XCTAssertEqual(first.gradePoints, 3.0)
        XCTAssertEqual(first.courseId, "41560021")
        XCTAssertEqual(first.courseHours, 16)
        XCTAssertEqual(first.ident, 1)

        let failed = try XCTUnwrap(state.grades.first { $0.examGrade == "缺考" })
        XCTAssertEqual(failed.courseName, "问题求解与程序设计(上)")
        XCTAssertEqual(failed.examType, "补考")
        XCTAssertEqual(failed.grade, 0)
        XCTAssertEqual(failed.gradePoints, 0)
        XCTAssertEqual(failed.courseId, "4A151063")
        XCTAssertEqual(failed.courseHours, 48)
    }

    func testParseGradeRowsFromDeltaPanels() throws {
        let allBody = try fixture("cx_cj_xh_post_btall_delta")
        let allDelta = WebVPNClassScheduleParser.parseDelta(allBody)
        let allGrades = WebVPNAcademicParser.parseGradeRows(
            from: try XCTUnwrap(allDelta.panels["UpdatePanel1"])
        )
        XCTAssertEqual(allGrades.count, 99)

        let termBody = try fixture("cx_cj_xh_post_term_delta")
        let termDelta = WebVPNClassScheduleParser.parseDelta(termBody)
        let termGrades = WebVPNAcademicParser.parseGradeRows(
            from: try XCTUnwrap(termDelta.panels["UpdatePanel1"])
        )
        XCTAssertEqual(termGrades.count, 12)
        XCTAssertTrue(termGrades.allSatisfy { $0.term == 5 })
        let first = try XCTUnwrap(termGrades.first)
        XCTAssertEqual(first.courseName, "操作系统")
        XCTAssertEqual(first.grade, 63)
        XCTAssertEqual(first.gradePoints, 3.15)
        XCTAssertEqual(first.courseCredits, 3.5)
    }

    func testResolveTermOptionValue() {
        let options = [
            WebVPNSelectOption(value: "1", title: "第1学期"),
            WebVPNSelectOption(value: "5", title: "第5学期")
        ]
        XCTAssertEqual(WebVPNAcademicParser.resolveOptionValue("5", options: options), "5")
        XCTAssertEqual(WebVPNAcademicParser.resolveOptionValue("第5学期", options: options), "5")
        XCTAssertEqual(WebVPNAcademicParser.resolveOptionValue("26-27-1", options: options), "26-27-1")
    }

    // MARK: - 学生信息解析

    func testParseStudentBasicInfoFromRealGET() throws {
        let html = try fixture("xjgl_wh_tj_xsxx_get", extension: "html")
        let info = WebVPNAcademicParser.parseStudentBasicInfo(from: html)

        XCTAssertEqual(info.name, "李思雨")
        XCTAssertEqual(info.gender, "女")
        XCTAssertEqual(info.birthday, "2004-03-15")
        XCTAssertEqual(info.grade, 2023)
        XCTAssertEqual(info.major, "计算机科学与技术")
        XCTAssertEqual(info.majorCode, "16")
        XCTAssertEqual(info.classCode, "23000000")
        XCTAssertEqual(info.className, "计算机231")
        XCTAssertEqual(info.studyLength, "4")
        XCTAssertEqual(info.studentStatus, "在校学习")
        XCTAssertEqual(info.studentNumber, "2300000001")
        XCTAssertTrue(info.collegeName.contains("计算机与人工智能学院"))
        XCTAssertEqual(info.phone, "13800000001")
        // 页面未提供的字段保持为空，结构仍与 jwqywx 模型一致
        XCTAssertEqual(info.genderCode, "")
        XCTAssertEqual(info.campus, "")
        XCTAssertEqual(info.studentId, "")
        XCTAssertEqual(info.dormitoryNumber, "")
    }

    // MARK: - 考试安排解析

    func testParseExamEntryAndQueryPages() throws {
        let entryHTML = try fixture("ksgl_ksapcx_xhfs_get", extension: "html")
        let entry = WebVPNAcademicParser.parseExamEntryPage(from: entryHTML)
        XCTAssertEqual(entry.viewState, "VIEWSTATE_EXAM_ENTRY")
        XCTAssertEqual(entry.viewStateGenerator, "8D74CE1E")
        XCTAssertEqual(entry.formAction, "./ksgl_ksapcx_xhfs.aspx")
        XCTAssertEqual(entry.termOptions.count, 15)
        XCTAssertEqual(entry.termOptions.first?.value, "26-27-1")
        XCTAssertEqual(entry.examTypeOptions, [WebVPNSelectOption(value: "学分制考试", title: "学分制考试")])
        XCTAssertEqual(entry.selectedTerm, "26-27-1")
        XCTAssertEqual(entry.selectedExamType, "学分制考试")

        let queryHTML = try fixture("ksgl_ksapcx_xh_get", extension: "html")
        let query = WebVPNAcademicParser.parseExamQueryPage(from: queryHTML)
        XCTAssertFalse(query.viewState.isEmpty)
        XCTAssertEqual(query.viewStateGenerator, "41B0FF08")
        XCTAssertEqual(query.examType, "学分制考试")
        XCTAssertEqual(query.term, "26-27-1")
    }

    func testParseExamRowsFromDeltaPanel() throws {
        let body = try fixture("ksgl_ksapcx_xh_post_delta")
        let delta = WebVPNClassScheduleParser.parseDelta(body)
        let rows = WebVPNAcademicParser.parseExamRows(
            from: try XCTUnwrap(delta.panels["UpdatePanel2"]),
            term: "26-27-1",
            examType: "学分制考试",
            studentNumber: "2300000001"
        )

        XCTAssertEqual(rows.count, 12)
        let first = try XCTUnwrap(rows.first)
        XCTAssertEqual(first.id, 1)
        XCTAssertEqual(first.campus, "西太湖校区")
        XCTAssertEqual(first.courseCode, "4A151063")
        XCTAssertEqual(first.courseId, "4A151063")
        XCTAssertEqual(first.courseName, "问题求解与程序设计(上)[辅导重修]")
        XCTAssertEqual(first.className, "计算机231")
        XCTAssertEqual(first.classShortName, "计算机231")
        XCTAssertNil(first.examTime)
        XCTAssertNil(first.examLocation)
        XCTAssertNil(first.remark)
        XCTAssertEqual(first.examType, "学分制考试")
        XCTAssertEqual(first.term, "26-27-1")
        XCTAssertEqual(first.studentId, "2300000001")
        XCTAssertEqual(first.isActive, 1)

        let last = try XCTUnwrap(rows.last)
        XCTAssertEqual(last.id, 12)
        XCTAssertEqual(last.courseCode, "99033007")
        XCTAssertEqual(last.courseName, "体育健康标准辅导测试(3)")
    }

    // MARK: - 端到端服务流程

    func testGetWebVPNGradesAllEndToEnd() async throws {
        let getHTML = try fixture("cx_cj_xh_get", extension: "html")
        let delta = try fixture("cx_cj_xh_post_btall_delta")
        resetMock { request, _ in
            AcademicMockProtocol.MockResponse(
                body: request.httpMethod == "POST" ? delta : getHTML,
                url: nil
            )
        }

        let client = await makeClient()
        let result = try await client.getWebVPNGrades()

        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.message.count, 99)
        XCTAssertEqual(result.message.first?.courseName, "计算机科学与技术导论")

        let snapshot = AcademicMockProtocol.snapshot()
        let requests = snapshot.requests
        let bodies = snapshot.bodies

        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].httpMethod, "GET")
        XCTAssertTrue(requests[0].url?.absoluteString.hasSuffix("/web_cjgl/cx_cj_xh.aspx") ?? false)
        XCTAssertEqual(requests[1].httpMethod, "POST")
        XCTAssertEqual(requests[1].url?.query, "enlink-vpn")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "X-MicrosoftAjax"), "Delta=true")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "X-Requested-With"), "XMLHttpRequest")
        let postBody = try XCTUnwrap(bodies[1])
        XCTAssertTrue(postBody.contains("ScriptManager1=UpdatePanel3%7Cbtall"))
        XCTAssertTrue(postBody.contains("__ASYNCPOST=true"))
        XCTAssertTrue(postBody.contains("btall=%E6%89%80%E6%9C%89%E6%88%90%E7%BB%A9"))
    }

    func testGetWebVPNGradesByTermEndToEnd() async throws {
        let getHTML = try fixture("cx_cj_xh_get", extension: "html")
        let delta = try fixture("cx_cj_xh_post_term_delta")
        resetMock { request, _ in
            AcademicMockProtocol.MockResponse(
                body: request.httpMethod == "POST" ? delta : getHTML,
                url: nil
            )
        }

        let client = await makeClient()
        let result = try await client.getWebVPNGrades(term: "第5学期")

        XCTAssertEqual(result.message.count, 12)
        XCTAssertTrue(result.message.allSatisfy { $0.term == 5 })

        let snapshot = AcademicMockProtocol.snapshot()
        let bodies = snapshot.bodies
        let requests = snapshot.requests
        XCTAssertEqual(requests.count, 2)
        let postBody = try XCTUnwrap(bodies[1])
        XCTAssertTrue(postBody.contains("ScriptManager1=UpdatePanel5%7Cbtxqcj"))
        XCTAssertTrue(postBody.contains("DDxq=5"))
        XCTAssertTrue(postBody.contains("btxqcj=%E6%9F%A5%E5%AD%A6%E6%9C%9F%E6%88%90%E7%BB%A9"))
    }

    func testGetWebVPNStudentBasicInfoEndToEnd() async throws {
        let html = try fixture("xjgl_wh_tj_xsxx_get", extension: "html")
        resetMock { _, _ in AcademicMockProtocol.MockResponse(body: html, url: nil) }

        let client = await makeClient()
        let result = try await client.getWebVPNStudentBasicInfo()

        XCTAssertEqual(result.message.count, 1)
        XCTAssertEqual(result.message.first?.name, "李思雨")
        XCTAssertEqual(result.message.first?.studentNumber, "2300000001")
        XCTAssertEqual(result.message.first?.classCode, "23000000")
        XCTAssertEqual(result.message.first?.phone, "13800000001")

        let requests = AcademicMockProtocol.snapshot().requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertTrue(requests[0].url?.absoluteString.hasSuffix("/web_xjgl/xjgl_wh_tj_xsxx.aspx") ?? false)
    }

    func testGetWebVPCreditsAndRankEndToEnd() async throws {
        let gradeHTML = try fixture("cx_cj_xh_get", extension: "html")
        let studentHTML = try fixture("xjgl_wh_tj_xsxx_get", extension: "html")
        resetMock { request, _ in
            let body = request.url?.path.contains("xjgl_wh_tj_xsxx") == true ? studentHTML : gradeHTML
            return AcademicMockProtocol.MockResponse(body: body, url: nil)
        }

        let client = await makeClient()
        let result = try await client.getWebVPCreditsAndRank()

        XCTAssertEqual(result.message.count, 1)
        let point = try XCTUnwrap(result.message.first)
        XCTAssertEqual(point.gradePoints, 3.4)
        XCTAssertEqual(point.classId, "23000000")
        XCTAssertEqual(point.className, "计算机231")
        XCTAssertEqual(point.studentId, "2300000001")
        XCTAssertEqual(point.studentName, "李思雨")
        XCTAssertEqual(point.studentGender, "女")
        XCTAssertEqual(point.studentStatus, "在校学习")
        XCTAssertEqual(point.studentBirthday, "2004-03-15")
    }

    func testGetWebVPNExamArrangementsEndToEnd() async throws {
        let entryHTML = try fixture("ksgl_ksapcx_xhfs_get", extension: "html")
        let queryHTML = try fixture("ksgl_ksapcx_xh_get", extension: "html")
        let delta = try fixture("ksgl_ksapcx_xh_post_delta")
        let base = CCZUConstants.WebVPN.academicBaseURL
            .appendingPathComponent("/web_ksgl1/ksgl_ksapcx_xh.aspx")
        let targetURL = URL(string: base.absoluteString + "?lb=学分制考试&xq=26-27-1&whfs=查询&kssj=&bh=2300000001&ksz=0&fs=1")!

        resetMock { request, _ in
            if request.httpMethod == "GET" {
                return AcademicMockProtocol.MockResponse(body: entryHTML, url: nil)
            }
            if request.url?.query?.contains("enlink-vpn") == true {
                return AcademicMockProtocol.MockResponse(body: delta, url: nil)
            }
            return AcademicMockProtocol.MockResponse(body: queryHTML, url: targetURL)
        }

        let client = await makeClient()
        let exams = try await client.getWebVPNExamArrangements()

        XCTAssertEqual(exams.count, 12)
        XCTAssertEqual(exams.first?.courseCode, "4A151063")
        XCTAssertEqual(exams.first?.term, "26-27-1")

        let snapshot = AcademicMockProtocol.snapshot()
        let requests = snapshot.requests
        let bodies = snapshot.bodies

        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(requests[0].httpMethod, "GET")
        XCTAssertTrue(requests[0].url?.absoluteString.hasSuffix("/web_ksgl/ksgl_ksapcx_xhfs.aspx") ?? false)

        XCTAssertEqual(requests[1].httpMethod, "POST")
        let entryBody = try XCTUnwrap(bodies[1])
        XCTAssertTrue(entryBody.contains("DDxq=26-27-1"))
        XCTAssertTrue(entryBody.contains("DDlb=%E5%AD%A6%E5%88%86%E5%88%B6%E8%80%83%E8%AF%95"))
        XCTAssertTrue(entryBody.contains("ImBtcx.x=30"))
        XCTAssertTrue(entryBody.contains("ImBtcx.y=31"))

        XCTAssertEqual(requests[2].httpMethod, "POST")
        XCTAssertTrue(requests[2].url?.path.contains("/web_ksgl1/ksgl_ksapcx_xh.aspx") ?? false)
        XCTAssertTrue(requests[2].url?.query?.contains("enlink-vpn") ?? false)
        let queryBody = try XCTUnwrap(bodies[2])
        XCTAssertTrue(queryBody.contains("ScriptManager1=UpdatePanel3%7CBtcxap"))
        XCTAssertTrue(queryBody.contains("Txtlb=%E5%AD%A6%E5%88%86%E5%88%B6%E8%80%83%E8%AF%95"))
        XCTAssertTrue(queryBody.contains("Txtxq=26-27-1"))
        XCTAssertTrue(queryBody.contains("Btcxap=%E6%9F%A5%E8%AF%A2%E5%AE%89%E6%8E%92"))
        XCTAssertEqual(requests[2].value(forHTTPHeaderField: "X-MicrosoftAjax"), "Delta=true")
    }
}
