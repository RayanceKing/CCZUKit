import Foundation

/// WebVPN / SSO 方式下的学生数据读取服务
///
/// 复用 `SSOLogin` 建立的 CAS / WebVPN 会话，通过旧版 ASP.NET 教务页面读取：
/// - 成绩查询：`~/web_cjgl/cx_cj_xh.aspx`
/// - 学分绩点：成绩页 `Txtjd` + 学生信息页
/// - 学生信息：`~/web_xjgl/xjgl_wh_tj_xsxx.aspx`
/// - 考试安排：`~/web_ksgl/ksgl_ksapcx_xhfs.aspx` → `~/web_ksgl1/ksgl_ksapcx_xh.aspx`
///
/// 返回模型与 `JwqywxApplication` 保持一致（`Message<CourseGrade>`、
/// `Message<StudentPoint>`、`Message<StudentBasicInfo>`、`[ExamArrangement]`）。
public protocol WebVPNAcademicData: SSOLogin {
    /// 读取成绩（WebVPN 教务页面）
    /// - Parameters:
    ///   - term: 成绩页学期下拉框值（如 "5" 或 "第5学期"）；为空时查询全部成绩
    ///   - baseURL: 教务系统基础地址；为空时按登录连接类型自动选择 WebVPN / 内网直连
    func getWebVPNGrades(term: String?, baseURL: URL?) async throws -> Message<CourseGrade>

    /// 读取平均学分绩点（`StudentPoint.gradePoints`）
    func getWebVPCreditsAndRank(baseURL: URL?) async throws -> Message<StudentPoint>

    /// 读取学生基本信息（WebVPN 教务页面）
    func getWebVPNStudentBasicInfo(baseURL: URL?) async throws -> Message<StudentBasicInfo>

    /// 读取考试安排（WebVPN 教务页面）
    /// - Parameters:
    ///   - term: 学期，如 "26-27-1"；为空时使用页面默认学期
    ///   - examType: 考试类型，默认 "学分制考试"
    ///   - baseURL: 教务系统基础地址；为空时自动选择
    func getWebVPNExamArrangements(
        term: String?,
        examType: String,
        baseURL: URL?
    ) async throws -> [ExamArrangement]
}

extension WebVPNAcademicData {

    // MARK: - 成绩查询

    public func getWebVPNGrades(
        term: String? = nil,
        baseURL: URL? = nil
    ) async throws -> Message<CourseGrade> {
        let academicBase = try await resolveAcademicBase(baseURL: baseURL)
        let pageURL = WebVPNAcademicParser.makePageURL(
            path: WebVPNAcademicParser.gradesPath, baseURL: academicBase
        )
        let referer = academicBase
            .appendingPathComponent(CCZUConstants.WebVPN.academicIndexPath).absoluteString

        let (getData, getResponse) = try await get(
            url: pageURL, headers: pageRequestHeaders(referer: referer)
        )
        guard getResponse.statusCode == 200,
              let pageHTML = String(data: getData, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }
        try validateAcademicPage(pageHTML)

        let state = WebVPNAcademicParser.parseGradePage(from: pageHTML)
        guard !state.viewState.isEmpty else {
            throw CCZUError.ssoLoginFailed("成绩查询页面缺少 __VIEWSTATE，会话可能已失效")
        }

        let defaultTerm = state.selectedTerm ?? state.termOptions.first?.value ?? ""
        let resolvedTerm = term.map {
            WebVPNAcademicParser.resolveOptionValue($0, options: state.termOptions)
        }
        let gpa = state.averageGradePoint.isEmpty ? "0" : state.averageGradePoint
        let credits = state.totalCredits.isEmpty ? "0" : state.totalCredits

        let fields: [(String, String)]
        if let resolvedTerm {
            // 查学期成绩（btxqcj）
            fields = [
                ("ScriptManager1", "UpdatePanel5|btxqcj"),
                ("__EVENTTARGET", ""),
                ("__EVENTARGUMENT", ""),
                ("__VIEWSTATE", state.viewState),
                ("__VIEWSTATEGENERATOR", state.viewStateGenerator),
                ("__SCROLLPOSITIONX", "0"),
                ("__SCROLLPOSITIONY", "0"),
                ("DDxq", resolvedTerm),
                ("txtkc", ""),
                ("Txtjd", gpa),
                ("Txtzxf", credits),
                ("__ASYNCPOST", "true"),
                ("btxqcj", "查学期成绩")
            ]
        } else {
            // 所有成绩（btall）
            fields = [
                ("ScriptManager1", "UpdatePanel3|btall"),
                ("DDxq", defaultTerm),
                ("txtkc", ""),
                ("Txtjd", gpa),
                ("Txtzxf", credits),
                ("__VIEWSTATE", state.viewState),
                ("__VIEWSTATEGENERATOR", state.viewStateGenerator),
                ("__SCROLLPOSITIONX", "0"),
                ("__SCROLLPOSITIONY", "0"),
                ("__EVENTTARGET", ""),
                ("__EVENTARGUMENT", ""),
                ("__ASYNCPOST", "true"),
                ("btall", "所有成绩")
            ]
        }

        let postURL = WebVPNAcademicParser.makeQueryURL(pageURL: pageURL, baseURL: academicBase)
        let (postData, postResponse) = try await post(
            url: postURL,
            headers: ajaxPostHeaders(referer: pageURL.absoluteString, baseURL: academicBase),
            body: WebVPNClassScheduleParser.encodeForm(fields)
        )
        guard postResponse.statusCode == 200 else {
            throw CCZUError.unknown("成绩查询 HTTP 状态码: \(postResponse.statusCode)")
        }
        guard let postBody = String(data: postData, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }

        let delta = WebVPNClassScheduleParser.parseDelta(postBody)
        if let error = delta.asyncPostBackError, !error.isEmpty {
            throw CCZUError.unknown("成绩查询失败: \(error)")
        }

        let tableHTML: String
        if let panel = delta.panels["UpdatePanel1"] {
            tableHTML = panel
        } else {
            try validateAcademicPage(postBody)
            tableHTML = postBody
        }

        let grades = WebVPNAcademicParser.parseGradeRows(from: tableHTML)
        return Message(status: 0, message: grades)
    }

