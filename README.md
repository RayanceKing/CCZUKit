# CCZUKit

<div align="center">
  <h3>常州大学 API 客户端 Swift Package</h3>
  <img src="https://img.shields.io/badge/Swift-5.9+-orange" alt="Swift">
  <img src="https://img.shields.io/badge/Platform-iOS%20%7C%20macOS%20%7C%20watchOS%20%7C%20tvOS-lightgrey" alt="Platform">
  <img src="https://img.shields.io/badge/License-MIT-blue" alt="License">
</div>

## 简介

CCZUKit 是常州大学官方服务的 Swift 客户端库,提供了便捷的 API 访问接口。本项目是 Rust 版本 [cczuni](https://github.com/CCZU-OSSA/cczuni) 的 Swift 重写版本,专为 Apple 平台优化。

## 特性

- ✅ **SSO 统一登录** - 一网通办 CAS 统一认证，支持普通模式和 WebVPN 模式（与图书馆选座共用 `ssoLogin`）
- ✅ **教务企业微信** - 成绩、课表、考试、学分绩点、学生信息查询
- ✅ **课表解析** - 自动解析课程信息,包括周次、时间、地点、教师
- ✅ **WebVPN 教务课表** - 复用统一认证会话，读取并解析旧版教务系统「学分制选课课表」（选课清单 + 周课表矩阵）
- ✅ **WebVPN 教务学生数据** - 复用统一认证会话读取成绩、学分绩点、学生信息、考试安排，并与 jwqywx 模型统一（`Message<CourseGrade>`、`Message<StudentPoint>`、`Message<StudentBasicInfo>`、`[ExamArrangement]`）
- ✅ **一卡通余额（一网通办）** - 复用 SSO / WebVPN 会话读取一卡通「余额 / 本月消费 / 总资产」（`Message<CardBalance>`）
- ✅ **考试安排** - 查询当前和指定学期的考试时间与地点
- ✅ **教师评价** - 获取可评价课程列表和提交评价
- ✅ **课程选修** - 支持普通选课和通识类选修课抢课
- ✅ **电费与水卡查询** - 支持 yktwx 新平台 `/plat/shouyeUser` 登录（TLS 1.2 + 伪装浏览器 UA 过雷池 WAF）、余额、电费、校区/楼栋/房间查询，同时保留旧电费接口
- ✅ **图书馆选座** - 独立 CAS 登录、请求签名、楼栋/房间/楼层/座位布局查询、时段查询、验证码、预约与取消
- ✅ **类型安全** - 完整的 Swift 类型系统支持
- ✅ **现代异步** - 基于 Swift Concurrency (async/await)
- ✅ **跨平台** - 支持 iOS、macOS、watchOS、tvOS

## 系统要求

- iOS 13.0+ / macOS 10.15+ / watchOS 6.0+ / tvOS 13.0+
- Swift 5.9+
- Xcode 15.0+

## 安装

### Swift Package Manager

在 `Package.swift` 中添加依赖:

```swift
dependencies: [
    .package(url: "https://github.com/CCZU-OSSA/CCZUKit.git", from: "0.1.0")
]
```

或在 Xcode 中:
1. File → Add Package Dependencies
2. 输入仓库 URL: `https://github.com/CCZU-OSSA/CCZUKit.git`
3. 选择版本并添加到项目

## 使用示例

### 基础使用

```swift
import CCZUKit

// 创建客户端
let client = DefaultHTTPClient(username: "你的学号", password: "你的密码")

// SSO 统一登录（一网通办 CAS 入口，自动处理普通模式与 WebVPN 模式）
let loginInfo = try await client.ssoUniversalLogin()
print("登录成功")

// 创建教务应用
let app = JwqywxApplication(client: client)
try await app.login()
```

### 查询成绩

```swift
// 获取成绩
let gradesResponse = try await app.getGrades()
for grade in gradesResponse.message {
    print("\(grade.courseName): \(grade.grade) 分")
}

// 获取学分绩点
let pointsResponse = try await app.getCreditsAndRank()
if let point = pointsResponse.message.first {
    print("平均绩点: \(point.gradePoints)")
}
```

### 查询课表

```swift
// 获取当前学期课表
let schedule = try await app.getCurrentClassSchedule()

// 解析课表
let courses = CalendarParser.parseWeekMatrix(schedule)
for course in courses {
    print("\(course.name) - \(course.teacher)")
    print("时间: 周\(course.dayOfWeek) 第\(course.timeSlot)节")
    print("地点: \(course.location)")
    print("周次: \(course.weeks)")
}
```

### 查询指定学期课表

```swift
// 获取所有学期
let termsResponse = try await app.getTerms()
for term in termsResponse.message {
    print("学期: \(term.term)")
}

// 查询指定学期
let schedule = try await app.getClassSchedule(term: "202501")
```

### 读取 WebVPN 教务选课课表（旧版教务系统）

除教务企业微信 JSON 接口外，还可读取 WebVPN 代理下的旧版 ASP.NET 教务系统「学分制选课课表」页面（`~/web_jxrw/cx_kb_xsgrkb.aspx`），返回选课清单与周课表矩阵：

```swift
// 复用 ssoUniversalLogin() 建立的 CAS / WebVPN 会话（未登录时会自动登录）
let result = try await client.fetchWebVPNClassSchedule()

// 指定学期 / 班级 / 姓名（不传则沿用页面默认值）
let result2 = try await client.fetchWebVPNClassSchedule(
    term: "26-27-1",
    className: "计算机231",
    studentName: "李思雨"
)

// 选课清单（UpdatePanel1 / GVxkall）
for course in result.selectedCourses {
    print("\(course.courseCode) \(course.courseName) \(course.credits)学分 \(course.teacher)")
}

// 周课表课程（UpdatePanel4 / GVxkkb，已展开单元格内的多门课程）
for cell in result.weekCells {
    print("周\(cell.dayOfWeek) 第\(cell.timeSlot)节 \(cell.name) \(cell.location) 周次:\(cell.weeks)")
}

// 兼容现有 ParsedCourse 模型
let parsed = result.parsedCourses
```

### 读取 WebVPN 教务学生数据（成绩 / 学生信息 / 考试安排）

SSO / WebVPN 会话建立后，可通过 `DefaultHTTPClient` 直接读取旧版教务页面，返回模型与 `JwqywxApplication` 完全一致，主程序可无缝切换：

```swift
// 复用 ssoUniversalLogin() 建立的会话（未登录时自动登录）
// 成绩（Message<CourseGrade>）：term 为空查全部成绩，"5" 或 "第5学期" 查指定学期
let grades = try await client.getWebVPNGrades()
let termGrades = try await client.getWebVPNGrades(term: "第5学期")

// 学分绩点（Message<StudentPoint>）
let points = try await client.getWebVPCreditsAndRank()

// 学生基本信息（Message<StudentBasicInfo>）
let info = try await client.getWebVPNStudentBasicInfo()

// 考试安排（[ExamArrangement]）：term 为空使用页面默认学期
let exams = try await client.getWebVPNExamArrangements(term: "26-27-1", examType: "学分制考试")

// 与 jwqywx 模型字段一致，例如：
print(grades.message.first?.courseName ?? "")      // 课程名称
print(info.message.first?.studentNumber ?? "")     // 学号
print(exams.first?.courseName ?? "")               // 考试课程


// 一卡通余额（Message<CardBalance>）：一网通办 ydmh/common/post/syykt
let card = try await client.getWebVPNCardBalance()
print(card.message.first?.balance ?? 0)             // 余额
print(card.message.first?.monthlyConsumption ?? 0)  // 本月消费
print(card.message.first?.totalAssets ?? 0)         // 总资产
```

### 查询考试安排

```swift
// 获取当前学期考试安排
let exams = try await app.getCurrentExamArrangements()

// 或指定学期和考试类型
let exams = try await app.getExamArrangements(
    term: "25-26-1", 
    examType: "学分制考试"
)

// 筛选已安排的考试
let scheduledExams = exams.filter { $0.examTime != nil }
for exam in scheduledExams {
    print("\(exam.courseName)")
    print("考试时间: \(exam.examTime ?? "待定")")
    print("考试地点: \(exam.examLocation ?? "待定")")
    print("修读类型: \(exam.studyType)")
    print("---")
}
```

### 查询学生基本信息

```swift
// 获取学生基本信息
let infoResponse = try await app.getStudentBasicInfo()
if let info = infoResponse.message.first {
    print("姓名: \(info.name)")
    print("学号: \(info.studentNumber)")
    print("专业: \(info.major)")
    print("学院: \(info.collegeName)")
    print("班级: \(info.className)")
    print("年级: \(info.grade)")
    print("学制: \(info.studyLength)年")
    print("学籍情况: \(info.studentStatus)")
    print("校区: \(info.campus)")
}
```

### 教师评价

```swift
// 获取当前学期可评价的课程列表
let evaluatableClasses = try await app.getCurrentEvaluatableClasses()

for evaluatableClass in evaluatableClasses {
    print("课程: \(evaluatableClass.courseName)")
    print("教师: \(evaluatableClass.teacherName)")
    print("班级号: \(evaluatableClass.classId)")
    print("评价ID: \(evaluatableClass.evaluationId)")
}

// 获取已提交的评价信息
let submittedEvaluations = try await app.getCurrentSubmittedEvaluations()
let evaluatedCourses = Set(submittedEvaluations.map { $0.courseCode })

for evaluatableClass in evaluatableClasses {
    let isEvaluated = evaluatedCourses.contains(evaluatableClass.courseCode)
    print("\(evaluatableClass.courseName) - \(isEvaluated ? "已评价" : "未评价")")
}

// 提交教师评价
let terms = try await app.getTerms()
if let currentTerm = terms.message.first?.term,
   let classToEvaluate = evaluatableClasses.first {
    try await app.submitTeacherEvaluation(
        term: currentTerm,
        evaluatableClass: classToEvaluate,
        overallScore: 90,
        scores: [100, 80, 100, 80, 100, 80],
        comments: "教学质量优秀"
    )
    print("评价已提交")
}
```

### 查询电费

```swift
// 1. 获取校区列表
let areas = try await app.getElectricityAreas()
print("可用校区:")
for area in areas {
    print("- \(area.areaname)")
}

// 2. 选择校区并查询建筑物
let selectedArea = areas[0]
let buildings = try await app.getBuildings(area: selectedArea)
print("建筑物列表:")
for building in buildings.prefix(10) {
    print("- \(building.building)")
}

// 3. 查询指定房间的电费信息
let roomId = "你的房间ID"
let electricity = try await app.queryElectricity(
    area: selectedArea,
    building: buildings[0],
    roomId: roomId
)

if electricity.errcode == 0 {
    print("电费查询成功: \(electricity.errmsg)")
} else {
    print("查询失败: \(electricity.errmsg)")
}
```

### 新版电费与水卡

新平台使用独立的 `CampusCardApplication`。使用学号密码登录后，可查询水卡余额和宿舍电费：

```swift
let client = DefaultHTTPClient(username: "你的学号", password: "你的密码")
let campusCard = CampusCardApplication(client: client)
let user = try await campusCard.login(password: client.account.password)
print("一卡通用户：\(user.name ?? "未知")")

let cardBalance = try await campusCard.queryWaterCard()
print("水卡余额：\(cardBalance.cards.first?.balance ?? 0)")

let feeItemID = 429 // 以平台当前配置的 feeitemid 为准
let campuses = try await campusCard.getFeeOptions(feeItemID: feeItemID, level: 0)
let campus = campuses[0]
let buildings = try await campusCard.getFeeOptions(feeItemID: feeItemID, level: 1, campus: campus)
let building = buildings[0]
let rooms = try await campusCard.getFeeOptions(feeItemID: feeItemID, level: 2, campus: campus, building: building)
let result = try await campusCard.queryElectricity(
    feeItemID: feeItemID,
    campus: campus,
    building: building,
    room: rooms[0]
)
print("剩余电量：\(result.remainingElectricity ?? "未知")")
```

如果登录已在 `WKWebView` 中完成，可将 `WKHTTPCookieStore` 返回的站点 Cookie 写入独立 `URLSessionConfiguration.ephemeral` 的 `httpCookieStorage`，再使用 Cookie 会话模式查询电费：

```swift
let configuration = URLSessionConfiguration.ephemeral
for cookie in cookies {
    configuration.httpCookieStorage?.setCookie(cookie)
}
let client = DefaultHTTPClient(account: .default, configuration: configuration)
let app = CampusCardApplication(client: client, authenticationMode: .webSessionCookies)
let campuses = try await app.getFeeOptions(feeItemID: 429, level: 0)
```

Cookie 会话模式由调用方负责提供有效 Cookie；它不会提交账号密码，也不会发送 OAuth Basic Authorization 或 bearer token。

平台通过动态数字键盘编码登录密码。`login(password:)` 会自动按键位模板编码，并在服务端拒绝后按协议回退为“明文+键盘 UUID”；若调用方已经得到编码密码，可直接调用 `login(encodedPassword:)`。也可通过 `passwordEncoder` 覆盖默认编码实现。

#### `/plat/shouyeUser` 登录与雷池 WAF 绕过

`yktwx.cczu.edu.cn` 前置雷池（SafeLine）WAF，返回 403 `Blocked For Attack Detected`。抓包对照验证需要同时满足两项条件：

- **TLS 1.2**：URLSession 默认协商 TLS 1.3，其 ClientHello 指纹会被 WAF 拦截；仅伪装 UA 仍返回 403。`DefaultHTTPClient` 对 `yktwx.cczu.edu.cn` 自动使用上限为 `.TLSv12` 的专用会话（与主会话共用 `cookieStorage`，保证 `sl-session` 自动续传），其他域名不受影响。
- **完整浏览器请求头**：`CampusCardApplication` 按抓包构造 `CCZUConstants.CampusCard.browserHeaders`：iOS Safari UA、`Accept-Language`、`Sec-Fetch-*`、`Sec-GPC`、`Priority`、`synAccessSource`、`synjones-agent` 与对应 `Referer`，覆盖默认截断 UA。

完整登录链路：

1. `GET /plat/login?synAccessSource=h5&loginFrom=h5&type=logout` —— 建立 WAF / 会话 Cookie（`sl-session`、`SESSION`、`locSession`）
2. `GET /berserker-secure/keyboard?type=Standard&order=0&synAccessSource=h5` —— 获取动态安全键盘与 `uuid`
3. `POST /berserker-auth/oauth/token` —— 提交键盘编码密码与 Basic Authorization，获得 `access_token` 与 `TGC`
4. `GET /berserker-base/user?synAccessSource=h5` —— 携带 `synjones-auth: bearer <token>` 获取用户信息
5. `GET /plat/shouyeUser` —— 进入登录后的 H5 首页并切换后续 `Referer`

`login(password:)` / `login(encodedPassword:)` 已自动执行上述全部步骤；也可单独调用 `prepareWebSession()`、`openHomePage()`、`getHomeSchemeInfo()`。若仍被 WAF 拦截，会抛出 `CCZUError.loginFailed`（含 WAF 提示）。

### 图书馆选座

图书馆座位系统（`http://zuowei.cczu.edu.cn`）使用独立的 CAS 登录与座位令牌，账号可能与教务企业微信不同。因此 `LibrarySeatApplication` 持有独立的 `DefaultHTTPClient` 与 Cookie 会话，不会读取或覆盖教务登录态。其 CAS 认证复用 `SSOLogin.ssoLogin(service:renew:)`，与一网通办统一登录共用同一套表单提交逻辑。

请求头 `X-request-id`、`X-request-date` 由 SDK 自动生成；`X-hmac-request-key` 签名算法由座位系统前端动态提供，需通过 `requestSigner` 注入：

```swift
let library = LibrarySeatApplication(username: "你的学号", password: "你的密码") { url, requestID, requestDate in
    // 按座位系统当前前端实现生成 64 位十六进制 HMAC
    try makeLibraryHMAC(url: url, requestID: requestID, requestDate: requestDate)
}

// 1. CAS 登录，获取座位令牌（token / user）
let user = try await library.login()

// 2. 查询楼栋、房间、楼层
let buildings = try await library.getBuildings()
let rooms = try await library.getRooms()
let floors = try await library.getFloors(buildingId: buildings[0].id)

// 3. 查看房间座位布局与可选时段（分钟数，如 840 = 14:00）
let layout = try await library.getRoomLayout(roomId: rooms[0].id, date: "2026-09-18", begin: 840)
let startTimes = try await library.getStartTimes(seatId: 16761, date: "2026-09-18")
let endTimes = try await library.getEndTimes(seatId: 16761, date: "2026-09-18", start: 840)

// 4. 搜索指定房间与时间段内的座位
let seats = try await library.searchSeats(
    roomId: 1,
    date: "2026-09-18",
    begin: 840,
    end: 900
)

// 5. 获取验证码图片（识别并提交后由验证码流程返回 authId）
let captcha = try await library.getCaptcha()
let imageData = captcha.imageData

// 6. 预约座位；authId 不能由账号密码直接计算，须来自验证码流程
let reservation = try await library.reserveSeat(
    seatId: 16761,
    date: "2026-09-18",
    startTime: 840,
    endTime: 900,
    authId: "<验证码流程返回的 authId>"
)

// 7. 查询预约与取消
let reservations = try await library.getReservations()
if let reservation = reservations.first {
    _ = try await library.cancelReservation(id: reservation.id)
}
```

`LibrarySeatApplication` 为 `@MainActor`，需在主线程上下文中调用。也可通过 `credentials: LibrarySeatCredentials` 或复用已有 `DefaultHTTPClient` 初始化。

### 选课（含批量分片与重试）

```swift
// 登录
let client = DefaultHTTPClient(username: "你的学号", password: "你的密码")
let app = JwqywxApplication(client: client)
_ = try await app.login()

// 获取当前学期可选课程（自动根据本人班级）
let all = try await app.getCurrentSelectableCourses()

// 仅选未选课程：SDK 已自动过滤 xkqk != "" 的已选条目
// 可按条件筛选想选的课程，例如按 idn 选择
let idnsToSelect = [477469, 482112]
let info = try await app.getStudentBasicInfo()
let classCode = try info.message.first.map { $0.classCode } ?? ""

// 按 idn 批量选课（SDK 自动按每 5 门分片，多分片顺序提交，每片失败重试一次）
try await app.selectCoursesByIdn(term: "25-26-2", classCode: classCode, idns: idnsToSelect)

// 批量退课（传 xkidn 列表；后台要求最后一个逗号由 SDK 自动处理）
let dropMessage = try await app.dropCourses(selectedIds: [10658541, 10658543])
print(dropMessage) // 例如："19 门课程退选成功！"
```

要点：
- 批量选课受限于后端每次最多 5 门，SDK 自动分片顺序提交。
- 每个分片若失败，会自动重试一次；两次失败后抛错，错误消息包含后端返回的 message。
- SDK 会自动过滤已选（`xkqk` 非空）的课程，不会重复提交。
- 需要登录以携带 `Authorization` 与 `yhid`。

### 选课前置流程（必读）

为保证拉取到“真正可选”的课程列表，需要按小程序实际流程进行前置校验：

- 功能权限：`/api/qx_yhdm_gnmk_syqx`（检查是否具备选课功能权限）
- 批次列表：`/api/xk_xkxm_nj`（获取该年级开放的选课批次）
- 批次权限：`/api/xkqx_dm_nj`（校验所选批次是否对该年级开放，并获得正确学期 `xkxq`）
- 课程列表：`/api/xk_xh_kbk`（在正确学期与班级下获取可选课程）

CCZUKit 已封装上述流程，推荐直接调用 `getCurrentSelectableCoursesWithPreflight(classCode:grade:)`：

```swift
// 假设已完成登录并持有 app 实例
app.enableDebugLogging = true // 可选：输出调试信息

let classCode = "软件工程2201" // 班级代码
let grade = 2022               // 年级

let courses = try await app.getCurrentSelectableCoursesWithPreflight(classCode: classCode, grade: grade)
print("可选课程数: \(courses.count)")
```

内部策略：优先选择“开放且允许选课”的批次；若没有则选择“结束时间最近”的批次，再通过批次权限接口获取正确学期后拉取课程。

如需单独调用各步骤，也可使用：

- `checkSelectionPermission(userId:functionCode:)`
- `getSelectionBatches(grade:)`
- `checkBatchPermission(batchCode:grade:)`
- `getSelectableCourses(term:classCode:)`

故障排查建议：

- 返回为空：确认当前年级是否存在“开放”的批次，或检查是否具备功能权限
- 学期不一致：请确保通过 `checkBatchPermission` 获取到的 `term` 传入 `getSelectableCourses`

### 通识类选修课程选课（抢课模式）

通识类选修课程（通识选课）与普通选课不同，属于抢课模式，每次最多选2门课程。SDK 已封装完整流程：

```swift
// 登录
let client = DefaultHTTPClient(username: "你的学号", password: "你的密码")
let app = JwqywxApplication(client: client)
_ = try await app.login()

// 获取学生基本信息（用于获取班级代码和年级）
let info = try await app.getStudentBasicInfo()
let classCode = info.message.first?.classCode ?? ""
let grade = info.message.first?.grade ?? 0
let campus = info.message.first?.campus ?? ""

// 获取通识类选修课程可选列表
let term = "25-26-2" // 当前学期
let courses = try await app.getGeneralElectiveCourses(
    term: term,
    classCode: classCode,
    grade: grade,
    campus: campus
)

// 筛选想选的课程（例如按课程名称或教师）
let coursesToSelect = courses.filter { course in
    course.availableCount > 0 && // 必须有余量
    course.courseName.contains("大学英语") // 示例筛选条件
}

// 批量选课（SDK 自动按每 2 门分片，多分片顺序提交，每片失败重试一次）
try await app.selectGeneralElectiveCourses(term: term, courses: coursesToSelect)

// 查看已选课程
let selected = try await app.getSelectedGeneralElectiveCourses(term: term)
for course in selected {
    print("已选: \(course.courseName) - \(course.teacherName)")
}

// 退课（单个退课）
if let courseToDrop = selected.first {
    try await app.dropGeneralElectiveCourse(term: term, courseSerial: courseToDrop.courseSerial)
}
```

要点：
- 通识选课受限于后端每次最多 2 门，SDK 自动分片顺序提交。
- 每个分片若失败，会自动重试一次；两次失败后抛错。
- SDK 会自动过滤余量为0的课程，不会提交无法选的课程。
- 需要登录以携带 `Authorization` 与 `yhid`。

### 通识选课前置流程

通识选课同样需要前置校验批次权限：

- 批次权限：`/api/yxk_xkqx_dm_nj`（校验所选批次是否对该年级开放）

```swift
// 检查批次权限
let batchCode = "27914" // 从可选课程中获取
let permission = try await app.checkGeneralElectivePermission(batchCode: batchCode, grade: grade)
print("最大选课门数: \(permission.maxCourses)") // 通常为2
```

## API 文档

### 核心类型

#### DefaultHTTPClient
HTTP 客户端,负责网络请求和会话管理。

```swift
let client = DefaultHTTPClient(username: String, password: String)
```

#### SSOLogin（统一身份认证）
`DefaultHTTPClient` 遵循 `SSOLogin` 协议，通过 `sso.cczu.edu.cn/sso/login` 完成 CAS 统一认证。一网通办入口为 `http://ywtb.cczu.edu.cn/pc/toIndex.html`；外网访问时 CAS 会引导至 WebVPN（`webvpn.cczu.edu.cn` → `zmvpn.cczu.edu.cn`），登录态保存在 `clientInfo` Cookie 中。WebVPN 模式下若登录页为代理的 CAS 表单（含 `lt`/`execution`），直接提交账号密码；登录成功后从 `casToLogin.html?token=...&zh=...` 提取一网通办 token 写入 `properties["YWTBToken"]`。

```swift
// 统一登录入口（一网通办 CAS）：
// - WebVPN 模式返回 ElinkLoginInfo（从 clientInfo Cookie 解码）
// - 普通模式返回 nil（凭据保存在 CASTGC 与 service ticket）
let loginInfo = try await client.ssoUniversalLogin() -> ElinkLoginInfo?

// 指定 service 的 CAS 登录，认证完成后跟随重定向到目标服务
let (data, response) = try await client.ssoServiceLogin(service: String) -> (Data, HTTPURLResponse)

// 底层 CAS 表单登录（图书馆座位系统复用同一方法）：
// 拉取登录页隐藏字段 lt/execution，提交账号与 Base64 密码
let (data, response) = try await client.ssoLogin(
    service: String = "",
    renew: Bool = true,       // true 强制展示登录表单，避免旧 CASTGC 签发其他账号的 ticket
    baseURL: URL = CCZUConstants.SSO.loginURL
) -> (Data, HTTPURLResponse)

// 当前连接类型（写入 client.properties["SSOLoginConnectType"]）
public enum SSOLoginConnectType: String, Sendable {
    case webvpn = "WEBVPN"
    case common = "COMMON"
}
```

相关常量（`CCZUConstants.SSO`）：`loginURL`（`rootSSOLogin`）、`webvpnURL`、`ywtbService`、`serviceLoginURL(service:renew:baseURL:)`。

#### WebVPNClassSchedule（WebVPN 教务课表）
`DefaultHTTPClient` 遵循 `WebVPNClassSchedule` 协议（继承 `SSOLogin`），复用统一认证会话读取旧版教务系统（ASP.NET WebForms）的「学分制选课课表」。读取链路：GET 页面提取 `__VIEWSTATE` / 学期选项 / 默认条件 → POST ScriptManager AJAX 查询（`Btcx=查询`、`__ASYNCPOST=true`）→ 解析 `UpdatePanel1` 与 `UpdatePanel4`。

```swift
let result = try await client.fetchWebVPNClassSchedule(
    term: String? = nil,          // 学期，如 "26-27-1"；nil 时沿用页面默认选中学期
    className: String? = nil,     // 班级，如 "计算机231"；nil 时沿用页面默认值
    studentName: String? = nil,   // 姓名，如 "李思雨"；nil 时沿用页面默认值
    baseURL: URL? = nil           // 教务系统 WebVPN 基础地址；默认 CCZUConstants.WebVPN.academicBaseURL
) -> WebVPNClassScheduleResult
```

解析与编码工具 `WebVPNClassScheduleParser`：

```swift
WebVPNClassScheduleParser.parseFormState(from: String) -> WebVPNFormState
WebVPNClassScheduleParser.parseDelta(String) -> WebVPNDeltaResponse
WebVPNClassScheduleParser.parseSelectedCourses(from: String) -> [WebVPNSelectedCourse]
WebVPNClassScheduleParser.parseWeekCells(from: String) -> [WebVPNWeekCell]
WebVPNClassScheduleParser.parseWeekMatrix(from: String) -> [[String]]
WebVPNClassScheduleParser.parseCellEntries(String, dayOfWeek: Int, timeSlot: Int) -> [WebVPNWeekCell]
WebVPNClassScheduleParser.encodeForm([(String, String)]) -> Data
WebVPNClassScheduleParser.makeScheduleURL(baseURL: URL) -> URL
```

相关常量（`CCZUConstants.WebVPN`）：`gatewayURL`、`academicHost`、`academicBaseURL`、`academicDirectBaseURL`、`classSchedulePath`、`academicIndexPath`、`viewStateGenerator`、`asyncPostTrigger`、`enlinkQuery`。若 WebVPN 上的教务路径 hash 变化，可通过 `baseURL` 参数传入新地址。

#### WebVPNAcademicData（WebVPN 教务学生数据）

`DefaultHTTPClient` 遵循 `WebVPNAcademicData` 协议（继承 `SSOLogin`），复用统一认证会话读取旧版教务页面，并映射为与 jwqywx 相同的数据模型：

```swift
let grades = try await client.getWebVPNGrades(
    term: String? = nil,          // 成绩页 DDxq 值（"1"..."10"）或 "第N学期"；nil 查全部成绩
    baseURL: URL? = nil           // 默认按登录连接类型选择 WebVPN / 内网直连
) -> Message<CourseGrade>

let points = try await client.getWebVPCreditsAndRank(
    baseURL: URL? = nil
) -> Message<StudentPoint>

let info = try await client.getWebVPNStudentBasicInfo(
    baseURL: URL? = nil
) -> Message<StudentBasicInfo>

let exams = try await client.getWebVPNExamArrangements(
    term: String? = nil,          // 如 "26-27-1"；nil 使用页面默认学期
    examType: String = "学分制考试",
    baseURL: URL? = nil
) -> [ExamArrangement]
```

读取链路：

| 功能 | 页面 / 接口 | 解析方式 |
| --- | --- | --- |
| 成绩 | GET `~/web_cjgl/cx_cj_xh.aspx` → POST ScriptManager AJAX（`btall` 所有成绩 / `btxqcj` 查学期成绩） | Delta `UpdatePanel1` → 表格 `gvcj1`（11 列） |
| 学分绩点 | 成绩页 `Txtjd` + 学生信息页 | `StudentPoint.gradePoints` = 平均学分绩点 |
| 学生信息 | GET `~/web_xjgl/xjgl_wh_tj_xsxx.aspx` | 解析 `Txt*` 输入框 / textarea |
| 考试安排 | GET 入口页 `~/web_ksgl/ksgl_ksapcx_xhfs.aspx` → POST（图片按钮 `ImBtcx`，302 跳转）→ GET `~/web_ksgl1/ksgl_ksapcx_xh.aspx` → POST AJAX（`Btcxap`） | Delta `UpdatePanel2` → 表格 `GVkssj`（8 列） |

字段映射说明：

- `CourseGrade`：`xh→studentId`、`xm→studentName`、`xq→term`（Int）、`kcmc→courseName`、`kcdm→courseId`、`lbmc→courseTypeName`、`xf→courseCredits`、`xs→courseHours`、`cj→grade`（非数字成绩如“缺考”记 0）、`kscj→examGrade`（原始成绩文本）、`ksxz→examType`（考试性质）、`xfjd→gradePoints`。页面不含 `bh/bj/jsmc` 等字段，对应属性为空字符串。
- `StudentBasicInfo`：`Txtxm→name`、`Txtzymc→major`、`Txtcsny→birthday`、`Txtbj→className`、`Txtxbmc→collegeName`、`Txtxb→gender`、`Txtnj→grade`、`Txtzydm→majorCode`、`Txtbh→classCode`、`Txtxz→studyLength`、`Txtxjqk→studentStatus`、`Txtxh→studentNumber`、`Txttel2`（优先）/`Txtlxdh→phone`。页面不提供 `xbdm`（学生类别代码）、校区、宿舍、`xsid`，对应属性为空字符串。
- `ExamArrangement`：校区→`campus`、课程代码→`courseId/courseCode`、课程名称→`courseName`、考试班级→`className/classShortName`、考试时间→`examTime`（空为 `nil`）、考试地点→`examLocation`（空为 `nil`）、备注→`remark`（空为 `nil`）、类型→`examType`（为空时回退查询的 `examType`）；`id` 按行序从 1 递增，`isActive=1`，`studentId` 为当前登录学号，其余页面未提供的字段为 `nil`/空/0。
- `StudentPoint`：由学生信息页字段 + 成绩页 `Txtjd`（平均学分绩点）组合而成。

解析工具 `WebVPNAcademicParser`：

```swift
WebVPNAcademicParser.makePageURL(path: String, baseURL: URL) -> URL
WebVPNAcademicParser.makeQueryURL(pageURL: URL, baseURL: URL) -> URL
WebVPNAcademicParser.parseGradePage(from: String) -> WebVPNGradePageState
WebVPNAcademicParser.parseGradeRows(from: String) -> [CourseGrade]
WebVPNAcademicParser.parseAverageGradePoint(from: String) -> Double?
WebVPNAcademicParser.parseStudentBasicInfo(from: String) -> StudentBasicInfo
WebVPNAcademicParser.parseExamEntryPage(from: String) -> WebVPNExamEntryState
WebVPNAcademicParser.parseExamQueryPage(from: String) -> WebVPNExamQueryState
WebVPNAcademicParser.parseExamRows(from: String, term: String, examType: String, studentNumber: String) -> [ExamArrangement]
WebVPNAcademicParser.parseInputValues(from: String) -> [String: String]
WebVPNAcademicParser.parseSelectOptions(named: String, from: String) -> (options: [WebVPNSelectOption], selected: String?)
WebVPNAcademicParser.resolveOptionValue(String, options: [WebVPNSelectOption]) -> String
```

#### WebVPNCardBalance（一网通办一卡通余额）

`DefaultHTTPClient` 遵循 `WebVPNCardBalance` 协议（继承 `SSOLogin`），复用统一认证会话读取一网通办首页「一卡通」卡片数据，返回 `Message<CardBalance>`：

```swift
let card = try await client.getWebVPNCardBalance(
    baseURL: URL? = nil   // 一网通办基础地址；默认按登录连接类型选择 WebVPN / 内网直连
) -> Message<CardBalance>
```

读取链路（`正确登录抓包`）：

1. SSO 登录：`webvpn4578.../sso/login`（WebVPN 代理的 CAS 表单，含 `lt`/`execution`）→ POST 登录 → `webvpnb4628.../pc/toIndex.html?ticket=ST-...` → `pc/casToLogin.html?token=cas_userCache:<uuid>&zh=<学号>`，token 写入 `client.properties["YWTBToken"]`；
2. `POST {ywtbBase}/ydmh/common/post/syykt?enlink-vpn`，请求体为空，携带 `token`、`X-Requested-With: XMLHttpRequest` 请求头；
3. 响应 `code == "200"` 时解析 `data.num1/num2/num3`（`num` 为字符串金额）。

字段映射（`CardBalance`）：

| 响应字段 | 模型属性 | 含义 |
| --- | --- | --- |
| `data.num1.num` | `balance` | 余额 |
| `data.num2.num` | `monthlyConsumption` | 本月消费 |
| `data.num3.num` | `totalAssets` | 总资产 |
| `data.num1.url` | `detailURL` | 一卡通详情页地址 |

- token 已缓存时直接复用；接口返回非 `200` code 时清除 `YWTBToken`、重新访问 `pc/toIndex.html` 取 token 并重试一次，仍失败抛出 `CCZUError.ssoLoginFailed`。
- `getWebVPNCardBalance` 与 `getWebVPNGrades` 等方法一样，未登录时自动调用 `ssoUniversalLogin()`。

解析工具 `WebVPNCardBalanceParser`：

```swift
WebVPNCardBalanceParser.makeURL(path: String, baseURL: URL) -> URL
WebVPNCardBalanceParser.parseCardBalance(from: Data) throws -> CardBalance
WebVPNCardBalanceParser.parseCardBalance(fromJSON: String) throws -> CardBalance
WebVPNCardBalanceParser.parseYWTBToken(from: URL?) -> String?
WebVPNCardBalanceParser.parseYWTBLoginName(from: URL?) -> String?
WebVPNCardBalanceParser.parseYWTBToken(fromHTML: String) -> String?
```

相关常量（`CCZUConstants.WebVPN`）：`ywtbWebVPNPath`、`ywtbBaseURL`、`ywtbDirectBaseURL`、`ywtbIndexPath`、`ywtbHomePath`、`ywtbCardBalancePath`；`CCZUConstants.SSO.ywtbTokenPropertyKey`（`"YWTBToken"`）。

#### JwqywxApplication
教务企业微信应用接口。

```swift
let app = JwqywxApplication(client: DefaultHTTPClient)

// 登录
try await app.login() -> Message<LoginUserData>

// 获取成绩
try await app.getGrades() -> Message<CourseGrade>

// 获取学分绩点
try await app.getCreditsAndRank() -> Message<StudentPoint>

// 获取学期列表
try await app.getTerms() -> Message<Term>

// 获取课表
try await app.getClassSchedule(term: String) -> [[RawCourse]]
try await app.getCurrentClassSchedule() -> [[RawCourse]]

// 获取考试安排
try await app.getExamArrangements(term: String? = nil, examType: String = "学分制考试") -> [ExamArrangement]
try await app.getCurrentExamArrangements() -> [ExamArrangement]

// 获取学生基本信息
try await app.getStudentBasicInfo() -> Message<StudentBasicInfo>

// 获取可评价课程列表
try await app.getEvaluatableClasses(term: String) -> [EvaluatableClass]
try await app.getCurrentEvaluatableClasses() -> [EvaluatableClass]

// 获取已提交的评价信息
try await app.getSubmittedEvaluations(term: String) -> [SubmittedEvaluation]
try await app.getCurrentSubmittedEvaluations() -> [SubmittedEvaluation]

// 提交教师评价
try await app.submitTeacherEvaluation(
    term: String,
    evaluatableClass: EvaluatableClass,
    overallScore: Int,
    scores: [Int],
    comments: String
) -> Void

// 获取可选课程列表
try await app.getCurrentSelectableCourses() -> [SelectableCourse]
try await app.getCurrentSelectableCoursesWithPreflight(classCode: String, grade: Int) -> [SelectableCourse]
try await app.getSelectableCourses(term: String, classCode: String) -> [SelectableCourse]

// 选课
try await app.selectCoursesByIdn(term: String, classCode: String, idns: [Int]) -> Void

// 退课
try await app.dropCourses(selectedIds: [Int]) -> String

// 选课前置检查
try await app.checkSelectionPermission(userId: String, functionCode: String) -> SelectionPermission
try await app.getSelectionBatches(grade: Int) -> [SelectionBatch]
try await app.checkBatchPermission(batchCode: String, grade: Int) -> BatchPermission

// 获取通识类选修课程可选列表
try await app.getGeneralElectiveCourses(term: String, classCode: String, grade: Int, campus: String) -> [GeneralElectiveCourse]

// 获取已选通识类选修课程
try await app.getSelectedGeneralElectiveCourses(term: String) -> [SelectedGeneralElectiveCourse]

// 检查通识类选修课程批次权限
try await app.checkGeneralElectivePermission(batchCode: String, grade: Int) -> GeneralElectivePermission

// 选通识类选修课程（自动分片，每片最多2门）
try await app.selectGeneralElectiveCourses(term: String, courses: [GeneralElectiveCourse]) -> Void

// 退通识类选修课程
try await app.dropGeneralElectiveCourse(term: String, courseSerial: Int) -> Void

// 获取校区列表
try await app.getElectricityAreas() -> [ElectricityArea]

// 获取指定校区的建筑物列表
try await app.getBuildings(area: ElectricityArea) -> [Building]

// 查询电费信息
try await app.queryElectricity(area: ElectricityArea, building: Building, roomId: String) -> ElectricityResponse
```

#### LibrarySeatApplication
图书馆选座应用接口（`@MainActor`，仅 Swift 端实现）。

```swift
// 初始化（三选一）
let library = LibrarySeatApplication(client: DefaultHTTPClient, requestSigner: LibrarySeatRequestSigner? = nil)
let library = LibrarySeatApplication(credentials: LibrarySeatCredentials, requestSigner: LibrarySeatRequestSigner? = nil)
let library = LibrarySeatApplication(username: String, password: String, requestSigner: LibrarySeatRequestSigner? = nil)

// 状态
library.token: String?        // 座位系统令牌
library.user: LibraryUser?    // 当前登录用户（login 后填充）

// 登录：复用 SSOLogin.ssoLogin 完成 CAS 认证 + /rest/ssoAuth + /rest/v2/user
try await library.login() -> LibraryUser

// 基础数据
try await library.getBuildings() -> [LibraryBuilding]
try await library.getRooms() -> [LibraryRoom]
try await library.getFloors(buildingId: Int) -> [LibraryFloor]
try await library.getRoomLayout(roomId: Int, date: String, begin: Int) -> LibraryRoomLayout

// 座位与时段
try await library.getStartTimes(seatId: Int, date: String) -> [LibrarySeatTime]
try await library.getEndTimes(seatId: Int, date: String, start: Int) -> [LibrarySeatTime]
try await library.searchSeats(roomId: Int, date: String, begin: Int, end: Int, batch: Int = 999, page: Int = 1) -> [LibrarySeat]

// 验证码与预约
try await library.getCaptcha() -> LibraryCaptcha
try await library.reserveSeat(seatId: Int, date: String, startTime: Int, endTime: Int, authId: String) -> LibraryReservation
try await library.getReservations() -> [LibraryReservation]
try await library.cancelReservation(id: Int) -> LibraryCancelResult
```

`LibrarySeatRequestSigner` 签名：`@Sendable (_ url: URL, _ requestID: String, _ requestDate: String) throws -> String`，返回 `X-hmac-request-key` 值。

底层 HTTP 接口（基址 `http://zuowei.cczu.edu.cn`，均需签名头；`token` 除登录与预约外通过 query 传递）：

| 方法 | 路径 | 说明 | 对应公开方法 |
|------|------|------|-------------|
| GET/POST | `rootSSOLogin?service=...&renew=true` | CAS 统一认证（复用 `SSOLogin.ssoLogin`），获取 `token` | `login()` |
| POST | `/rest/ssoAuth` | CAS token 换取座位令牌 | `login()` |
| GET | `/rest/v2/user` | 获取当前用户信息 | `login()` |
| GET | `/rest/v2/free/filters` | 楼栋与房间列表 | `getBuildings()` / `getRooms()` |
| POST | `/rest/v2/room/floors/{buildingId}` | 楼层列表 | `getFloors(buildingId:)` |
| GET | `/rest/v2/room/layoutByDate/{roomId}/{date}?id=&date=&begin=` | 房间座位布局 | `getRoomLayout(...)` |
| GET | `/rest/v2/startTimesForSeat/{seatId}/{date}?seatId=&date=` | 可选开始时段 | `getStartTimes(...)` |
| GET | `/rest/v2/endTimesForSeat/{seatId}/{date}/{start}?seatId=&date=&start=` | 可选结束时段 | `getEndTimes(...)` |
| GET | `/rest/v2/searchSeats/{date}/{begin}/{end}?date=&roomId=&begin=&end=&batch=&page=` | 搜索空闲座位 | `searchSeats(...)` |
| GET | `/rest/v2/user/reservations` | 我的预约 | `getReservations()` |
| POST (multipart) | `/rest/v2/freeBook` | 预约座位（`authid` 来自验证码流程） | `reserveSeat(...)` |
| GET | `/rest/v2/cancel/{id}?id=` | 取消预约 | `cancelReservation(id:)` |
| POST | `/cap/captcha/{token}?username=` | 获取验证码图片（Base64） | `getCaptcha()` |

响应统一包装为 `LibraryAPIResponse<T>`；`status` 为 `"success"` / `"0"` 或 `code == "0"` 时视为成功，否则抛出 `CCZUError.unknown`。

#### CalendarParser
课表解析工具。

```swift
// 解析课表矩阵
CalendarParser.parseWeekMatrix([[RawCourse]]) -> [ParsedCourse]

// 解析周次字符串（如 "1-16周"、"7-8,"、"单 7-8,11-14"）
CalendarParser.parseWeeks(from: String) -> [Int]
```

### 数据模型

#### CourseGrade - 课程成绩
```swift
public struct CourseGrade {
    let courseName: String      // 课程名称
    let grade: Double          // 成绩
    let courseCredits: Double  // 学分
    let gradePoints: Double    // 绩点
    let teacherName: String    // 教师姓名
    // ... 更多字段
}
```

#### ParsedCourse - 解析后的课程
```swift
public struct ParsedCourse {
    let name: String         // 课程名称
    let teacher: String      // 教师姓名
    let location: String     // 上课地点
    let weeks: [Int]        // 上课周次
    let dayOfWeek: Int      // 星期几 (1-7)
    let timeSlot: Int       // 第几节课
}
```

#### WebVPNClassScheduleResult - WebVPN 教务选课课表
```swift
public struct WebVPNClassScheduleResult {
    let term: String                        // 查询学期，如 "26-27-1"
    let className: String                   // 查询班级
    let studentName: String                 // 查询姓名
    let availableTerms: [String]            // 可选学期列表
    let selectedCourses: [WebVPNSelectedCourse]  // 选课清单
    let weekCells: [WebVPNWeekCell]         // 周课表课程（已展开）
    let weekMatrix: [[String]]              // 周课表原始矩阵（12 节 × 7 天）
    let viewState: String                   // 最新 __VIEWSTATE
    let viewStateGenerator: String          // 最新 __VIEWSTATEGENERATOR
    var parsedCourses: [ParsedCourse]       // 转换为现有课程模型
}

public struct WebVPNSelectedCourse {
    let courseCode: String       // 课程代码
    let courseName: String       // 课程名称
    let courseModule: String     // 课程模块
    let category: String         // 类别
    let credits: Double          // 学分
    let teacher: String          // 上课教师
    let selectionCategory: String// 选课类别（正常修读/辅导重修等）
    let className: String        // 上课班级
    let planRowIndex: Int?       // 授课计划按钮行号
}

public struct WebVPNWeekCell {
    let name: String       // 课程名称
    let location: String   // 上课地点
    let weeks: [Int]       // 上课周次
    let raw: String        // 单元格原始文本
    let dayOfWeek: Int     // 星期 (1-7)
    let timeSlot: Int      // 节次 (1-12)
    func toParsedCourse() -> ParsedCourse
}
```

#### ExamArrangement - 考试安排
```swift
public struct ExamArrangement {
    let id: Int                   // 记录ID
    let courseId: String          // 课程号(带版本)
    let courseCode: String        // 课程代码
    let courseName: String        // 课程名称
    let classId: String           // 行政班号
    let className: String         // 行政班名称
    let classNumber: String       // 上课班号
    let studentId: String         // 学号
    let studentName: String       // 学生姓名
    let examLocation: String?     // 考试地点
    let examTime: String?         // 考试时间
    let examType: String          // 考试类型(如"学分制考试")
    let studyType: String         // 修读类型(如"主修")
    let campus: String            // 校区
    let term: String              // 学期
    // ... 更多字段
}
```

#### StudentBasicInfo - 学生基本信息
```swift
public struct StudentBasicInfo {
    let name: String              // 姓名
    let studentNumber: String     // 学号
    let gender: String            // 性别
    let birthday: String          // 出生日期
    let collegeName: String       // 学院名称
    let major: String             // 专业名称
    let className: String         // 班级
    let grade: Int                // 年级
    let studyLength: String       // 学制
    let studentStatus: String     // 学籍情况
    let campus: String            // 校区名称
    let phone: String             // 手机号
    let dormitoryNumber: String   // 宿舍编号
    // ... 更多字段
}
```

#### EvaluatableClass - 可评价课程
```swift
public struct EvaluatableClass {
    let classId: String           // 班级号
    let courseCode: String        // 课程代码
    let courseName: String        // 课程名称
    let courseSerial: String      // 课程序列号
    let categoryCode: String      // 类别代码
    let teacherCode: String       // 教师代码
    let teacherName: String       // 教师名称
    let evaluationStatus: String? // 评价状态
    let evaluationId: Int         // 评价ID
    let teacherId: String         // 教师ID
}
```

#### SubmittedEvaluation - 已提交的评价
```swift
public struct SubmittedEvaluation {
    let term: String              // 学期
    let evaluationId: String      // 评价ID
    let studentNumber: String     // 学号
    let teacherCode: String       // 教师代码
    let teacherName: String       // 教师名称
    let courseCode: String        // 课程代码
    let courseName: String        // 课程名称
    let overallScore: Int         // 总体评分
    let scores: String            // 各项评分
    let comments: String          // 评价意见
}
```

#### GeneralElectiveCourse - 通识类选修课程
```swift
public struct GeneralElectiveCourse {
    let term: String              // 学期
    let courseSerial: Int         // 课程序号
    let courseName: String        // 课程名称
    let teacherName: String       // 教师姓名
    let capacity: Int             // 容量
    let availableCount: Int       // 可用人数
    let week: String              // 周次
    let startSlot: String         // 开始节次
    let endSlot: String           // 结束节次
    let location: String          // 上课地点
    let courseCode: String        // 课程代码
    let courseType: String        // 课程类型
    let credit: Double            // 学分
    let batchCode: String         // 批次代码
    let batchName: String         // 批次名称
    let classCode: String         // 班级代码
    let grade: Int                // 年级
    let campus: String            // 校区
    let department: String        // 开课院系
    let remark: String            // 备注
}
```

#### SelectedGeneralElectiveCourse - 已选通识类选修课程
```swift
public struct SelectedGeneralElectiveCourse {
    let term: String              // 学期
    let courseSerial: Int         // 课程序号
    let courseName: String        // 课程名称
    let teacherName: String       // 教师姓名
    let capacity: Int             // 容量
    let availableCount: Int       // 可用人数
    let week: String              // 周次
    let startSlot: String         // 开始节次
    let endSlot: String           // 结束节次
    let location: String          // 上课地点
    let courseCode: String        // 课程代码
    let courseType: String        // 课程类型
    let credit: Double            // 学分
    let batchCode: String         // 批次代码
    let batchName: String         // 批次名称
    let classCode: String         // 班级代码
    let grade: Int                // 年级
    let campus: String            // 校区
    let department: String        // 开课院系
    let remark: String            // 备注
    let selectionStatus: String   // 选课状态
}
```

#### GeneralElectivePermission - 通识类选修课程权限
```swift
public struct GeneralElectivePermission {
    let term: String              // 学期
    let batchCode: String         // 批次代码
    let batchName: String         // 批次名称
    let maxCourses: Int           // 最大选课门数
    let startTime: String         // 开始时间
    let endTime: String           // 结束时间
    let grade: Int                // 年级
    let campus: String            // 校区
}
```

#### 图书馆选座模型

```swift
// 独立登录凭据
public struct LibrarySeatCredentials {
    let username: String          // 学号
    let password: String          // 密码
}

// 座位系统统一响应包装
public struct LibraryAPIResponse<Value> {
    let status: String            // "success" 或 "0"
    let data: Value
    let message: String
    let code: String
}

// 楼栋 / 房间 / 楼层
public struct LibraryBuilding { let id: Int; let name: String }
public struct LibraryRoom { let id: Int; let name: String; let buildingId: Int?; let floorId: Int? }
public struct LibraryFloor {
    let buildingId: Int; let building: String
    let floorId: Int; let floorName: String; let floorNumber: Int  // floorNum
}

// 座位与布局
public struct LibrarySeat {
    let id: Int                   // 座位 ID
    let name: String              // 座位号
    let type: String              // 类型（如 "seat"）
    let status: String            // 状态（如 "FREE"）
    let window: Bool; let power: Bool; let computer: Bool
    let local: Bool; let enabled: Bool
    let roomId: Int?; let roomName: String?; let direction: Int?
}
public struct LibraryRoomLayout {
    let id: Int; let name: String
    let columns: Int              // cols
    let rows: Int
    let layout: [String: LibrarySeat]
}
public struct LibrarySeatTime { let id: Int; let value: String }  // 如 420 / "07:00"

// 验证码
public struct LibraryCaptcha { let imageData: Data }
public struct LibraryCaptchaPoint { let x: Int; let y: Int }

// 用户与预约
public struct LibraryUser {
    let id: Int; let name: String; let username: String; let checkedIn: Bool
}
public struct LibraryReservation {
    let id: Int; let receipt: String?; let onDate: String; let seatId: Int?
    let status: String?; let location: String?
    let begin: String?; let end: String?          // 如 "11:00" / "15:00"
    let actualBegin: String?; let awayBegin: String?; let awayEnd: String?
    let userEnded: Bool?; let message: String?
}
public struct LibraryCancelResult { let totalCancelled: Int; let allowedCancel: Int }
```


## 错误处理

```swift
do {
    let grades = try await app.getGrades()
    // 处理成功
} catch CCZUError.invalidCredentials {
    // 账号或密码错误
    print("账号或密码错误，请检查输入")
} catch CCZUError.ssoLoginFailed(let reason) {
    // SSO登录失败
    print("SSO登录失败: \(reason)")
} catch CCZUError.notLoggedIn {
    print("未登录,请先登录")
} catch CCZUError.loginFailed(let reason) {
    print("登录失败: \(reason)")
} catch CCZUError.networkError(let error) {
    print("网络错误: \(error)")
} catch {
    print("未知错误: \(error)")
}
```

### 常见错误及处理

| 错误类型 | 含义 | 处理建议 |
|---------|------|---------|
| `invalidCredentials` | 账号或密码错误 | 检查学号和密码是否正确输入 |
| `ssoLoginFailed` | SSO登录失败 | 检查网络连接或SSO服务器状态 |
| `loginFailed` | 登录失败 | 检查网络连接或服务器状态 |
| `networkError` | 网络错误 | 检查网络连接是否正常 |
| `notLoggedIn` | 未登录 | 调用 `login()` 方法进行登录 |
| `decodingError` | 数据解析错误 | API返回格式可能已更新，请检查 |
| `missingData` | 缺少数据 | 确保当前学期数据完整 |

## 与 Rust 版本的区别

### 优势
- ✅ **类型安全**: Swift 的强类型系统提供更好的编译时检查
- ✅ **现代异步**: 使用 Swift 原生的 async/await 语法
- ✅ **Apple 生态**: 针对 Apple 平台优化,与 SwiftUI 等框架无缝集成
- ✅ **内存安全**: 自动引用计数,无需手动管理生命周期

### 功能对应
| Rust 版本 | Swift 版本 |
|-----------|-----------|
| `DefaultClient` | `DefaultHTTPClient` |
| `SSOUniversalLogin` | `SSOLogin` protocol |
| `JwqywxApplication` | `JwqywxApplication` |
| `CalendarParser` | `CalendarParser` |
| `Arc<RwLock<T>>` | `actor PropertyStorage` |

## 贡献

欢迎提交 Issue 和 Pull Request!

## 许可证

GNU License

## 相关项目

- [cczuni](https://github.com/CCZU-OSSA/cczuni) - Rust 版本
- [CCZU-Client-API](https://github.com/CCZU-OSSA/CCZU-Client-API) - 原始版本

## 致谢

感谢 CCZU-OSSA 团队的开源贡献。
