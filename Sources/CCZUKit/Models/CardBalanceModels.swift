import Foundation

/// 一卡通（校园卡）余额信息
///
/// 对应一网通办首页「一卡通」卡片（`ydmh/common/post/syykt`）返回的 `num1` / `num2` / `num3`，
/// 配置中标签依次为「余额」「本月消费」「总资产」。
public struct CardBalance: Codable, Sendable, Equatable {
    /// 余额（num1）
    public let balance: Double
    /// 本月消费（num2）
    public let monthlyConsumption: Double
    /// 总资产（num3）
    public let totalAssets: Double
    /// 一卡通详情页地址（num1.url，如 `http://ywtb.cczu.edu.cn/pc/ykt/ykt.html`）
    public let detailURL: String?

    public init(
        balance: Double,
        monthlyConsumption: Double,
        totalAssets: Double,
        detailURL: String? = nil
    ) {
        self.balance = balance
        self.monthlyConsumption = monthlyConsumption
        self.totalAssets = totalAssets
        self.detailURL = detailURL
    }
}
