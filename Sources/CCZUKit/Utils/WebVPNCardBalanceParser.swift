import Foundation

/// 一网通办一卡通数据解析器
///
/// - `syykt` 响应：`{"code":"200","data":{"num1":{"num":"88.50","url":"..."},"num2":{...},"num3":{...}}}`
/// - 登录 token：`casToLogin.html?token=cas_userCache:<uuid>&zh=<学号>&url=/pc/index.html`
public struct WebVPNCardBalanceParser {

    // MARK: - 错误

    public enum ParseError: Error, Equatable, Sendable {
        /// 接口返回业务错误（code != 200，常见为 token 失效）
        case invalidToken(String)
        /// 响应结构不符合预期
        case invalidPayload
    }

    // MARK: - 响应模型

    private struct Envelope: Decodable {
        let code: String
        let msg: String?
        let data: Payload?

        enum CodingKeys: String, CodingKey {
            case code, msg, data
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let string = try? container.decode(String.self, forKey: .code) {
                code = string
            } else if let int = try? container.decode(Int.self, forKey: .code) {
                code = String(int)
            } else {
                code = ""
            }
            msg = try? container.decode(String.self, forKey: .msg)
            data = try? container.decode(Payload.self, forKey: .data)
        }
    }

    private struct Payload: Decodable {
        let num1: Item?
        let num2: Item?
        let num3: Item?
    }

    private struct Item: Decodable {
        let num: String?
        let title: String?
        let url: String?

        enum CodingKeys: String, CodingKey {
            case num, title, url
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let string = try? container.decode(String.self, forKey: .num) {
                num = string
            } else if let double = try? container.decode(Double.self, forKey: .num) {
                num = String(double)
            } else {
                num = nil
            }
            title = try? container.decode(String.self, forKey: .title)
            url = try? container.decode(String.self, forKey: .url)
        }
    }

    // MARK: - URL 构造

    /// 构造一网通办接口 URL（WebVPN 代理下追加 `?enlink-vpn`）
    public static func makeURL(path: String, baseURL: URL) -> URL {
        let url = baseURL.appendingPathComponent(path)
        return WebVPNClassScheduleParser.makeQueryURL(scheduleURL: url, baseURL: baseURL)
    }

    // MARK: - 一卡通数据解析

    /// 解析 `syykt` 响应，映射为 `CardBalance`
    public static func parseCardBalance(from data: Data) throws -> CardBalance {
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw ParseError.invalidPayload
        }
        if envelope.code != "200" {
            throw ParseError.invalidToken(envelope.msg ?? "一卡通数据查询失败（code: \(envelope.code)）")
        }
        guard let payload = envelope.data else {
            throw ParseError.invalidPayload
        }
        let detailURL = payload.num1?.url?.trimmingCharacters(in: .whitespacesAndNewlines)
        return CardBalance(
            balance: parseDouble(payload.num1?.num),
            monthlyConsumption: parseDouble(payload.num2?.num),
            totalAssets: parseDouble(payload.num3?.num),
            detailURL: (detailURL?.isEmpty ?? true) ? nil : detailURL
        )
    }

    /// 解析 `syykt` 响应文本
    public static func parseCardBalance(fromJSON json: String) throws -> CardBalance {
        try parseCardBalance(from: Data(json.utf8))
    }

    // MARK: - Token 解析

    /// 从 `casToLogin.html?token=...&zh=...` 跳转地址中提取一网通办 token
    public static func parseYWTBToken(from url: URL?) -> String? {
        parseQueryValue(named: "token", from: url)
    }

    /// 从 `casToLogin.html?token=...&zh=...` 跳转地址中提取学号（zh）
    public static func parseYWTBLoginName(from url: URL?) -> String? {
        parseQueryValue(named: "zh", from: url)
    }

    /// 从 HTML 文本中兜底提取 `casToLogin.html?...token=...` 链接
    public static func parseYWTBToken(fromHTML html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"casToLogin\.html\?[^"'\s]*?token=([^&"'\s]+)"#
        ),
        let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
        match.numberOfRanges > 1 else {
            return nil
        }
        return (html as NSString).substring(with: match.range(at: 1)).removingPercentEncoding
    }

    // MARK: - 辅助

    private static func parseQueryValue(named name: String, from url: URL?) -> String? {
        guard let url,
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == name })?.value,
              !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func parseDouble(_ raw: String?) -> Double {
        guard let raw else { return 0 }
        let cleaned = raw
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(cleaned) ?? 0
    }
}
