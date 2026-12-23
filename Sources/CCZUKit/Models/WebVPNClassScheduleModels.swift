import Foundation

// MARK: - 选课清单（UpdatePanel1 / GVxkall）

/// 学分制选课课表页面上方「选课清单」中的一门课程
public struct WebVPNSelectedCourse: Sendable, Equatable {
    /// 课程代码，如 "4A151063"
    public let courseCode: String
    /// 课程名称，如 "问题求解与程序设计(上)"
    public let courseName: String
    /// 课程模块，如 "计算机应用方向"（可能为空）
    public let courseModule: String
    /// 类别，如 "B1"、"S"、"A1"
    public let category: String
    /// 学分
    public let credits: Double
    /// 上课教师（可能含联系电话，或为空）
    public let teacher: String
    /// 选课类别，如 "正常修读"、"辅导重修"、"跟班重修"、"公共选修"
    public let selectionCategory: String
    /// 上课班级，如 "计算机231"
    public let className: String
    /// 授课计划按钮对应的 GridView 行号（__doPostBack('GVxkall','Select$N')）
    public let planRowIndex: Int?

    public init(
        courseCode: String,
        courseName: String,
        courseModule: String,
        category: String,
        credits: Double,
        teacher: String,
        selectionCategory: String,
        className: String,
        planRowIndex: Int? = nil
    ) {
        self.courseCode = courseCode
        self.courseName = courseName
        self.courseModule = courseModule
        self.category = category
        self.credits = credits
        self.teacher = teacher
        self.selectionCategory = selectionCategory
        self.className = className
        self.planRowIndex = planRowIndex
    }
}

// MARK: - 周课表单元格（UpdatePanel4 / GVxkkb）

/// 周课表矩阵中单个单元格内解析出的一门课程安排
public struct WebVPNWeekCell: Sendable, Equatable {
    /// 课程名称，如 "形势与政策(7)"
    public let name: String
    /// 上课地点，如 "X立德楼8阶"
    public let location: String
    /// 上课周次，如 [7, 8]
    public let weeks: [Int]
    /// 单元格原始文本，如 "形势与政策(7) X立德楼8阶  7-8,/"
    public let raw: String
    /// 星期（1 = 星期一 ... 7 = 星期日）
    public let dayOfWeek: Int
    /// 节次（1 ... 12）
    public let timeSlot: Int

    public init(
        name: String,
        location: String,
        weeks: [Int],
        raw: String,
        dayOfWeek: Int,
        timeSlot: Int
    ) {
        self.name = name
        self.location = location
        self.weeks = weeks
        self.raw = raw
        self.dayOfWeek = dayOfWeek
        self.timeSlot = timeSlot
    }

    /// 转换为现有的 `ParsedCourse` 模型，便于与 `CalendarParser` 生态对接
    public func toParsedCourse() -> ParsedCourse {
        ParsedCourse(
            name: name,
            teacher: "",
            location: location,
            weeks: weeks,
            dayOfWeek: dayOfWeek,
            timeSlot: timeSlot
        )
    }
}

// MARK: - 完整课表结果

/// WebVPN 教务系统「学分制选课课表」完整读取结果
public struct WebVPNClassScheduleResult: Sendable {
    /// 查询的学期，如 "26-27-1"
    public let term: String
    /// 查询的班级，如 "计算机231"
    public let className: String
    /// 查询的姓名，如 "李思雨"
    public let studentName: String
    /// 下拉框中全部可选学期
    public let availableTerms: [String]
    /// 选课清单（UpdatePanel1）
    public let selectedCourses: [WebVPNSelectedCourse]
    /// 周课表课程列表（UpdatePanel4，已按节次与星期展开）
    public let weekCells: [WebVPNWeekCell]
    /// 周课表原始矩阵（行 = 节次 1...12，列 = 星期一...星期日）
    public let weekMatrix: [[String]]
    /// 最新 __VIEWSTATE（可用于后续 POST，如查询授课计划）
    public let viewState: String
    /// 最新 __VIEWSTATEGENERATOR
    public let viewStateGenerator: String

    public init(
        term: String,
        className: String,
        studentName: String,
        availableTerms: [String],
        selectedCourses: [WebVPNSelectedCourse],
        weekCells: [WebVPNWeekCell],
        weekMatrix: [[String]],
        viewState: String,
        viewStateGenerator: String
    ) {
        self.term = term
        self.className = className
        self.studentName = studentName
        self.availableTerms = availableTerms
        self.selectedCourses = selectedCourses
        self.weekCells = weekCells
        self.weekMatrix = weekMatrix
        self.viewState = viewState
        self.viewStateGenerator = viewStateGenerator
    }

    /// 将周课表课程转换成 `ParsedCourse` 列表
    public var parsedCourses: [ParsedCourse] {
        weekCells.map { $0.toParsedCourse() }
    }
}

// MARK: - 页面与 Delta 解析中间结构

/// 从 GET 页面解析出的 ASP.NET WebForms 表单状态
public struct WebVPNFormState: Sendable {
    public let hiddenFields: [String: String]
    public let termOptions: [String]
    public let selectedTerm: String?
    public let className: String
    public let studentName: String
    public let formAction: String?

    public var viewState: String { hiddenFields["__VIEWSTATE"] ?? "" }
    public var viewStateGenerator: String {
        hiddenFields["__VIEWSTATEGENERATOR"] ?? CCZUConstants.WebVPN.viewStateGenerator
    }
}

/// ASP.NET ScriptManager Delta 响应解析结果
public struct WebVPNDeltaResponse: Sendable {
    /// updatePanel 分段，键为 panel ID（如 "UpdatePanel1"、"UpdatePanel4"）
    public let panels: [String: String]
    /// hiddenField 分段，键为字段名（如 "__VIEWSTATE"）
    public let hiddenFields: [String: String]
    /// 表单 action
    public let formAction: String?
    /// 页面标题
    public let pageTitle: String?
    /// 异步回发错误信息（存在则说明查询失败）
    public let asyncPostBackError: String?

    public var isEmpty: Bool { panels.isEmpty && hiddenFields.isEmpty }
}
