import Foundation
#if canImport(CommonCrypto)
import CommonCrypto
#endif

/// SSO登录连接类型
public enum SSOLoginConnectType: String, Sendable {
    case webvpn = "WEBVPN"
    case common = "COMMON"
}

/// SSO统一登录协议
public protocol SSOLogin: HTTPClient {
    /// SSO统一登录（一网通办 CAS 统一认证入口）
    func ssoUniversalLogin() async throws -> ElinkLoginInfo?

    /// SSO服务登录（CAS 认证并跳转至指定 service）
    func ssoServiceLogin(service: String) async throws -> (Data, HTTPURLResponse)

    /// CAS 统一身份认证表单登录（图书馆座位系统复用同一实现）
    func ssoLogin(service: String, renew: Bool, baseURL: URL) async throws -> (Data, HTTPURLResponse)
}

extension SSOLogin {
    /// CAS 统一身份认证表单登录：拉取登录页隐藏字段 lt/execution，提交账号与 Base64 密码。
    ///
    /// 一网通办（`ywtb.cczu.edu.cn`）与图书馆座位系统（`zuowei.cczu.edu.cn`）都通过
    /// `sso.cczu.edu.cn/sso/login` 完成统一认证，因此共用同一套表单提交逻辑。
    /// - Parameters:
    ///   - service: CAS 认证完成后的跳转服务地址；为空时沿用登录页自身参数。
    ///   - renew: 为 `true` 时强制展示登录表单，避免旧 CASTGC 直接签发其他账号的 ticket。
    ///   - baseURL: CAS 登录页地址，WebVPN 代理下可传入内网认证地址。
    @discardableResult
    public func ssoLogin(
        service: String = "",
        renew: Bool = true,
        baseURL: URL = CCZUConstants.SSO.loginURL
    ) async throws -> (Data, HTTPURLResponse) {
        let url = CCZUConstants.SSO.serviceLoginURL(service: service, renew: renew, baseURL: baseURL)
        let (pageData, pageResponse) = try await get(url: url)

        let html = String(data: pageData, encoding: .utf8)
        let hidden = html.map { hiddenValues(from: $0) } ?? [:]
        let hasCASLoginForm = !(hidden["lt"] ?? "").isEmpty && !(hidden["execution"] ?? "").isEmpty

        // 外网访问时 CAS 会引导至 WebVPN：
        // - baseURL 本身在 WebVPN 域名下且当前页即 CAS 表单（WebVPN 代理的 `sso/login`）时直接提交；
        // - 其余情况交由上层 WebVPN 登录流程处理。
        if isWebVPNURL(pageResponse.url) || isWebVPNURL(locationURL(from: pageResponse)) {
            if !(isWebVPNURL(url) && hasCASLoginForm) {
                return (pageData, pageResponse)
            }
        }

        // 已有有效 TGT 且 renew=false 时，CAS 直接 302 到 service?ticket=ST-...
        if let ticket = casTicket(from: pageResponse.url), !ticket.isEmpty,
           pageResponse.url?.host != url.host {
            return (pageData, pageResponse)
        }

        guard let html else {
            throw CCZUError.invalidResponse
        }
        guard let loginTicket = hidden["lt"], !loginTicket.isEmpty,
              let execution = hidden["execution"], !execution.isEmpty else {
            throw CCZUError.loginFailed("统一认证页面缺少 lt 或 execution 参数")
        }

        var fields: [(String, String)] = [
            ("username", account.username),
            ("password", Data(account.password.utf8).base64EncodedString()),
            ("lt", loginTicket),
            ("execution", execution),
            ("_eventId", "submit")
        ]
        for (key, value) in hidden.sorted(by: { $0.key < $1.key })
            where key != "lt" && key != "execution" && key != "_eventId" {
            fields.append((key, value))
        }
        // 表单 action 可能带 ;jsessionid=...（WebVPN 代理的 CAS 页），优先按 action 提交
        let postURL = formAction(from: html, base: pageResponse.url ?? url) ?? url
        var postHeaders = CCZUConstants.defaultHeaders
        postHeaders["Content-Type"] = "application/x-www-form-urlencoded"
        let formBody = formURLEncodedData(fields)
        let res = try await post(url: postURL, headers: postHeaders, body: formBody)
        return res
    }

