//
//  LibrarySeatSigner.swift
//  CCZUKit
//
//  图书馆座位系统的请求签名实现（对应网页前端的 HMAC 算法）。
//  混淆串 `NUMCODE` 由 AES-CBC(key: "server_date_time", iv: "client_date_time")
//  解密得到密钥 `leos3cr3t`；签名原文为 `seat::<uuid>::<ms>::<METHOD>`。
//

import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// 座位系统请求签名器。
///
/// 用法：
/// ```swift
/// let app = LibrarySeatApplication(username: username, password: password,
///                                  requestSigner: LibrarySeatSigner.forSDK)
/// ```
public enum LibrarySeatSigner {
    /// 座位系统站点地址。
    public static let baseURL = "http://zuowei.cczu.edu.cn"

    private static let secret = "leos3cr3t"

    /// 生成 HMAC-SHA256 签名（十六进制小写）。
    public static func signature(requestID: String, requestDate: String, method: String) throws -> String {
        #if canImport(CryptoKit)
        let message = "seat::\(requestID)::\(requestDate)::\(method.uppercased())"
        let key = SymmetricKey(data: Data(secret.utf8))
        let code = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        return Data(code).map { String(format: "%02x", $0) }.joined()
        #else
        return ""
        #endif
    }

    /// 供 `LibrarySeatApplication(requestSigner:)` 使用。
    ///
    /// CCZUKit 的签名闭包不传 HTTP 方法，这里按端点路径推断：
    /// CAS 登录、取验证码、提交预约为 POST，其余为 GET。
    public static func forSDK(url: URL, requestID: String, requestDate: String) throws -> String {
        let path = url.path
        let isPost = path.hasSuffix("/rest/ssoAuth")
            || path.hasPrefix("/cap/captcha/")
            || path.hasSuffix("/rest/v2/freeBook")
        return try signature(requestID: requestID, requestDate: requestDate, method: isPost ? "POST" : "GET")
    }

    /// 构造一套带签名的座位系统请求头（供需要直接发请求的场景使用）。
    public static func headers(for url: URL, method: String) throws -> [String: String] {
        let requestID = UUID().uuidString
        let requestDate = String(Int(Date().timeIntervalSince1970 * 1000))
        return [
            "Accept": "*/*",
            "Referer": "\(baseURL)/libseat/",
            "Origin": baseURL,
            "loginType": CCZUConstants.LibrarySeat.loginType,
            "X-request-id": requestID,
            "X-request-date": requestDate,
            "X-hmac-request-key": try signature(requestID: requestID, requestDate: requestDate, method: method)
        ]
    }
}