    // MARK: - 学分绩点

    public func getWebVPCreditsAndRank(
        baseURL: URL? = nil
    ) async throws -> Message<StudentPoint> {
        let academicBase = try await resolveAcademicBase(baseURL: baseURL)
        let gradeHTML = try await fetchGradePageHTML(baseURL: academicBase)
        let studentHTML = try await fetchStudentPageHTML(baseURL: academicBase)

        let gradeState = WebVPNAcademicParser.parseGradePage(from: gradeHTML)
        let basic = WebVPNAcademicParser.parseStudentBasicInfo(from: studentHTML)
        let gradePoints = WebVPNAcademicParser.parseDouble(gradeState.averageGradePoint) ?? 0

        let point = StudentPoint(
            classId: basic.classCode,
            className: basic.className,
            studentId: basic.studentNumber,
            studentName: basic.name,
            studentGender: basic.gender,
            studentStatus: basic.studentStatus,
            studentBirthday: basic.birthday,
            studentXid: basic.studentId,
            gradePoints: gradePoints
        )
        return Message(status: 0, message: [point])
    }

    // MARK: - 学生信息

    public func getWebVPNStudentBasicInfo(
        baseURL: URL? = nil
    ) async throws -> Message<StudentBasicInfo> {
        let academicBase = try await resolveAcademicBase(baseURL: baseURL)
        let html = try await fetchStudentPageHTML(baseURL: academicBase)
        let info = WebVPNAcademicParser.parseStudentBasicInfo(from: html)
        guard !info.studentNumber.isEmpty || !info.name.isEmpty else {
            throw CCZUError.missingData("学生信息页面未解析到学号 / 姓名")
        }
        return Message(status: 0, message: [info])
    }

    // MARK: - 考试安排

