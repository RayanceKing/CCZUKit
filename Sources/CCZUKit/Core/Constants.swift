import Foundation

/// API常量
public enum CCZUConstants {
    /// 统一身份认证登录入口（字符串形式，兼容旧代码）
    public static let rootSSOLogin = "http://sso.cczu.edu.cn/sso/login"
    /// WebVPN 根地址
    public static let rootVPNURL = "https://zmvpn.cczu.edu.cn"
    /// 教务企业微信应用根地址
    public static let wechatAppAPI = "http://jwqywx.cczu.edu.cn"

    public static let defaultHeaders: [String: String] = [
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
        "Accept": "application/json, text/plain, */*",
        "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8"
    ]
}

public extension CCZUConstants {
    enum Jwqywx {
        /// 教务企业微信请求 Origin
        public static let origin = "http://jwqywx.cczu.edu.cn"
        /// 教务企业微信请求 Referer
        public static let referer = "http://jwqywx.cczu.edu.cn/"
        /// 教务企业微信 API 基础地址
        public static let apiBase = "http://jwqywx.cczu.edu.cn/api"

        /// 认证请求头字段名
        public static let authHeader = "Authorization"
        /// Bearer Token 前缀
        public static let bearerPrefix = "Bearer "

        public static let noTermFoundMessage = "No term found"
        public static let noBasicInfoMessage = "No basic info"
        public static let defaultExamType = "学分制考试"
        public static let defaultSelectionFunctionCode = "xkbm_fsxz"

        public static let cacheDirectoryName = "CCZUKit"
        public static let trainingPlanCachePrefix = "training_plan_"
        public static let trainingPlanCacheExtension = ".json"

        /// 登录接口
        public static let loginURL = URL(string: "\(apiBase)/login")!
        /// 成绩查询接口
        public static let gradesURL = URL(string: "\(apiBase)/cj_xh")!
        /// 学分绩点接口
        public static let creditsAndRankURL = URL(string: "\(apiBase)/cj_xh_xfjd")!
        /// 学期列表接口
        public static let termsURL = URL(string: "\(apiBase)/xqall")!
        /// 培养方案接口
        public static let trainingPlanURL = URL(string: "\(apiBase)/cj_xh_jxjh_cj")!
        /// 学生基本信息接口
        public static let studentBasicInfoURL = URL(string: "\(apiBase)/xs_xh_jbxx")!
        /// 课表接口
        public static let classScheduleURL = URL(string: "\(apiBase)/kb_xq_xh")!
        /// 授课教师补充接口
        public static let courseTeacherSupplementURL = URL(string: "\(apiBase)/kbk_xq_xh")!
        /// 考试安排接口
        public static let examArrangementsURL = URL(string: "\(apiBase)/ks_xs_kslb")!
        /// 可评价课程接口
        public static let evaluatableClassesURL = URL(string: "\(apiBase)/pj_xspj_kcxx")!
        /// 已提交评价接口
        public static let submittedEvaluationsURL = URL(string: "\(apiBase)/pj_xh_pjxx")!
        /// 提交评价接口
        public static let submitTeacherEvaluationURL = URL(string: "\(apiBase)/pj_insert_xspj")!

        /// 选课功能权限检查接口
        public static let checkSelectionPermissionURL = URL(string: "\(apiBase)/qx_yhdm_gnmk_syqx")!
        /// 选课批次查询接口
        public static let selectionBatchesURL = URL(string: "\(apiBase)/xk_xkxm_nj")!
        /// 选课批次权限接口
        public static let batchPermissionURL = URL(string: "\(apiBase)/xkqx_dm_nj")!
        /// 可选课程列表接口
        public static let selectableCoursesURL = URL(string: "\(apiBase)/xk_xh_kbk")!
        /// 选课提交接口
        public static let selectCoursesURL = URL(string: "\(apiBase)/xk_insert_xfz")!
        /// 退课接口
        public static let dropCoursesURL = URL(string: "\(apiBase)/xk_delete_xfzxkmd")!

