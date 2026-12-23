import Foundation

/// WebVPN 教务系统学生数据解析器
///
/// 覆盖 SSO / WebVPN 方式下的四类旧版 ASP.NET WebForms 页面：
/// - 成绩查询：`~/web_cjgl/cx_cj_xh.aspx`（表格 `gvcj1`）
/// - 学生信息：`~/web_xjgl/xjgl_wh_tj_xsxx.aspx`（`Txt*` 输入框）
/// - 考试安排入口：`~/web_ksgl/ksgl_ksapcx_xhfs.aspx`
/// - 考试安排结果：`~/web_ksgl1/ksgl_ksapcx_xh.aspx`（Delta `UpdatePanel2` 内表格 `GVkssj`）
///
/// 解析结果统一映射到 `CourseGrade` / `StudentBasicInfo` / `ExamArrangement` /
/// `StudentPoint`，与 `JwqywxApplication` 的数据模型保持一致。
public struct WebVPNAcademicParser {

    // MARK: - 路径常量

    public static let gradesPath = "/web_cjgl/cx_cj_xh.aspx"
    public static let studentInfoPath = "/web_xjgl/xjgl_wh_tj_xsxx.aspx"
    public static let examEntryPath = "/web_ksgl/ksgl_ksapcx_xhfs.aspx"

    // MARK: - URL 构造

    /// 构造教务页面 URL
    public static func makePageURL(path: String, baseURL: URL) -> URL {
        baseURL.appendingPathComponent(path)
    }

    /// 构造 AJAX 查询 URL（WebVPN 代理下追加 `?enlink-vpn`，保留原有查询参数）
    public static func makeQueryURL(pageURL: URL, baseURL: URL) -> URL {
        WebVPNClassScheduleParser.makeQueryURL(scheduleURL: pageURL, baseURL: baseURL)
    }

    // MARK: - 成绩查询