    /// 完成教务管理信息系统（jwgl.cczu.edu.cn）经 WebVPN 的统一身份认证单点登录。
    ///
    /// WebVPN 代理下的教务系统使用独立的 ASP.NET 会话：只拿到 enlink 的
    /// `clientInfo` 时直接访问教务页面会被重定向到 `web_xtgl/Welcom.aspx`
    /// （提示「请登录系统后再使用!!」）。必须先访问教务的 CAS 入口
    /// `~/web_cas/web_cas_login_jwgl.aspx`，在 WebVPN 代理后的 CAS 登录页提交
    /// 账号密码；CAS 302 回调教务后，WebVPN 网关会记录教务的 `ASP.NET_SessionId`，
    /// 之后代理内的教务页面即可直接访问。
    func completeAcademicCASLogin(
        baseURL: URL = CCZUConstants.WebVPN.academicBaseURL
    ) async throws {
        let entryURL = baseURL.appendingPathComponent("/web_cas/web_cas_login_jwgl.aspx")
        let (pageData, pageResponse) = try await get(url: entryURL)
        guard let html = String(data: pageData, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }

        // 已是 CAS 登录表单（代理后的 CAS 页含 lt / execution）时才需要提交
        let hidden = hiddenValues(from: html)
        guard let lt = hidden["lt"], !lt.isEmpty,
              let execution = hidden["execution"], !execution.isEmpty,
              let casPageURL = pageResponse.url else {
            return
        }

        let (ssoData, _) = try await ssoLogin(service: "", renew: false, baseURL: casPageURL)
        if let ssoHTML = String(data: ssoData, encoding: .utf8) {
            if ssoHTML.contains("用户名或密码错误") || ssoHTML.contains("密码错误") ||
                ssoHTML.contains("用户名不存在") {
                throw CCZUError.invalidCredentials
            }
            if isAcademicLoginRequiredPage(ssoHTML) {
                throw CCZUError.ssoLoginFailed("教务统一认证登录失败")
            }
        }
    }
}

extension DefaultHTTPClient: SSOLogin {

    /// SSO统一登录
    public func ssoUniversalLogin() async throws -> ElinkLoginInfo? {
        clearCASCookies()

        // 正确抓包流程：直接请求 WebVPN / Enlink 的 CAS 回调服务
        // http://sso.cczu.edu.cn/sso/login?service=https://zmvpn.cczu.edu.cn/enlink/api/client/callback/cas
        // 登录成功后 CAS 302 到回调，写入 clientInfo / ENSSESSIONID Cookie。
        let enlinkCallbackService = CCZUConstants.rootVPNURL + "/enlink/api/client/callback/cas"
        let (ssoData, ssoResponse) = try await ssoLogin(
            service: enlinkCallbackService, renew: true
        )
        let finalURL = ssoResponse.url ?? CCZUConstants.SSO.loginURL
        if let html = String(data: ssoData, encoding: .utf8),
           finalURL.host?.contains("sso.cczu.edu.cn") == true,
           html.contains("用户名或密码错误") || html.contains("密码错误") || html.contains("用户名不存在") {
            throw CCZUError.invalidCredentials
        }
        if let info = try? extractElinkLoginInfo(from: finalURL) {
            await properties.set("SSOLoginConnectType", value: .string(SSOLoginConnectType.webvpn.rawValue))
            await persistYWTBTokenIfPresent(from: finalURL)
            // enlink 登录态之外，还需完成教务系统自身的 CAS 单点登录
            try await completeAcademicCASLogin()
            return info
        }

        // 兜底（旧流程）：先访问一网通办入口，由 CAS 引导至 WebVPN 登录页
        // 抓包：ywtb.cczu.edu.cn/pc/toIndex.html -> 302
        // http://sso.cczu.edu.cn/sso/login?service=http://ywtb.cczu.edu.cn/pc/toIndex.html
        let (_, response) = try await ssoLogin(service: CCZUConstants.SSO.ywtbService)

        // 外网访问时 CAS 会引导至 WebVPN，登录态保存在 clientInfo Cookie 中
        if isWebVPNURL(response.url) || isWebVPNURL(locationURL(from: response)) {
            let loginInfo = try await handleWebVPNLogin(from: response)
            await properties.set("SSOLoginConnectType", value: .string(SSOLoginConnectType.webvpn.rawValue))
            try await completeAcademicCASLogin()
            return loginInfo
        }

        guard casTicket(from: response.url) != nil || hasCASLoginCookie else {
            throw CCZUError.ssoLoginFailed("未获得统一认证票据")
        }
        await properties.set("SSOLoginConnectType", value: .string(SSOLoginConnectType.common.rawValue))
        await persistYWTBTokenIfPresent(from: response.url)
        return nil
    }