        /// 通识可选课程接口
        public static let generalElectiveCoursesURL = URL(string: "\(apiBase)/yxk_xk_xh_kxkc_gx")!
        /// 通识实际已选人数接口
        public static let generalElectiveActualCountsURL = URL(string: "\(apiBase)/yxk_xk_xkrs_gx")!
        /// 通识已选课程接口
        public static let selectedGeneralElectiveCoursesURL = URL(string: "\(apiBase)/yxk_xk_xh_yxkc_gx")!
        /// 通识批次权限接口
        public static let checkGeneralElectivePermissionURL = URL(string: "\(apiBase)/yxk_xkqx_dm_nj")!
        /// 通识选课提交接口
        public static let selectGeneralElectiveCoursesURL = URL(string: "\(apiBase)/yxk_xk_insert_ggxx")!
        /// 通识退课接口
        public static let dropGeneralElectiveCourseURL = URL(string: "\(apiBase)/yxk_xk_delete_ggxx")!
    }

    enum SSO {
        /// SSO 登录页 URL
        public static let loginURL = URL(string: CCZUConstants.rootSSOLogin)!
        /// WebVPN 入口（外网访问统一认证时 CAS 会引导至此）
        public static let webvpnURL = URL(string: "https://webvpn.cczu.edu.cn")!
        /// 一网通办入口服务地址（抓包确认：/pc/toIndex.html 会 302 到 sso/login?service=...）
        public static let ywtbService = "http://ywtb.cczu.edu.cn/pc/toIndex.html"
        /// 一网通办 token 在属性存储中的键（SSO 登录后从 casToLogin 跳转地址中提取）
        public static let ywtbTokenPropertyKey = "YWTBToken"

