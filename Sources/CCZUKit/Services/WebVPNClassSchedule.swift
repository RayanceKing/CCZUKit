import Foundation

/// WebVPN 教务系统「学分制选课课表」读取服务
///
/// 复用 `SSOLogin` 建立的 CAS / WebVPN Cookie 会话，按抓包确认的链路读取旧版 ASP.NET 教务页面：
/// 1. `ssoUniversalLogin()` 建立会话（若尚未登录）
/// 2. GET `~/web_jxrw/cx_kb_xsgrkb.aspx`，取得 `__VIEWSTATE`、学期选项与查询表单
/// 3. POST ScriptManager AJAX 查询（`Btcx=查询`，`__ASYNCPOST=true`）
/// 4. 解析 `UpdatePanel1` 选课清单与 `UpdatePanel4` 周课表矩阵
public protocol WebVPNClassSchedule: SSOLogin {
    /// 读取 WebVPN 教务学分制选课课表
    /// - Parameters:
    ///   - term: 学期，如 "26-27-1"；为空时沿用页面默认选中学期
    ///   - className: 班级，如 "计算机231"；为空时沿用页面默认值
    ///   - studentName: 姓名，如 "李思雨"；为空时沿用页面默认值
    ///   - baseURL: 教务系统 WebVPN 基础地址；为空时使用 `CCZUConstants.WebVPN.academicBaseURL`
    func fetchWebVPNClassSchedule(
        term: String?,
        className: String?,
        studentName: String?,
        baseURL: URL?
    ) async throws -> WebVPNClassScheduleResult
}

extension WebVPNClassSchedule {

