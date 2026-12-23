import Foundation

/// WebVPN 教务系统「学分制选课课表」HTML 与 ASP.NET ScriptManager Delta 解析器
///
/// 解析对象为旧版 ASP.NET WebForms 页面 `~/web_jxrw/cx_kb_xsgrkb.aspx`：
/// - GET 页面包含 `__VIEWSTATE`、学期下拉框 `DDxq`、班级 `Txtbj`、姓名 `Txtxm`，
///   以及 `UpdatePanel1`（选课清单 `GVxkall`）与 `UpdatePanel4`（周课表 `GVxkkb`）。
/// - POST AJAX 查询返回 `|updatePanel|...` / `|hiddenField|...` 长度前缀分段格式。
public struct WebVPNClassScheduleParser {

    // MARK: - URL 与表单编码

    /// 构造课表页面 URL
    public static func makeScheduleURL(baseURL: URL) -> URL {
        baseURL.appendingPathComponent(CCZUConstants.WebVPN.classSchedulePath)
    }

    /// 构造 AJAX 查询 URL（WebVPN 代理下追加 `?enlink-vpn`）
    public static func makeQueryURL(scheduleURL: URL, baseURL: URL) -> URL {
        guard let host = baseURL.host?.lowercased(),
              host.contains("vpn") else { return scheduleURL }
        var components = URLComponents(url: scheduleURL, resolvingAgainstBaseURL: false)
        var items = components?.queryItems ?? []
        if !items.contains(where: { $0.name == CCZUConstants.WebVPN.enlinkQuery }) {
            items.append(URLQueryItem(name: CCZUConstants.WebVPN.enlinkQuery, value: nil))
        }
        components?.queryItems = items
        return components?.url ?? scheduleURL
    }

    /// 严格按 application/x-www-form-urlencoded 编码（RFC 3986 unreserved），
    /// 确保 `__VIEWSTATE` 中的 `+` / `/` / `=` 被编码为 `%2B` / `%2F` / `%3D`
    public static func encodeForm(_ fields: [(String, String)]) -> Data {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = fields.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }

    // MARK: - ScriptManager Delta 响应

    /// 解析 ASP.NET ScriptManager 异步回发响应。
    ///
    /// 格式：`1|#||4|<长度>|<类型>|<ID>|<内容>|<长度>|...`
    /// 其中内容长度为字符数，按长度精确切分可安全处理内容中包含 `|` 的情况。
    public static func parseDelta(_ body: String) -> WebVPNDeltaResponse {
        guard let headerRange = body.range(of: "|#||4|") else {
            return WebVPNDeltaResponse(
                panels: [:], hiddenFields: [:], formAction: nil, pageTitle: nil, asyncPostBackError: nil
            )
        }

        // 使用 Unicode 标量计数（等价于 .NET string.Length，且不会把 \r\n 合并为一个 Character）
        let scalars = Array(body.unicodeScalars)
        let barScalar = UnicodeScalar("|")
        var pos = body.unicodeScalars.distance(from: body.startIndex, to: headerRange.upperBound)
        var panels: [String: String] = [:]
        var hiddenFields: [String: String] = [:]
        var formAction: String?
        var pageTitle: String?
        var asyncPostBackError: String?
        var lastPos = -1

        func nextBar(from index: Int) -> Int? {
            guard index >= 0, index < scalars.count else { return nil }
            for i in index..<scalars.count where scalars[i] == barScalar { return i }
            return nil
        }

        while pos < scalars.count, pos != lastPos {
            lastPos = pos
            guard let lenBar = nextBar(from: pos),
                  let length = Int(String(String.UnicodeScalarView(scalars[pos..<lenBar]))), length >= 0 else { break }
            guard let typeBar = nextBar(from: lenBar + 1) else { break }
            let type = String(String.UnicodeScalarView(scalars[(lenBar + 1)..<typeBar]))
            guard let idBar = nextBar(from: typeBar + 1) else { break }
            let identifier = String(String.UnicodeScalarView(scalars[(typeBar + 1)..<idBar]))

            let contentStart = idBar + 1
            let contentEnd = min(contentStart + length, scalars.count)
            let content = String(String.UnicodeScalarView(scalars[contentStart..<contentEnd]))

            switch type {
            case "updatePanel":
                panels[identifier] = content
            case "hiddenField":
                hiddenFields[identifier] = content
            case "formAction":
                formAction = content
            case "pageTitle":
                pageTitle = content
            case "asyncPostBackError":
                asyncPostBackError = content
            default:
                break
            }

            pos = contentEnd
            if pos < scalars.count, scalars[pos] == barScalar { pos += 1 }
        }

        return WebVPNDeltaResponse(
            panels: panels,
            hiddenFields: hiddenFields,
            formAction: formAction,
            pageTitle: pageTitle,
            asyncPostBackError: asyncPostBackError
        )
    }