    /// SSO服务登录
    public func ssoServiceLogin(service: String) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await ssoLogin(service: service, renew: false)

        // 已经登录，继续跟随重定向到目标服务
        if response.statusCode == 302, let redirectURL = locationURL(from: response) {
            return try await recursionRedirectHandle(url: redirectURL)
        }

        if response.statusCode == 200 {
            if let responseHtml = String(data: data, encoding: .utf8),
               responseHtml.contains("用户名不存在") || responseHtml.contains("密码错误") ||
               responseHtml.contains("用户名或密码错误") {
                throw CCZUError.invalidCredentials
            }
            return (data, response)
        }

        throw CCZUError.ssoLoginFailed("SSO服务登录失败")
    }

    /// 处理WebVPN登录
    private func handleWebVPNLogin(from response: HTTPURLResponse) async throws -> ElinkLoginInfo {
        let redirectURL: URL
        if let location = locationURL(from: response), isWebVPNURL(location) {
            redirectURL = location
        } else if let url = response.url, isWebVPNURL(url) {
            redirectURL = url
        } else {
            throw CCZUError.ssoLoginFailed("缺少重定向地址")
        }

        // 若 WebVPN 落地页已是签发 token 的 casToLogin 页面，直接提取登录信息
        if WebVPNCardBalanceParser.parseYWTBToken(from: redirectURL) != nil {
            await persistYWTBTokenIfPresent(from: redirectURL)
            if let info = try? extractElinkLoginInfo(from: redirectURL) {
                return info
            }
        }

        // 跟随重定向，拿到 WebVPN 登录页
        let (pageData, pageResponse) = try await recursionRedirectHandle(url: redirectURL)
        guard let html = String(data: pageData, encoding: .utf8) else {
            throw CCZUError.invalidResponse
        }

        // 1. WebVPN 代理的 CAS 登录页（`/http/webvpn4578.../sso/login?service=...`，含 lt/execution）
        //    登录成功后链式跳转：`webvpnb4628.../pc/toIndex.html?ticket=ST-...`
        //    → `pc/casToLogin.html?token=cas_userCache:<uuid>&zh=<学号>`，token 即一网通办接口凭据。
        let hidden = hiddenValues(from: html)
        let casPageURL = pageResponse.url ?? redirectURL
        if let lt = hidden["lt"], !lt.isEmpty,
           let execution = hidden["execution"], !execution.isEmpty,
           isWebVPNURL(casPageURL) {
            let (ssoData, ssoResponse) = try await ssoLogin(
                service: "", renew: false, baseURL: casPageURL
            )
            let finalURL = ssoResponse.url ?? casPageURL
            if let ssoHTML = String(data: ssoData, encoding: .utf8),
               ssoHTML.contains("用户名或密码错误") || ssoHTML.contains("密码错误") || ssoHTML.contains("用户名不存在") {
                throw CCZUError.invalidCredentials
            }
            await persistYWTBTokenIfPresent(from: finalURL)
            if let info = try? extractElinkLoginInfo(from: finalURL) {
                return info
            }
            if let fallbackURL = URL(string: CCZUConstants.rootVPNURL + "/enlink/"),
               let info = try? extractElinkLoginInfo(from: fallbackURL) {
                return info
            }
            throw CCZUError.ssoLoginFailed("CAS 登录后未获得 clientInfo")
        }

        // 2. 优先走页面上的 SSO 入口（ssoConf.url）完成 CAS 登录：
        //    CAS 成功后 302 到 /enlink/api/client/callback/cas 并写入 clientInfo Cookie。
        if let ssoURL = enlinkSSOURL(from: html) {
            let (ssoData, ssoResponse) = try await ssoLogin(service: "", renew: false, baseURL: ssoURL)
            let finalURL = ssoResponse.url ?? ssoURL
            if let ssoHTML = String(data: ssoData, encoding: .utf8),
               finalURL.host?.contains("sso.cczu.edu.cn") == true,
               ssoHTML.contains("用户名或密码错误") || ssoHTML.contains("密码错误") || ssoHTML.contains("用户名不存在") {
                throw CCZUError.invalidCredentials
            }
            await persistYWTBTokenIfPresent(from: finalURL)
            if let info = try? extractElinkLoginInfo(from: finalURL) {
                return info
            }
            if let fallbackURL = URL(string: CCZUConstants.rootVPNURL + "/enlink/"),
               let info = try? extractElinkLoginInfo(from: fallbackURL) {
                return info
            }
            throw CCZUError.ssoLoginFailed("CAS 登录后未获得 clientInfo")
        }

        // 3. 兜底：WebVPN 登录页的账号登录表单（密码需 AES-CBC 加密并携带 token）
        let form = enlinkLoginForm(from: html, username: account.username, password: account.password)
        let formURL = formAction(from: html, base: redirectURL) ?? redirectURL
        let (_, loginResponse) = try await postForm(url: formURL, form: form)

        guard let loginRedirectURL = locationURL(from: loginResponse) else {
            throw CCZUError.invalidCredentials
        }

        var headers = CCZUConstants.defaultHeaders
        headers["Referer"] = CCZUConstants.rootVPNURL
        _ = try await get(url: loginRedirectURL, headers: headers)
        await persistYWTBTokenIfPresent(from: loginRedirectURL)
        return try extractElinkLoginInfo(from: loginRedirectURL)
    }

    /// 将 `casToLogin.html?token=...&zh=...` 中的一网通办 token / 学号写入属性存储
    private func persistYWTBTokenIfPresent(from url: URL?) async {
        guard let url, let token = WebVPNCardBalanceParser.parseYWTBToken(from: url) else { return }
        await properties.set(CCZUConstants.SSO.ywtbTokenPropertyKey, value: .string(token))
        if let loginName = WebVPNCardBalanceParser.parseYWTBLoginName(from: url) {
            await properties.set("YWTBLoginName", value: .string(loginName))
        }
    }

    /// 从 Cookie 中提取 WebVPN 的 clientInfo 登录信息
    private func extractElinkLoginInfo(from url: URL) throws -> ElinkLoginInfo {
        let storage = cookieStorage
        let clientInfoCookie = storage.cookies(for: url)?.first(where: { $0.name == "clientInfo" })
            ?? (storage.cookies ?? []).first {
                $0.name == "clientInfo" && $0.domain.lowercased().contains("cczu.edu.cn")
            }
        guard let clientInfoCookie,
              let decodedData = Data(base64Encoded: clientInfoCookie.value),
              let jsonString = String(data: decodedData, encoding: .utf8),
              let jsonData = jsonString.data(using: .utf8) else {
            throw CCZUError.ssoLoginFailed("无法提取登录信息")
        }
        return try JSONDecoder().decode(ElinkLoginInfo.self, from: jsonData)
    }

    /// 清除 CAS 旧会话 Cookie，确保始终用输入账号重新提交登录表单。
    /// 只清理当前客户端自己的 Cookie 存储，避免影响其他登录会话。
    private func clearCASCookies() {
        let storage = cookieStorage
        for cookie in storage.cookies ?? [] {
            let name = cookie.name.lowercased()
            let domain = cookie.domain.lowercased()
            guard domain.contains("cczu.edu.cn") else { continue }
            // CASTGC/TGC 可能挂在父域 `.cczu.edu.cn` 上，必须按名字清理，
            // 否则 CAS 仍会凭旧 TGT 直接签发其他账号的 ticket。
            if name == "castgc" || name == "tgc" || name == "rememberme" {
                storage.deleteCookie(cookie)
            }
        }
    }

    private var hasCASLoginCookie: Bool {
        (cookieStorage.cookies ?? []).contains { cookie in
            cookie.domain.lowercased().contains("cczu.edu.cn") &&
            ["castgc", "tgc"].contains(cookie.name.lowercased())
        }
    }

    /// 递归处理重定向
    private func recursionRedirectHandle(url: URL, depth: Int = 0) async throws -> (Data, HTTPURLResponse) {
        guard depth < 10 else {
            throw CCZUError.unknown("Too many redirects")
        }

        let (data, response) = try await get(url: url)

        if response.statusCode == 302, let redirectURL = locationURL(from: response) {
            return try await recursionRedirectHandle(url: redirectURL, depth: depth + 1)
        }

        return (data, response)
    }
}