    @discardableResult
    public func fetchWebVPNClassSchedule(
        term: String? = nil,
        className: String? = nil,
        studentName: String? = nil,
        baseURL: URL? = nil
    ) async throws -> WebVPNClassScheduleResult {
        // 尚未建立统一认证会话时，先走 ssoUniversalLogin（普通 / WebVPN 自动识别）
        let connectType = await properties.get("SSOLoginConnectType")?.stringValue
        if connectType == nil {
            _ = try await ssoUniversalLogin()
        }

        let academicBase = baseURL ?? CCZUConstants.WebVPN.academicBaseURL
        let scheduleURL = WebVPNClassScheduleParser.makeScheduleURL(baseURL: academicBase)
        let referer = academicBase.appendingPathComponent(CCZUConstants.WebVPN.academicIndexPath).absoluteString
        let origin = "\(academicBase.scheme ?? "https")://\(academicBase.host ?? "")"

        var getHeaders = CCZUConstants.defaultHeaders
        getHeaders["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        getHeaders["Referer"] = referer

        // 教务会话与 enlink 会话可能不同步：首次遇到登录拦截页或空课表时
        // 自动补做一次教务 CAS 登录并完整重试一次。
        var lastError: Error = CCZUError.notLoggedIn
        for attempt in 0...1 {
            // 1. GET 页面，提取 __VIEWSTATE / 学期选项 / 默认查询条件
            let (getHTML, getResponse) = try await get(url: scheduleURL, headers: getHeaders)
            guard getResponse.statusCode == 200,
                  let pageHTML = String(data: getHTML, encoding: .utf8) else {
                throw CCZUError.invalidResponse
            }
            if isAcademicLoginRequiredPage(pageHTML, url: getResponse.url) {
                lastError = CCZUError.notLoggedIn
                if attempt == 0 {
                    try await completeAcademicCASLogin(baseURL: academicBase)
                    continue
                }
                throw CCZUError.notLoggedIn
            }
            try Self.validateNotLoginPage(pageHTML)

            let formState = WebVPNClassScheduleParser.parseFormState(from: pageHTML)
            guard !formState.viewState.isEmpty else {
                lastError = CCZUError.ssoLoginFailed("教务课表页面缺少 __VIEWSTATE，会话可能已失效")
                if attempt == 0 {
                    try await completeAcademicCASLogin(baseURL: academicBase)
                    continue
                }
                throw lastError
            }

            let resolvedTerm = term ?? formState.selectedTerm ?? formState.termOptions.first ?? ""
            let resolvedClass = className ?? formState.className
            let resolvedName = studentName ?? formState.studentName

            // 2. POST ScriptManager AJAX 查询（字段顺序与抓包一致）
            let fields: [(String, String)] = [
                ("ScriptManager1", CCZUConstants.WebVPN.asyncPostTrigger),
                ("__EVENTTARGET", ""),
                ("__EVENTARGUMENT", ""),
                ("__VIEWSTATE", formState.viewState),
                ("__VIEWSTATEGENERATOR", formState.viewStateGenerator),
                ("__SCROLLPOSITIONX", "0"),
                ("__SCROLLPOSITIONY", "0"),
                ("__VIEWSTATEENCRYPTED", ""),
                ("DDxq", resolvedTerm),
                ("Txtbj", resolvedClass),
                ("Txtxm", resolvedName),
                ("TextBox1", ""),
                ("__ASYNCPOST", "true"),
                ("Btcx", "查询")
            ]

            let postHeaders: [String: String] = [
                "Content-Type": "application/x-www-form-urlencoded; charset=utf-8",
                "Accept": "*/*",
                "X-Requested-With": "XMLHttpRequest",
                "X-MicrosoftAjax": "Delta=true",
                "Cache-Control": "no-cache",
                "Referer": scheduleURL.absoluteString,
                "Origin": origin
            ]
            let postURL = WebVPNClassScheduleParser.makeQueryURL(scheduleURL: scheduleURL, baseURL: academicBase)
            let (postData, postResponse) = try await post(
                url: postURL,
                headers: postHeaders,
                body: WebVPNClassScheduleParser.encodeForm(fields)
            )
            guard postResponse.statusCode == 200 else {
                throw CCZUError.unknown("教务课表查询 HTTP 状态码: \(postResponse.statusCode)")
            }
            guard let postBody = String(data: postData, encoding: .utf8) else {
                throw CCZUError.invalidResponse
            }

            // 3. 解析 Delta 响应；若服务端返回完整 HTML 则回退解析整页
            let delta = WebVPNClassScheduleParser.parseDelta(postBody)
            if let error = delta.asyncPostBackError, !error.isEmpty {
                throw CCZUError.unknown("教务课表查询失败: \(error)")
            }

            let hasPanels = delta.panels["UpdatePanel1"] != nil && delta.panels["UpdatePanel4"] != nil
            if !hasPanels && isAcademicLoginRequiredPage(postBody, url: postResponse.url) {
                lastError = CCZUError.notLoggedIn
                if attempt == 0 {
                    try await completeAcademicCASLogin(baseURL: academicBase)
                    continue
                }
                throw CCZUError.notLoggedIn
            }

            let listHTML: String
            let matrixHTML: String
            if let panel1 = delta.panels["UpdatePanel1"], let panel4 = delta.panels["UpdatePanel4"] {
                listHTML = panel1
                matrixHTML = panel4
            } else {
                try Self.validateNotLoginPage(postBody)
                listHTML = postBody
                matrixHTML = postBody
            }

            let selectedCourses = WebVPNClassScheduleParser.parseSelectedCourses(from: listHTML)
            let weekCells = WebVPNClassScheduleParser.parseWeekCells(from: matrixHTML)
            let weekMatrix = WebVPNClassScheduleParser.parseWeekMatrix(from: matrixHTML)

            if selectedCourses.isEmpty && weekCells.isEmpty {
                lastError = CCZUError.missingData("课表为空（当前学期 \(resolvedTerm) 可能没有已选课程）")
                if attempt == 0 {
                    try await completeAcademicCASLogin(baseURL: academicBase)
                    continue
                }
                throw lastError
            }

            return WebVPNClassScheduleResult(
                term: resolvedTerm,
                className: resolvedClass,
                studentName: resolvedName,
                availableTerms: formState.termOptions,
                selectedCourses: selectedCourses,
                weekCells: weekCells,
                weekMatrix: weekMatrix,
                viewState: delta.hiddenFields["__VIEWSTATE"] ?? formState.viewState,
                viewStateGenerator: delta.hiddenFields["__VIEWSTATEGENERATOR"] ?? formState.viewStateGenerator
            )
        }
        throw lastError
    }

    // MARK: - 辅助方法

    /// 会话失效时教务系统会重定向回 CAS / WebVPN 登录页
    private static func validateNotLoginPage(_ html: String) throws {
        let lower = html.lowercased()
        if lower.contains("sso/login") && (lower.contains("username") || lower.contains("password")) {
            throw CCZUError.notLoggedIn
        }
        if html.contains("用户名或密码错误") || html.contains("密码错误") {
            throw CCZUError.invalidCredentials
        }
    }
}

extension DefaultHTTPClient: WebVPNClassSchedule {}