        /// 按服务参数构造 SSO 登录 URL
        public static func serviceLoginURL(service: String, renew: Bool = false, baseURL: URL = loginURL) -> URL {
            guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
                return loginURL
            }
            var items = components.queryItems ?? []
            if !service.isEmpty {
                items.removeAll { $0.name == "service" }
                items.append(URLQueryItem(name: "service", value: service))
            }
            if renew {
                items.removeAll { $0.name == "renew" }
                items.append(URLQueryItem(name: "renew", value: "true"))
            }
            components.queryItems = items.isEmpty ? nil : items
            return components.url ?? loginURL
        }
    }

    /// WebVPN 教务管理信息系统（旧版 ASP.NET WebForms）相关常量
    enum WebVPN {
        /// WebVPN 网关根地址（外网访问统一认证/教务系统时经此代理）
        public static let gatewayURL = URL(string: "https://zmvpn.cczu.edu.cn")!
        /// 教务系统内网域名
        public static let academicHost = "jxgl.cczu.edu.cn"
        /// 教务系统在 WebVPN 上的路径前缀（hash 由目标站点决定，抓包确认对 jxgl.cczu.edu.cn 稳定）
        public static let academicWebVPNPath = "/http/webvpn21c60628fdeb03afee2f4aebb0f093c332533f7384128c8fa6659febd3bdb89b"
        /// 教务系统 WebVPN 基础地址；如需更换 hash，可在调用处传入自定义 baseURL
        public static let academicBaseURL = URL(string: "https://zmvpn.cczu.edu.cn\(academicWebVPNPath)")!
        /// 教务系统内网直连基础地址（校园网环境）
        public static let academicDirectBaseURL = URL(string: "http://jxgl.cczu.edu.cn")!

        /// 学分制选课课表页面路径（~/web_jxrw/cx_kb_xsgrkb.aspx）
        public static let classSchedulePath = "/web_jxrw/cx_kb_xsgrkb.aspx"
        /// AJAX 查询时 WebVPN 追加的查询标记
        public static let enlinkQuery = "enlink-vpn"
        /// 教务系统主页路径（课表页的 Referer）
        public static let academicIndexPath = "/View/indexTablejw.aspx"
        /// 菜单加载路径
        public static let menuLoadPath = "/VIEW/indexTablejw.aspx/jiazai?enlink-vpn"
        /// WebVPN 会话 cookie 注入端点（一网通办使用）
        public static let getCookiePath = "/webvpn/getcookie"
        /// __VIEWSTATEGENERATOR 默认值（抓包确认）
        public static let viewStateGenerator = "A15E92FB"
        /// ScriptManager 触发查询的固定控件标识
        public static let asyncPostTrigger = "UpdatePanel3|Btcx"

        // MARK: 一网通办（一卡通数据）

        /// 一网通办在 WebVPN 上的路径前缀（hash 由目标站点 ywtb.cczu.edu.cn 决定）
        public static let ywtbWebVPNPath = "/http/webvpnb4628df0d7b77a6d0f08dfc00aa8d59c2c964ac696c57b03b13c3b6f0ee2cb8c"
        /// 一网通办 WebVPN 基础地址
        public static let ywtbBaseURL = URL(string: "https://zmvpn.cczu.edu.cn\(ywtbWebVPNPath)")!
        /// 一网通办内网直连基础地址（校园网环境）
        public static let ywtbDirectBaseURL = URL(string: "http://ywtb.cczu.edu.cn")!
        /// 一网通办入口页（已登录时 302 链最终落到 `casToLogin.html?token=...`）
        public static let ywtbIndexPath = "/pc/toIndex.html"
        /// 一网通办首页（卡片接口的 Referer）
        public static let ywtbHomePath = "/pc/myHome.html"
        /// 一卡通余额卡片接口（POST，请求体为空，需 `token` 请求头）
        public static let ywtbCardBalancePath = "/ydmh/common/post/syykt"
    }

    enum Electricity {
        /// 电费查询接口固定 account 参数
        public static let account = "1"
        /// 电费-楼栋列表查询接口
        public static let queryBuildingURL = URL(string: "http://wxxy.cczu.edu.cn/wechat/callinterface/queryElecBuilding.html")!
        /// 电费-房间电量查询接口
        public static let queryRoomURL = URL(string: "http://wxxy.cczu.edu.cn/wechat/callinterface/queryElecRoomInfo.html")!

        /// 电费楼栋查询请求头 User-Agent
        public static let buildingUserAgent = "Mozilla/5.0 (Linux; Android 15; V2232A Build/AP3A.240905.015.A2; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/134.0.6998.136 Mobile Safari/537.36 XWEB/1340157 MMWEBSDK/20250201 MMWEBID/140 wxwork/4.1.38 MicroMessenger/7.0.1 NetType/WIFI Language/zh Lang/zh ColorScheme/Light wwmver/3.26.38.639"
        /// 电费房间查询请求头 User-Agent
        public static let roomUserAgent = "Mozilla/5.0 (Linux; Android 15; V2232A Build/AP3A.240905.015.A2; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/134.0.6998.136 Mobile Safari/537.36 XWEB/1340125 MMWEBSDK/20250201 MMWEBID/140 wxwork/4.1.38 MicroMessenger/7.0.1 NetType/WIFI Language/zh Lang/zh ColorScheme/Light wwmver/3.26.38.639"

        /// 预置可选校区列表
        public static let predefinedAreas: [(area: String, areaname: String, aid: String)] = [
            ("西太湖校区", "西太湖校区", "0030000000002501"),
            ("武进校区", "武进校区", "0030000000002502"),
            ("西太湖校区1-7,10-11", "西太湖校区1-7,10-11", "0030000000002503")
        ]
    }

    enum CampusCard {
        public static let baseURL = URL(string: "https://yktwx.cczu.edu.cn")!
        public static let oauthBasicAuthorization = "Basic " + Data("mobile_service_platform:mobile_service_platform_secret".utf8).base64EncodedString()
        /// 登录页（进入 `/plat/shouyeUser` 前的入口，用于建立 WAF/会话 Cookie）
        public static let platLoginPath = "/plat/login"
        /// 登录后的 H5 首页路由
        public static let shouyeUserPath = "/plat/shouyeUser"
        public static let oauthTokenPath = "/berserker-auth/oauth/token"
        public static let numberKeyboardPath = "/berserker-secure/keyboard"
        public static let currentUserPath = "/berserker-base/user"
        public static let homeSchemeInfoPath = "/berserker-app/appScheme/info"
        public static let queryWaterCardPath = "/berserker-app/ykt/tsm/queryCard"
        public static let feeItemPath = "/charge/feeitem/singleFeeitem"
        public static let feeOptionsPath = "/charge/feeitem/getThirdData"
        public static let electricityQueryType = "IEC"
        public static let accessSource = "h5"

        /// 伪装浏览器 UA（抓包确认可过雷池 WAF：短 UA / curl 等会返回 403）
        public static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.4 Mobile/15E148 Safari/604.1"
        public static let loginReferer = "\(baseURL.absoluteString)\(platLoginPath)?synAccessSource=h5&loginFrom=h5&type=logout"
        public static let homeReferer = "\(baseURL.absoluteString)\(shouyeUserPath)"

        /// 按抓包构造 yktwx 请求的浏览器请求头（含绕过 WAF 所需的 UA 与 Sec-Fetch 系列）
        public static func browserHeaders(
            referer: String = loginReferer,
            document: Bool = false
        ) -> [String: String] {
            [
                "User-Agent": userAgent,
                "Accept": document ? "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" : "*/*",
                "Accept-Language": "zh-CN,zh-Hans;q=0.9",
                "Sec-Fetch-Site": "same-origin",
                "Sec-Fetch-Mode": document ? "navigate" : "cors",
                "Sec-Fetch-Dest": document ? "document" : "empty",
                "Sec-GPC": "1",
                "Priority": "u=3, i",
                "synAccessSource": accessSource,
                "synjones-agent": accessSource,
                "Referer": referer
            ]
        }
    }

    enum LibrarySeat {
        public static let baseURL = URL(string: "http://zuowei.cczu.edu.cn")!
        public static let ssoService = "http://zuowei.cczu.edu.cn/remote//static/casAuth/getServiceByVerifyTicket/casLogin"
        /// 座位系统 CAS 入口（与网页版一致）。必须先访问它，让服务端在会话中
        /// 记录 redirectUrl，否则 CAS 认证后 token 不会写入 URL fragment。
        public static let casEntry = "http://zuowei.cczu.edu.cn/remote/static/sso/login"
        public static let vueService = "http://zuowei.cczu.edu.cn/libseat/#/login"
        public static let referer = "http://zuowei.cczu.edu.cn/libseat/"
        public static let loginType = "MOBILE"

        public static let ssoAuthPath = "/rest/ssoAuth"
        public static let userPath = "/rest/v2/user"
        public static let filtersPath = "/rest/v2/free/filters"
        public static let floorsPath = "/rest/v2/room/floors"
        public static let statsPath = "/rest/v2/room/stats2"
        public static let layoutPath = "/rest/v2/room/layoutByDate"
        public static let searchSeatsPath = "/rest/v2/searchSeats"
        public static let timeAllowedPath = "/rest/v2/timeAllowedForSeat"
        public static let startTimesPath = "/rest/v2/startTimesForSeat"
        public static let endTimesPath = "/rest/v2/endTimesForSeat"
        public static let reservationsPath = "/rest/v2/user/reservations"
        /// 预约历史：`/rest/v2/history/{page}/{pageSize}?page=&pageSize=&token=`
        public static let historyPath = "/rest/v2/history"
        public static let cancelPath = "/rest/v2/cancel"
        public static let freeBookPath = "/rest/v2/freeBook"
        public static let captchaPath = "/cap/captcha"
        public static let checkCaptchaPath = "/cap/checkCaptcha"
    }
}