    // MARK: - GET 页面表单状态

    /// 从 GET 页面解析出 WebForms 隐藏字段、学期下拉框及查询条件
    public static func parseFormState(from html: String) -> WebVPNFormState {
        var inputAttributes: [[String: String]] = []
        let inputPattern = #"<input\b[^>]*>"#
        let attributePattern = #"([A-Za-z_:][A-Za-z0-9_:.-]*)\s*=\s*(?:["']([^"']*)["']|([^\s>]+))"#

        if let inputRegex = try? NSRegularExpression(pattern: inputPattern, options: .caseInsensitive),
           let attrRegex = try? NSRegularExpression(pattern: attributePattern, options: .caseInsensitive) {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            for match in inputRegex.matches(in: html, range: range) {
                let tag = (html as NSString).substring(with: match.range)
                inputAttributes.append(parseAttributes(tag, using: attrRegex))
            }
        }

        var hiddenFields: [String: String] = [:]
        for attrs in inputAttributes {
            guard let name = attrs["name"], !name.isEmpty,
                  attrs["type"]?.lowercased() == "hidden" else { continue }
            hiddenFields[name] = attrs["value"] ?? ""
        }

        func inputValue(_ name: String) -> String {
            for attrs in inputAttributes where attrs["name"] == name {
                return attrs["value"] ?? ""
            }
            return ""
        }

        var termOptions: [String] = []
        var selectedTerm: String?
        let selectPattern = #"<select\b[^>]*name=["']DDxq["'][^>]*>(.*?)</select>"#
        if let selectRegex = try? NSRegularExpression(
            pattern: selectPattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ), let selectMatch = selectRegex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)) {
            let selectHTML = (html as NSString).substring(with: selectMatch.range)
            let optionPattern = #"<option\b([^>]*)>"#
            let attrPattern = try? NSRegularExpression(pattern: attributePattern, options: .caseInsensitive)
            if let optionRegex = try? NSRegularExpression(pattern: optionPattern, options: .caseInsensitive) {
                let optionRange = NSRange(selectHTML.startIndex..<selectHTML.endIndex, in: selectHTML)
                for optionMatch in optionRegex.matches(in: selectHTML, range: optionRange) {
                    let attrsText = (selectHTML as NSString).substring(with: optionMatch.range(at: 1))
                    let attrs = attrPattern.map { parseAttributes(attrsText, using: $0) } ?? [:]
                    guard let value = attrs["value"], !value.isEmpty else { continue }
                    termOptions.append(value)
                    if attrs["selected"] != nil, selectedTerm == nil {
                        selectedTerm = value
                    }
                }
            }
        }

        let formAction = firstAttribute("action", inFormTagOf: html)

        return WebVPNFormState(
            hiddenFields: hiddenFields,
            termOptions: termOptions,
            selectedTerm: selectedTerm,
            className: decodeEntities(inputValue("Txtbj")).trimmingCharacters(in: .whitespacesAndNewlines),
            studentName: decodeEntities(inputValue("Txtxm")).trimmingCharacters(in: .whitespacesAndNewlines),
            formAction: formAction
        )
    }

    // MARK: - 选课清单

    /// 解析选课清单表格 `GVxkall`（UpdatePanel1）
    public static func parseSelectedCourses(from html: String) -> [WebVPNSelectedCourse] {
        let rows = parseTableRows(from: html, tableID: "GVxkall")
        var courses: [WebVPNSelectedCourse] = []

        for (rowIndex, cells) in rows.enumerated() {
            guard cells.count >= 8 else { continue }
            let code = cells[0].text
            let name = cells[1].text
            // 表头行为 "课程代码 / 课程名称 / ..."
            if code == "课程代码" || name == "课程名称" { continue }
            guard !code.isEmpty || !name.isEmpty else { continue }

            let planRowIndex: Int?
            if let raw = cells.last?.raw,
               let match = raw.range(of: #"Select\$(\d+)"#, options: .regularExpression) {
                let text = String(raw[match])
                planRowIndex = Int(text.replacingOccurrences(of: "Select$", with: ""))
            } else {
                planRowIndex = rowIndex > 0 ? rowIndex - 1 : nil
            }

            courses.append(WebVPNSelectedCourse(
                courseCode: code,
                courseName: name,
                courseModule: cells[2].text,
                category: cells[3].text,
                credits: Double(cells[4].text) ?? 0,
                teacher: cells[5].text,
                selectionCategory: cells[6].text,
                className: cells[7].text,
                planRowIndex: planRowIndex
            ))
        }
        return courses
    }

    // MARK: - 周课表矩阵

    /// 解析周课表原始文本矩阵 `GVxkkb`（UpdatePanel4），行 = 节次 1...12，列 = 星期一...星期日
    public static func parseWeekMatrix(from html: String) -> [[String]] {
        let rows = parseTableRows(from: html, tableID: "GVxkkb")
        var matrix: [[String]] = []

        for cells in rows {
            guard let slot = Int(cells.first?.text ?? ""), (1...12).contains(slot) else { continue }
            // 第一列为节次，随后依次为星期一至星期日（共 7 列）
            let dayCells = cells.dropFirst().prefix(7).map { $0.text }
            if dayCells.count == 7 {
                matrix.append(dayCells)
            }
        }
        return matrix
    }

    /// 解析周课表课程列表（已展开同一单元格中的多门课程）
    public static func parseWeekCells(from html: String) -> [WebVPNWeekCell] {
        let rows = parseTableRows(from: html, tableID: "GVxkkb")
        var result: [WebVPNWeekCell] = []

        for cells in rows {
            guard let slot = Int(cells.first?.text ?? ""), (1...12).contains(slot) else { continue }
            for (dayIndex, cell) in cells.dropFirst().prefix(7).enumerated() {
                result.append(contentsOf: parseCellEntries(cell.text, dayOfWeek: dayIndex + 1, timeSlot: slot))
            }
        }
        return result.sorted {
            $0.timeSlot != $1.timeSlot ? $0.timeSlot < $1.timeSlot : $0.dayOfWeek < $1.dayOfWeek
        }
    }

    /// 解析单个周课表单元格文本。
    ///
    /// 单元格格式为 `课程名 教室 起始周-结束周/`，多个课程以 `/` 分隔，例如：
    /// `"形势与政策(7) X立德楼8阶  7-8,/"`
    /// `"高等数学(一)(下) X立德楼1阶  4-15/"`
    public static func parseCellEntries(_ text: String, dayOfWeek: Int, timeSlot: Int) -> [WebVPNWeekCell] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "&nbsp;" else { return [] }

        var cells: [WebVPNWeekCell] = []
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)

        for part in parts {
            let segment = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !segment.isEmpty else { continue }
            let raw = segment + "/"

            let tokens = segment.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard !tokens.isEmpty else { continue }

            // 从后向前找出周次 token（如 "7-8,"、"4-15"、"1-16周"）
            var weekTokenIndex: Int?
            for index in stride(from: tokens.count - 1, through: 1, by: -1) {
                let candidate = tokens[index].trimmingCharacters(in: CharacterSet(charactersIn: ",，;:。"))
                if isNumericWeekToken(candidate) {
                    weekTokenIndex = index
                    break
                }
            }

            let name: String
            let location: String
            let weeks: [Int]

            if let weekIndex = weekTokenIndex {
                var weekSpec = tokens[weekIndex]
                var locationIndex = weekIndex - 1
                // 单/双周修饰词位于周次数字之前
                if locationIndex >= 1, tokens[locationIndex] == "单" || tokens[locationIndex] == "双" {
                    weekSpec = "\(tokens[locationIndex]) \(weekSpec)"
                    locationIndex -= 1
                }
                weeks = CalendarParser.parseWeeks(from: weekSpec)
                // 周次前一个 token 为上课地点，其余为课程名
                if locationIndex > 0 {
                    location = tokens[locationIndex].trimmingCharacters(in: CharacterSet(charactersIn: ",，;:。"))
                    name = tokens[..<locationIndex].joined(separator: " ")
                } else {
                    location = ""
                    name = tokens[0]
                }
            } else {
                weeks = []
                name = tokens[0]
                location = tokens.dropFirst().joined(separator: " ")
            }

            let cleanName = name.trimmingCharacters(in: CharacterSet(charactersIn: ",，;:。/"))
            guard !cleanName.isEmpty else { continue }

            cells.append(WebVPNWeekCell(
                name: cleanName,
                location: location,
                weeks: weeks,
                raw: raw,
                dayOfWeek: dayOfWeek,
                timeSlot: timeSlot
            ))
        }
        return cells
    }

    /// 判断 token 是否为数字周次描述（如 "7-8,"、"4-15"、"1-16周"）
    private static func isNumericWeekToken(_ token: String) -> Bool {
        let base = token.trimmingCharacters(in: CharacterSet(charactersIn: ",，;:。周"))
        return !base.isEmpty && base.range(of: "^[0-9][0-9,-]*$", options: .regularExpression) != nil
    }

    // MARK: - 表格通用解析

    struct TableCell {
        let text: String
        let raw: String
    }

    static func parseTableRows(from html: String, tableID: String) -> [[TableCell]] {
        let tablePattern = #"<table\b[^>]*\bid=["']\#(tableID)["'][^>]*>(.*?)</table>"#
        guard let tableRegex = try? NSRegularExpression(
            pattern: tablePattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ), let tableMatch = tableRegex.firstMatch(
            in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)
        ) else { return [] }

        let tableHTML = (html as NSString).substring(with: tableMatch.range(at: 1))
        let rowPattern = #"<tr\b[^>]*>(.*?)</tr>"#
        let cellPattern = #"<t[dh]\b[^>]*>(.*?)</t[dh]>"#
        guard let rowRegex = try? NSRegularExpression(
            pattern: rowPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]
        ), let cellRegex = try? NSRegularExpression(
            pattern: cellPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return [] }

        var rows: [[TableCell]] = []
        let tableRange = NSRange(tableHTML.startIndex..<tableHTML.endIndex, in: tableHTML)
        for rowMatch in rowRegex.matches(in: tableHTML, range: tableRange) {
            let rowHTML = (tableHTML as NSString).substring(with: rowMatch.range(at: 1))
            var cells: [TableCell] = []
            let rowRange = NSRange(rowHTML.startIndex..<rowHTML.endIndex, in: rowHTML)
            for cellMatch in cellRegex.matches(in: rowHTML, range: rowRange) {
                let raw = (rowHTML as NSString).substring(with: cellMatch.range(at: 1))
                let text = stripTags(raw)
                cells.append(TableCell(text: text, raw: raw))
            }
            if !cells.isEmpty { rows.append(cells) }
        }
        return rows
    }

    static func stripTags(_ html: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: []) else { return html }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        let stripped = regex.stringByReplacingMatches(in: html, range: range, withTemplate: "")
        return decodeEntities(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 解码常见 HTML 实体（&nbsp;、&amp;、&#39; 等）
    public static func decodeEntities(_ text: String) -> String {
        var result = text
        let named: [String: String] = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
            "&quot;": "\"", "&apos;": "'", "&#39;": "'", "&mdash;": "—"
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }

        // 数字实体 &#123; / &#x1F;
        guard let regex = try? NSRegularExpression(pattern: #"&#(x[0-9a-fA-F]+|\d+);"#) else { return result }
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
        for match in matches.reversed() {
            let full = (result as NSString).substring(with: match.range)
            let codePart = (result as NSString).substring(with: match.range(at: 1))
            let code: Int? = codePart.hasPrefix("x") || codePart.hasPrefix("X")
                ? Int(codePart.dropFirst(), radix: 16)
                : Int(codePart)
            if let code, let scalar = UnicodeScalar(code) {
                result = result.replacingOccurrences(of: full, with: String(scalar))
            }
        }
        return result
    }

    // MARK: - HTML 属性解析

    private static func parseAttributes(_ text: String, using regex: NSRegularExpression) -> [String: String] {
        var attrs: [String: String] = [:]
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let nsText = text as NSString
        for match in regex.matches(in: text, range: range) {
            let name = nsText.substring(with: match.range(at: 1)).lowercased()
            let quoted = match.range(at: 2)
            let unquoted = match.range(at: 3)
            let valueRange = quoted.location != NSNotFound ? quoted : unquoted
            attrs[name] = valueRange.location == NSNotFound ? "" : nsText.substring(with: valueRange)
        }
        return attrs
    }

    private static func firstAttribute(_ attribute: String, inFormTagOf html: String) -> String? {
        let pattern = #"<form\b[^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
        else { return nil }
        let tag = (html as NSString).substring(with: match.range)
        let attrPattern = #"\#(attribute)\s*=\s*["']([^"']*)["']"#
        guard let attrRegex = try? NSRegularExpression(pattern: attrPattern, options: .caseInsensitive),
              let attrMatch = attrRegex.firstMatch(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag))
        else { return nil }
        return (tag as NSString).substring(with: attrMatch.range(at: 1))
    }
}
