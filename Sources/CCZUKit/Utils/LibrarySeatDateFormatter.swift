//
//  LibrarySeatDateFormatter.swift
//  CCZUKit
//
//  座位系统使用的日期格式工具。
//

import Foundation

public enum LibrarySeatDateFormatter {
    /// 将 Date 转为座位系统使用的 `yyyy-MM-dd`。
    public static func string(from date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
