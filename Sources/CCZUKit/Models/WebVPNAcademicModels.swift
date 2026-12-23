import Foundation

// MARK: - 下拉选项

/// ASP.NET WebForms 下拉框中的一个选项
public struct WebVPNSelectOption: Sendable, Equatable {
    public let value: String
    public let title: String

    public init(value: String, title: String) {
        self.value = value
        self.title = title
    }
}

// MARK: - 成绩查询页（cx_cj_xh.aspx）

/// 成绩查询页 GET 表单状态（成绩查询 / 学分绩点共用）
public struct WebVPNGradePageState: Sendable {
    public let hiddenFields: [String: String]
    public let termOptions: [WebVPNSelectOption]
    public let selectedTerm: String?
    public let formAction: String?
    /// 页面默认展示的成绩（GET 页面为全部成绩）
    public let grades: [CourseGrade]
    /// 平均学分绩点（`Txtjd`），如 "3.40"
    public let averageGradePoint: String
    /// 已获总学分（`Txtzxf`），如 "126.50"
    public let totalCredits: String

    public var viewState: String { hiddenFields["__VIEWSTATE"] ?? "" }
    public var viewStateGenerator: String { hiddenFields["__VIEWSTATEGENERATOR"] ?? "" }
}

// MARK: - 考试安排入口页（ksgl_ksapcx_xhfs.aspx）

/// 考试安排入口页 GET 状态
public struct WebVPNExamEntryState: Sendable {
    public let hiddenFields: [String: String]
    public let termOptions: [WebVPNSelectOption]
    public let examTypeOptions: [WebVPNSelectOption]
    public let selectedTerm: String?
    public let selectedExamType: String?
    public let formAction: String?

    public var viewState: String { hiddenFields["__VIEWSTATE"] ?? "" }
    public var viewStateGenerator: String { hiddenFields["__VIEWSTATEGENERATOR"] ?? "" }
}

// MARK: - 考试安排查询页（ksgl_ksapcx_xh.aspx）

/// 考试安排查询页 GET 状态
public struct WebVPNExamQueryState: Sendable {
    public let hiddenFields: [String: String]
    public let formAction: String?
    public let examType: String
    public let term: String

    public var viewState: String { hiddenFields["__VIEWSTATE"] ?? "" }
    public var viewStateGenerator: String { hiddenFields["__VIEWSTATEGENERATOR"] ?? "" }
}