    public func getWebVPNExamArrangements(
        term: String? = nil,
        examType: String = CCZUConstants.Jwqywx.defaultExamType,
        baseURL: URL? = nil
    ) async throws -> [ExamArrangement] {
        let academicBase = try await resolveAcademicBase(baseURL: baseURL)
        let entryURL = WebVPNAcademicParser.makePageURL(
            path: WebVPNAcademicParser.examEntryPath, baseURL: academicBase
        )
        let referer = academicBase
            .appendingPathComponent(CCZUConstants.WebVPN.academicIndexPath).absoluteString

        // 1. GET 入口页：学期 / 考试类型下拉框与隐藏字段
        var (entryData, entryResponse) = try await get(
            url: entryURL, headers: pageRequestHeaders(referer: referer)
        )
        guard entryResponse.statusCode == 200,
              var entryHTML = String(data: entryData, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }
        if isAcademicLoginRequiredPage(entryHTML, url: entryResponse.url) {
            try await completeAcademicCASLogin(baseURL: academicBase)
            (entryData, entryResponse) = try await get(url: entryURL, headers: pageRequestHeaders(referer: referer))
            guard entryResponse.statusCode == 200,
                  let retryHTML = String(data: entryData, encoding: .utf8) else {
                throw CCZUError.invalidResponse
            }
            entryHTML = retryHTML
            if isAcademicLoginRequiredPage(retryHTML, url: entryResponse.url) {
                throw CCZUError.notLoggedIn
            }
        }
        try validateAcademicPage(entryHTML)

        let entryState = WebVPNAcademicParser.parseExamEntryPage(from: entryHTML)
        guard !entryState.viewState.isEmpty else {
            throw CCZUError.ssoLoginFailed("考试安排入口页缺少 __VIEWSTATE，会话可能已失效")
        }

        let resolvedTerm = term.map {
            WebVPNAcademicParser.resolveOptionValue($0, options: entryState.termOptions)
        } ?? entryState.selectedTerm ?? entryState.termOptions.first?.value ?? ""
        let resolvedExamType = WebVPNAcademicParser.resolveOptionValue(
            examType, options: entryState.examTypeOptions
        )

        // 2. POST 入口页（图片按钮 ImBtcx），服务端 302 跳转到查询页并自动跟随
        let entryFields: [(String, String)] = [
            ("__EVENTTARGET", ""),
            ("__EVENTARGUMENT", ""),
            ("__LASTFOCUS", ""),
            ("__VIEWSTATE", entryState.viewState),
            ("__VIEWSTATEGENERATOR", entryState.viewStateGenerator),
            ("DDxq", resolvedTerm),
            ("DDlb", resolvedExamType),
            ("ImBtcx.x", "30"),
            ("ImBtcx.y", "31")
        ]
        let (targetData, targetResponse) = try await post(
            url: entryURL,
            headers: formPostHeaders(referer: entryURL.absoluteString, baseURL: academicBase),
            body: WebVPNClassScheduleParser.encodeForm(entryFields)
        )
        guard targetResponse.statusCode == 200,
              let targetHTML = String(data: targetData, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }
        try validateAcademicPage(targetHTML)

        let queryState = WebVPNAcademicParser.parseExamQueryPage(from: targetHTML)
        guard !queryState.viewState.isEmpty else {
            throw CCZUError.ssoLoginFailed("考试安排查询页缺少 __VIEWSTATE，会话可能已失效")
        }

        // 3. 确定查询页 URL（含 lb/xq/whfs/kssj/bh/ksz/fs）
        let queryPageURL: URL
        if let finalURL = targetResponse.url,
           finalURL.path.contains("/web_ksgl1/ksgl_ksapcx_xh.aspx") {
            queryPageURL = finalURL
        } else {
            queryPageURL = makeExamQueryURL(
                baseURL: academicBase,
                examType: resolvedExamType,
                term: resolvedTerm,
                studentNumber: account.username
            )
        }
        let ajaxURL = WebVPNAcademicParser.makeQueryURL(
            pageURL: queryPageURL, baseURL: academicBase
        )

        let queryExamType = queryState.examType.isEmpty ? resolvedExamType : queryState.examType
        let queryTerm = queryState.term.isEmpty ? resolvedTerm : queryState.term
        let queryFields: [(String, String)] = [
            ("ScriptManager1", "UpdatePanel3|Btcxap"),
            ("__EVENTTARGET", ""),
            ("__EVENTARGUMENT", ""),
            ("__VIEWSTATE", queryState.viewState),
            ("__VIEWSTATEGENERATOR", queryState.viewStateGenerator),
            ("__VIEWSTATEENCRYPTED", ""),
            ("Txtlb", queryExamType),
            ("Txtxq", queryTerm),
            ("__ASYNCPOST", "true"),
            ("Btcxap", "查询安排")
        ]

        let (postData, postResponse) = try await post(
            url: ajaxURL,
            headers: ajaxPostHeaders(referer: queryPageURL.absoluteString, baseURL: academicBase),
            body: WebVPNClassScheduleParser.encodeForm(queryFields)
        )
        guard postResponse.statusCode == 200 else {
            throw CCZUError.unknown("考试安排查询 HTTP 状态码: \(postResponse.statusCode)")
        }
        guard let postBody = String(data: postData, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }

        let delta = WebVPNClassScheduleParser.parseDelta(postBody)
        if let error = delta.asyncPostBackError, !error.isEmpty {
            throw CCZUError.unknown("考试安排查询失败: \(error)")
        }

        let tableHTML: String
        if let panel = delta.panels["UpdatePanel2"] {
            tableHTML = panel
        } else {
            try validateAcademicPage(postBody)
            tableHTML = postBody
        }

        return WebVPNAcademicParser.parseExamRows(
            from: tableHTML,
            term: resolvedTerm,
            examType: resolvedExamType,
            studentNumber: account.username
        )
    }

    // MARK: - 会话与 URL 辅助