// MARK: - CAS 统一认证辅助方法（DefaultHTTPClient 与 LibrarySeatApplication 共用）

private func locationURL(from response: HTTPURLResponse) -> URL? {
    guard let location = response.value(forHTTPHeaderField: "Location") else { return nil }
    return URL(string: location, relativeTo: response.url)
}

private func isWebVPNURL(_ url: URL?) -> Bool {
    guard let host = url?.host?.lowercased() else { return false }
    return host.contains("webvpn") || host.contains("zmvpn")
}

private func casTicket(from url: URL?) -> String? {
    guard let url else { return nil }
    let queries = [
        url.query,
        url.fragment.flatMap { $0.split(separator: "?").last.map(String.init) }
    ].compactMap { $0 }
    for query in queries {
        guard let items = URLComponents(string: "https://cas.invalid/?\(query)")?.queryItems else { continue }
        if let ticket = items.first(where: { $0.name == "ticket" })?.value, ticket.hasPrefix("ST-") {
            return ticket
        }
    }
    return nil
}

/// 解析登录表单的 action 地址
private func formAction(from html: String, base: URL) -> URL? {
    let pattern = #"<form\b[^>]*>"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
          let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)) else {
        return nil
    }
    let tag = (html as NSString).substring(with: match.range)
    let attrPattern = #"action\s*=\s*["']([^"']*)["']"#
    guard let attrRegex = try? NSRegularExpression(pattern: attrPattern, options: .caseInsensitive),
          let attrMatch = attrRegex.firstMatch(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag)) else {
        return nil
    }
    let action = (tag as NSString).substring(with: attrMatch.range(at: 1))
        .replacingOccurrences(of: "&amp;", with: "&")
    return URL(string: action, relativeTo: base)
}

