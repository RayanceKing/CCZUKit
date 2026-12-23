import Foundation

/// 一网通办一卡通（卡余额）读取服务
///
/// 复用 `SSOLogin` 建立的 CAS / WebVPN 会话，通过一网通办（`ywtb.cczu.edu.cn`）接口读取
/// 一卡通卡片数据，返回 `Message<CardBalance>`，与 `JwqywxApplication` 的 `Message<T>` 格式统一。
///
/// 抓包链路（`正确登录抓包`）：
/// 1. SSO 登录：`webvpn4578.../sso/login`（CAS 表单）→ `webvpnb4628.../pc/toIndex.html?ticket=...`
///    → `casToLogin.html?token=cas_userCache:<uuid>&zh=<学号>`，token 写入属性 `YWTBToken`；
/// 2. `POST {ywtbBase}/ydmh/common/post/syykt?enlink-vpn`，携带 `token` 请求头，请求体为空；
/// 3. 响应 `data.num1/num2/num3` 分别对应「余额 / 本月消费 / 总资产」。
public protocol WebVPNCardBalance: SSOLogin {
    /// 读取一卡通余额
    /// - Parameter baseURL: 一网通办基础地址；为空时按登录连接类型自动选择 WebVPN / 内网直连
    func getWebVPNCardBalance(baseURL: URL?) async throws -> Message<CardBalance>
}

extension WebVPNCardBalance {

    public func getWebVPNCardBalance(baseURL: URL? = nil) async throws -> Message<CardBalance> {
        let ywtbBase = try await resolveYWTBBase(baseURL: baseURL)
        let token = try await resolveYWTBToken(baseURL: ywtbBase)
        do {
            return try await requestCardBalance(baseURL: ywtbBase, token: token)
        } catch WebVPNCardBalanceParser.ParseError.invalidToken {
            // token 失效：清除缓存，重新走入口页获取一次
            await properties.remove(CCZUConstants.SSO.ywtbTokenPropertyKey)
            let refreshed = try await acquireYWTBToken(baseURL: ywtbBase)
            do {
                return try await requestCardBalance(baseURL: ywtbBase, token: refreshed)
            } catch WebVPNCardBalanceParser.ParseError.invalidToken(let message) {
                throw CCZUError.ssoLoginFailed(message)
            } catch WebVPNCardBalanceParser.ParseError.invalidPayload {
                throw CCZUError.invalidResponse
            }
        } catch WebVPNCardBalanceParser.ParseError.invalidPayload {
            throw CCZUError.invalidResponse
        }
    }

    // MARK: - 接口请求

    private func requestCardBalance(baseURL: URL, token: String) async throws -> Message<CardBalance> {
        let url = WebVPNCardBalanceParser.makeURL(
            path: CCZUConstants.WebVPN.ywtbCardBalancePath, baseURL: baseURL
        )
        let homeURL = baseURL.appendingPathComponent(CCZUConstants.WebVPN.ywtbHomePath)
        let headers: [String: String] = [
            "Accept": "application/json, text/javascript, */*; q=0.01",
            "Referer": homeURL.absoluteString,
            "X-Requested-With": "XMLHttpRequest",
            "token": token
        ]
        let (data, response) = try await post(url: url, headers: headers, body: nil)
        guard response.statusCode == 200 else {
            throw CCZUError.unknown("一卡通余额查询 HTTP 状态码: \(response.statusCode)")
        }
        let card = try WebVPNCardBalanceParser.parseCardBalance(from: data)
        return Message(status: 0, message: [card])
    }

    // MARK: - 会话与 token

    /// 确保已建立 SSO 会话，并解析一网通办基础地址
    private func resolveYWTBBase(baseURL: URL?) async throws -> URL {
        let savedType = await properties.get("SSOLoginConnectType")?.stringValue
        if savedType == nil {
            _ = try await ssoUniversalLogin()
        }
        if let baseURL { return baseURL }
        let connectType = await properties.get("SSOLoginConnectType")?.stringValue
        if connectType == SSOLoginConnectType.common.rawValue {
            return CCZUConstants.WebVPN.ywtbDirectBaseURL
        }
        return CCZUConstants.WebVPN.ywtbBaseURL
    }

    private func resolveYWTBToken(baseURL: URL) async throws -> String {
        if let cached = await properties.get(CCZUConstants.SSO.ywtbTokenPropertyKey)?.stringValue,
           !cached.isEmpty {
            return cached
        }
        return try await acquireYWTBToken(baseURL: baseURL)
    }

    /// 访问一网通办入口页，沿 302 链最终落到 `casToLogin.html?token=...` 后提取 token
    private func acquireYWTBToken(baseURL: URL) async throws -> String {
        let indexURL = baseURL.appendingPathComponent(CCZUConstants.WebVPN.ywtbIndexPath)
        var headers = CCZUConstants.defaultHeaders
        headers["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        headers["Referer"] = baseURL.absoluteString
        let (data, response) = try await get(url: indexURL, headers: headers)

        if let token = WebVPNCardBalanceParser.parseYWTBToken(from: response.url)
            ?? WebVPNCardBalanceParser.parseYWTBToken(from: response.value(forHTTPHeaderField: "Location")
                .flatMap { URL(string: $0, relativeTo: response.url) }) {
            await properties.set(CCZUConstants.SSO.ywtbTokenPropertyKey, value: .string(token))
            if let loginName = WebVPNCardBalanceParser.parseYWTBLoginName(from: response.url) {
                await properties.set("YWTBLoginName", value: .string(loginName))
            }
            return token
        }

        if let html = String(data: data, encoding: .utf8) {
            if let token = WebVPNCardBalanceParser.parseYWTBToken(fromHTML: html) {
                await properties.set(CCZUConstants.SSO.ywtbTokenPropertyKey, value: .string(token))
                return token
            }
            let lower = html.lowercased()
            if lower.contains("sso/login") || lower.contains("name=\"lt\"") || lower.contains("name='lt'") {
                throw CCZUError.notLoggedIn
            }
        }
        throw CCZUError.ssoLoginFailed("未获得一网通办 token，会话可能已失效")
    }
}

extension DefaultHTTPClient: WebVPNCardBalance {}