    /// 解析成绩查询页 GET 状态（隐藏字段、学期下拉框、默认成绩、绩点）
    public static func parseGradePage(from html: String) -> WebVPNGradePageState {
        let inputValues = parseInputValues(from: html)
        let hiddenFields = parseHiddenFields(from: html)
        let terms = parseSelectOptions(named: "DDxq", from: html)

        return WebVPNGradePageState(
            hiddenFields: hiddenFields,
            termOptions: terms.options,
            selectedTerm: terms.selected,
            formAction: parseFormAction(from: html),
            grades: parseGradeRows(from: html),
            averageGradePoint: inputValues["Txtjd"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            totalCredits: inputValues["Txtzxf"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
    }

    /// 解析成绩表 `gvcj1`
    ///
    /// 列顺序：学号 / 姓名 / 学期 / 课程名称 / 类别 / 学分 / 成绩 / 考试性质 / 绩点 / 课程代码 / 学时
    public static func parseGradeRows(from html: String) -> [CourseGrade] {
        let rows = WebVPNClassScheduleParser.parseTableRows(from: html, tableID: "gvcj1")
        var grades: [CourseGrade] = []

        for cells in rows {
            guard cells.count >= 11 else { continue }
            let studentId = cells[0].text
            let studentName = cells[1].text
            // 表头行
            if studentId == "学号" || (studentId.isEmpty && studentName == "姓名") { continue }
            guard !studentId.isEmpty || !studentName.isEmpty || !cells[3].text.isEmpty else { continue }

            let rawGrade = cells[6].text
            grades.append(CourseGrade(
                classId: "",
                className: "",
                studentId: studentId,
                studentName: studentName,
                courseId: cells[9].text,
                courseName: cells[3].text,
                term: Int(cells[2].text) ?? 0,
                courseType: "",
                courseTypeName: cells[4].text,
                courseHours: Int(parseDouble(cells[10].text) ?? 0),
                courseCredits: parseDouble(cells[5].text) ?? 0,
                teacherName: "",
                isExamType: 0,
                examType: cells[7].text,
                examGrade: rawGrade,
                ident: grades.count + 1,
                grade: parseDouble(rawGrade) ?? 0,
                gradePoints: parseDouble(cells[8].text) ?? 0
            ))
        }
        return grades
    }

    /// 解析成绩页中的平均学分绩点（`Txtjd`）
    public static func parseAverageGradePoint(from html: String) -> Double? {
        let values = parseInputValues(from: html)
        guard let raw = values["Txtjd"] else { return nil }
        return parseDouble(raw)
    }

    // MARK: - 学生信息

    /// 解析学生信息页 `xjgl_wh_tj_xsxx.aspx`，映射为 `StudentBasicInfo`
    ///
    /// 说明：该页面不提供 `xbdm`（学生类别代码）、校区、宿舍、`xsid` 等字段，
    /// 对应属性保留为空字符串，保持与 jwqywx 模型结构一致。
    public static func parseStudentBasicInfo(from html: String) -> StudentBasicInfo {
        let values = parseInputValues(from: html)
        func value(_ key: String) -> String {
            (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let phone = value("Txttel2").isEmpty ? value("Txtlxdh") : value("Txttel2")

        return StudentBasicInfo(
            name: value("Txtxm"),
            major: value("Txtzymc"),
            genderCode: "",
            phone: phone,
            birthday: value("Txtcsny"),
            className: value("Txtbj"),
            studentId: "",
            collegeName: value("Txtxbmc"),
            gender: value("Txtxb"),
            grade: Int(value("Txtnj")) ?? 0,
            campus: "",
            majorCode: value("Txtzydm"),
            classCode: value("Txtbh"),
            studyLength: value("Txtxz"),
            studentStatus: value("Txtxjqk"),
            studentNumber: value("Txtxh"),
            dormitoryNumber: ""
        )
    }

    // MARK: - 考试安排

    /// 解析考试安排入口页（学期 / 考试类型下拉框、隐藏字段）
    public static func parseExamEntryPage(from html: String) -> WebVPNExamEntryState {
        let hiddenFields = parseHiddenFields(from: html)
        let terms = parseSelectOptions(named: "DDxq", from: html)
        let examTypes = parseSelectOptions(named: "DDlb", from: html)

        return WebVPNExamEntryState(
            hiddenFields: hiddenFields,
            termOptions: terms.options,
            examTypeOptions: examTypes.options,
            selectedTerm: terms.selected ?? terms.options.first?.value,
            selectedExamType: examTypes.selected ?? examTypes.options.first?.value,
            formAction: parseFormAction(from: html)
        )
    }

    /// 解析考试安排查询页 GET 状态
    public static func parseExamQueryPage(from html: String) -> WebVPNExamQueryState {
        let values = parseInputValues(from: html)
        return WebVPNExamQueryState(
            hiddenFields: parseHiddenFields(from: html),
            formAction: parseFormAction(from: html),
            examType: values["Txtlb"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            term: values["Txtxq"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
    }

    /// 解析考试安排表 `GVkssj`
    ///
    /// 列顺序：校区 / 课程代码 / 课程名称 / 考试班级 / 考试时间 / 考试地点 / 备注 / 类型
    public static func parseExamRows(
        from html: String,
        term: String,
        examType: String,
        studentNumber: String
    ) -> [ExamArrangement] {
        let rows = WebVPNClassScheduleParser.parseTableRows(from: html, tableID: "GVkssj")
        var exams: [ExamArrangement] = []

        func nonEmpty(_ text: String) -> String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        for cells in rows {
            guard cells.count >= 8 else { continue }
            let campus = cells[0].text
            let courseName = cells[2].text
            if campus == "校区" || (campus.isEmpty && courseName == "课程名称") { continue }
            guard !courseName.isEmpty || !cells[1].text.isEmpty else { continue }

            let className = cells[3].text
            let resolvedExamType = nonEmpty(cells[7].text) ?? examType

            exams.append(ExamArrangement(
                id: exams.count + 1,
                courseId: cells[1].text,
                courseName: courseName,
                courseCode: cells[1].text,
                classId: "",
                className: className,
                studentId: studentNumber,
                studentName: "",
                examLocation: nonEmpty(cells[5].text),
                examTime: nonEmpty(cells[4].text),
                examType: resolvedExamType,
                studyType: "",
                campus: campus,
                remark: nonEmpty(cells[6].text),
                week: nil,
                startSlot: nil,
                endSlot: nil,
                term: term,
                examDayInfo: nil,
                isActive: 1,
                examSeat: nil,
                classNumber: "",
                teacherRoomId: 0,
                startTeacherSlot: nil,
                endTeacherSlot: nil,
                classShortName: className
            ))
        }
        return exams
    }

    // MARK: - 通用 HTML 解析

    /// 解析页面所有 `<input>` 的 name → value（包含 disabled/readonly 输入框）
    public static func parseInputValues(from html: String) -> [String: String] {
        var values: [String: String] = [:]
        for (name, attrs) in inputAttributes(from: html) where !name.isEmpty {
            values[name] = WebVPNClassScheduleParser.decodeEntities(attrs["value"] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // textarea 内容（学生信息页的 Txtkccj/Txtjlcf 等）
        let textareaPattern = #"<textarea\b([^>]*)>(.*?)</textarea>"#
        if let regex = try? NSRegularExpression(
            pattern: textareaPattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            for match in regex.matches(in: html, range: range) {
                let attrsText = (html as NSString).substring(with: match.range(at: 1))
                guard let name = firstAttribute(named: "name", in: attrsText) else { continue }
                let content = (html as NSString).substring(with: match.range(at: 2))
                values[name] = WebVPNClassScheduleParser.decodeEntities(content)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return values
    }

    /// 解析页面隐藏字段（`<input type="hidden">`）
    public static func parseHiddenFields(from html: String) -> [String: String] {
        var hidden: [String: String] = [:]
        for (name, attrs) in inputAttributes(from: html) where !name.isEmpty {
            guard attrs["type"]?.lowercased() == "hidden" else { continue }
            hidden[name] = attrs["value"] ?? ""
        }
        return hidden
    }

    /// 解析下拉框选项及当前选中值（未显式 selected 时返回 nil）
    public static func parseSelectOptions(
        named name: String,
        from html: String
    ) -> (options: [WebVPNSelectOption], selected: String?) {
        let pattern = #"<select\b[^>]*\bname=["']\#(NSRegularExpression.escapedPattern(for: name))["'][^>]*>(.*?)</select>"#
        guard let selectRegex = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ), let selectMatch = selectRegex.firstMatch(
            in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)
        ) else {
            return ([], nil)
        }

        let selectHTML = (html as NSString).substring(with: selectMatch.range(at: 1))
        let optionPattern = #"<option\b([^>]*)>(.*?)</option>"#
        guard let optionRegex = try? NSRegularExpression(
            pattern: optionPattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return ([], nil) }

        var options: [WebVPNSelectOption] = []
        var selected: String?
        let range = NSRange(selectHTML.startIndex..<selectHTML.endIndex, in: selectHTML)
        for match in optionRegex.matches(in: selectHTML, range: range) {
            let attrsText = (selectHTML as NSString).substring(with: match.range(at: 1))
            let titleRaw = (selectHTML as NSString).substring(with: match.range(at: 2))
            let title = WebVPNClassScheduleParser.stripTags(titleRaw)
            let value = firstAttribute(named: "value", in: attrsText) ?? title
            guard !value.isEmpty || !title.isEmpty else { continue }
            options.append(WebVPNSelectOption(value: value, title: title))
            if selected == nil, attrsText.range(of: #"\bselected\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                selected = value
            }
        }
        return (options, selected)
    }

    /// 解析 `<form action="...">`
    public static func parseFormAction(from html: String) -> String? {
        guard let formRegex = try? NSRegularExpression(
            pattern: #"<form\b[^>]*>"#, options: .caseInsensitive
        ), let formMatch = formRegex.firstMatch(
            in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)
        ) else { return nil }
        let formTag = (html as NSString).substring(with: formMatch.range)
        return firstAttribute(named: "action", in: formTag)
    }

    // MARK: - 数值解析

    /// 将用户传入的学期 / 考试类型解析为下拉框实际提交值（支持按 value 或 title 匹配）
    public static func resolveOptionValue(_ raw: String, options: [WebVPNSelectOption]) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = options.first(where: { $0.value == trimmed || $0.title == trimmed }) {
            return match.value
        }
        return trimmed
    }

    /// 解析数值文本（空串 / `&nbsp;` 等返回 nil）
    public static func parseDouble(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    // MARK: - 内部 HTML 属性工具

    private static func inputAttributes(from html: String) -> [(name: String, attrs: [String: String])] {
        let inputPattern = #"<input\b[^>]*>"#
        let attributePattern = #"([A-Za-z_:][A-Za-z0-9_:.-]*)\s*=\s*(?:["']([^"']*)["']|([^\s>]+))"#
        guard let inputRegex = try? NSRegularExpression(pattern: inputPattern, options: .caseInsensitive),
              let attrRegex = try? NSRegularExpression(pattern: attributePattern, options: .caseInsensitive)
        else { return [] }

        var result: [(String, [String: String])] = []
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in inputRegex.matches(in: html, range: range) {
            let tag = (html as NSString).substring(with: match.range)
            // 去掉标签名本身，避免把 <input name=...> 误识别为属性
            let attrsText = tag.hasPrefix("<") ? String(tag.dropFirst()) : tag
            let attrs = parseAttributes(attrsText, using: attrRegex)
            if let name = attrs["name"], !name.isEmpty {
                result.append((name, attrs))
            }
        }
        return result
    }

    private static func parseAttributes(
        _ text: String,
        using regex: NSRegularExpression
    ) -> [String: String] {
        var attrs: [String: String] = [:]
        let nsText = text as NSString
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in regex.matches(in: text, range: range) {
            let name = nsText.substring(with: match.range(at: 1)).lowercased()
            let quoted = match.range(at: 2)
            let unquoted = match.range(at: 3)
            let valueRange = quoted.location != NSNotFound ? quoted : unquoted
            attrs[name] = valueRange.location == NSNotFound ? "" : nsText.substring(with: valueRange)
        }
        return attrs
    }

    private static func firstAttribute(named name: String, in tag: String) -> String? {
        let pattern = #"\b\#(NSRegularExpression.escapedPattern(for: name))\s*=\s*(?:["']([^"']*)["']|([^\s>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag))
        else { return nil }
        let quoted = match.range(at: 1)
        let range = quoted.location != NSNotFound ? quoted : match.range(at: 2)
        guard range.location != NSNotFound else { return nil }
        return (tag as NSString).substring(with: range)
    }
}