    /// 确保已建立 SSO 会话，并解析教务系统基础地址
    private func resolveAcademicBase(baseURL: URL?) async throws -> URL {
        let savedType = await properties.get("SSOLoginConnectType")?.stringValue
        if savedType == nil {
            _ = try await ssoUniversalLogin()
        }
        if let baseURL { return baseURL }
        let connectType = await properties.get("SSOLoginConnectType")?.stringValue
        if connectType == SSOLoginConnectType.common.rawValue {
            return CCZUConstants.WebVPN.academicDirectBaseURL
        }
        return CCZUConstants.WebVPN.academicBaseURL
    }

    private func fetchGradePageHTML(baseURL: URL) async throws -> String {
        try await fetchAcademicPageHTML(path: WebVPNAcademicParser.gradesPath, baseURL: baseURL)
    }

    private func fetchStudentPageHTML(baseURL: URL) async throws -> String {
        try await fetchAcademicPageHTML(path: WebVPNAcademicParser.studentInfoPath, baseURL: baseURL)
    }

    /// GET 教务页面；若被重定向到「请登录系统后再使用」页面，则补做一次教务 CAS 登录后重试
    private func fetchAcademicPageHTML(path: String, baseURL: URL) async throws -> String {
        let pageURL = WebVPNAcademicParser.makePageURL(path: path, baseURL: baseURL)
        let referer = baseURL
            .appendingPathComponent(CCZUConstants.WebVPN.academicIndexPath).absoluteString
        let headers = pageRequestHeaders(referer: referer)
        var (data, response) = try await get(url: pageURL, headers: headers)
        guard response.statusCode == 200, let html = String(data: data, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }
        if isAcademicLoginRequiredPage(html, url: response.url) {
            try await completeAcademicCASLogin(baseURL: baseURL)
            (data, response) = try await get(url: pageURL, headers: headers)
            guard response.statusCode == 200, let retryHTML = String(data: data, encoding: .utf8) else {
                throw CCZUError.invalidResponse
            }
            if isAcademicLoginRequiredPage(retryHTML, url: response.url) {
                throw CCZUError.notLoggedIn
            }
            try validateAcademicPage(retryHTML)
            return retryHTML
        }
        try validateAcademicPage(html)
        return html
    }

    private func pageRequestHeaders(referer: String) -> [String: String] {
        var headers = CCZUConstants.defaultHeaders
        headers["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        headers["Referer"] = referer
        return headers
    }

    private func formPostHeaders(referer: String, baseURL: URL) -> [String: String] {
        var headers = CCZUConstants.defaultHeaders
        headers["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        headers["Content-Type"] = "application/x-www-form-urlencoded; charset=utf-8"
        headers["Referer"] = referer
        headers["Origin"] = pageOrigin(baseURL)
        return headers
    }

    private func ajaxPostHeaders(referer: String, baseURL: URL) -> [String: String] {
        [
            "Content-Type": "application/x-www-form-urlencoded; charset=utf-8",
            "Accept": "*/*",
            "X-Requested-With": "XMLHttpRequest",
            "X-MicrosoftAjax": "Delta=true",
            "Cache-Control": "no-cache",
            "Referer": referer,
            "Origin": pageOrigin(baseURL)
        ]
    }

    private func pageOrigin(_ baseURL: URL) -> String {
        "\(baseURL.scheme ?? "https")://\(baseURL.host ?? "")"
    }

    private func makeExamQueryURL(
        baseURL: URL,
        examType: String,
        term: String,
        studentNumber: String
    ) -> URL {
        let queryPage = WebVPNAcademicParser.makePageURL(
            path: "/web_ksgl1/ksgl_ksapcx_xh.aspx", baseURL: baseURL
        )
        var components = URLComponents(url: queryPage, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "lb", value: examType),
            URLQueryItem(name: "xq", value: term),
            URLQueryItem(name: "whfs", value: "查询学生选课课程考试安排"),
            URLQueryItem(name: "kssj", value: ""),
            URLQueryItem(name: "bh", value: studentNumber),
            URLQueryItem(name: "ksz", value: "0"),
            URLQueryItem(name: "fs", value: "1")
        ]
        return components?.url ?? queryPage
    }

    /// 会话失效时教务系统会重定向回 CAS / WebVPN 登录页
    private func validateAcademicPage(_ html: String) throws {
        let lower = html.lowercased()
        if lower.contains("sso/login") && (lower.contains("username") || lower.contains("password")) {
            throw CCZUError.notLoggedIn
        }
        if html.contains("用户名或密码错误") || html.contains("密码错误") {
            throw CCZUError.invalidCredentials
        }
        if isAcademicLoginRequiredPage(html) {
            throw CCZUError.notLoggedIn
        }
    }
}

extension DefaultHTTPClient: WebVPNAcademicData {}