/// application/x-www-form-urlencoded 表单编码（严格编码，避免 Base64 中的 `+` 被当作空格）
private func formURLEncodedData(_ fields: [(String, String)]) -> Data {
    let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    let encoded = fields.map { name, value in
        let key = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
        let val = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        return "\(key)=\(val)"
    }.joined(separator: "&")
    return Data(encoded.utf8)
}

/// 教务 WebVPN 页面是否提示需要先登录教务系统（会话缺失 / 已过期）
func isAcademicLoginRequiredPage(_ html: String, url: URL? = nil) -> Bool {
    if let url, url.path.lowercased().contains("/web_xtgl/welcom.aspx") {
        return true
    }
    return html.contains("请登录系统后再使用")
}

/// 解析 HTML 表单中的隐藏字段（含 lt / execution / pages）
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

/// 从 enlink 登录页解析 SSO（CAS）入口地址：`var ssoConf = {"name":"CAS","url":"http:\/\/sso..."};`
private func enlinkSSOURL(from html: String) -> URL? {
    let pattern = #"ssoConf\s*=\s*\{[^}]*"url"\s*:\s*"([^"]+)""#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
          match.numberOfRanges > 1 else {
        return nil
    }
    let raw = (html as NSString).substring(with: match.range(at: 1))
        .replacingOccurrences(of: "\\/", with: "/")
    guard let url = URL(string: raw), url.host?.contains("sso.cczu.edu.cn") == true else {
        return nil
    }
    return url
}

/// 解析 enlink 登录页的账号配置 key（用于 AES 密码加密与 token 字段）
private func enlinkConfigKey(from html: String) -> String? {
    let pattern = #"var\s+indexConfig\s*=\s*\{[^}]*"key"\s*:\s*"([^"]+)""#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
          match.numberOfRanges > 1 else {
        return nil
    }
    return (html as NSString).substring(with: match.range(at: 1))
}

/// 构造 enlink 账号登录表单：password = AES-CBC(明文, key, reverse(key))，token = key
private func enlinkLoginForm(from html: String, username: String, password: String) -> [String: String] {
    var form: [String: String] = ["username": username]
    if let key = enlinkConfigKey(from: html),
       let encrypted = enlinkAESEncryptBase64(plaintext: password, key: key) {
        form["password"] = encrypted
        form["token"] = key
        form["language"] = "zh-CN"
    } else {
        form["password"] = Data(password.utf8).base64EncodedString()
    }
    return form
}

/// CryptoJS `AES.encrypt(content, key, {iv: reverse(key), mode: CBC, padding: Pkcs7})`
private func enlinkAESEncryptBase64(plaintext: String, key: String) -> String? {
    #if canImport(CommonCrypto)
    let iv = String(key.reversed())
    let keyBytes = Array(key.utf8)
    let ivBytes = Array(iv.utf8)
    guard keyBytes.count == kCCKeySizeAES128, ivBytes.count == kCCBlockSizeAES128 else {
        return nil
    }
    let input = Array(plaintext.utf8)
    var output = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128)
    var outputLength = 0
    let status = CCCrypt(
        CCOperation(kCCEncrypt),
        CCAlgorithm(kCCAlgorithmAES),
        CCOptions(kCCOptionPKCS7Padding),
        keyBytes,
        keyBytes.count,
        ivBytes,
        input,
        input.count,
        &output,
        output.count,
        &outputLength
    )
    guard status == kCCSuccess else { return nil }
    return Data(output[0..<outputLength]).base64EncodedString()
    #else
    return nil
    #endif
}
