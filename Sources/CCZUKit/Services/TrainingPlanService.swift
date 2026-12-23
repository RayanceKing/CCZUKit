import Foundation

extension JwqywxApplication {
    /// 获取并缓存培养方案（含磁盘缓存）
    public func getTrainingPlan(forceRefresh: Bool = false) async throws -> TrainingPlan {
        if !forceRefresh, let cached = trainingPlanCache { return cached }
        guard let authId = authorizationId else { throw CCZUError.notLoggedIn }
        guard let stuNum = studentNumber else { throw CCZUError.notLoggedIn }

        // 先尝试读取磁盘缓存
        if !forceRefresh, let disk = TrainingPlanDiskCache.load(studentNumber: stuNum) {
            trainingPlanCache = disk
            return disk
        }

        // 真实端点 - 清理参数空格，并复用学生基本信息填充必需字段
        let url = CCZUConstants.Jwqywx.trainingPlanURL
        let cleanStudentNumber = stuNum.trimmingCharacters(in: .whitespacesAndNewlines)
        var requestData: [String: String] = [
            // 先尝试用授权ID作为 xh（部分实现以内部ID查询更稳定）
            "xh": authId,
            "yhid": authId
        ]

        let basic = try await getStudentBasicInfo()
        guard let info = basic.message.first else { throw CCZUError.missingData("学生基本信息") }
        requestData["nj"] = String(info.grade)
        requestData["xz"] = String(info.studyLength)
        if !info.majorCode.isEmpty { requestData["zydm"] = info.majorCode }
        var (data, _) = try await postAuthenticatedJSON(url: url, json: requestData)
        lastTrainingPlanRawResponse = String(data: data, encoding: .utf8)

        var plan: TrainingPlan
        do {
            plan = try TrainingPlanParser.parse(from: data, basicInfo: info)
        } catch {
            // 若失败或返回空数组，回退用学号作为 xh 再试一次
            requestData["xh"] = cleanStudentNumber
            let retry = try await postAuthenticatedJSON(url: url, json: requestData)
            data = retry.0
            if let responseString = String(data: data, encoding: .utf8) {
                lastTrainingPlanRawResponse = responseString
            }
            plan = try TrainingPlanParser.parse(from: data, basicInfo: info)
        }
        trainingPlanCache = plan
        TrainingPlanDiskCache.save(plan, studentNumber: stuNum)
        return plan
    }

    /// 预取培养方案（触发网络并落盘）
    @discardableResult
    public func prefetchTrainingPlan() async throws -> TrainingPlan {
        guard let _ = authorizationId, let _ = studentNumber else { throw CCZUError.notLoggedIn }
        return try await getTrainingPlan()
    }

    /// 清除培养方案缓存
    public func clearTrainingPlanCache() {
        trainingPlanCache = nil
    }

    /// 删除磁盘缓存
    public func deleteTrainingPlanDiskCache() {
        guard let stuNum = studentNumber else { return }
        TrainingPlanDiskCache.remove(studentNumber: stuNum)
    }
}

/// 培养方案磁盘缓存（按学号存储），供页面在发起网络请求前同步读取
public enum TrainingPlanDiskCache {
    private static func cacheURL(studentNumber: String) -> URL? {
        let fm = FileManager.default
        guard let base = try? fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else {
            return nil
        }
        let dir = base.appendingPathComponent(CCZUConstants.Jwqywx.cacheDirectoryName, isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let trimmed = studentNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return dir.appendingPathComponent("\(CCZUConstants.Jwqywx.trainingPlanCachePrefix)\(trimmed)\(CCZUConstants.Jwqywx.trainingPlanCacheExtension)")
    }

    public static func load(studentNumber: String) -> TrainingPlan? {
        guard let url = cacheURL(studentNumber: studentNumber),
              FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TrainingPlan.self, from: data)
    }

    public static func save(_ plan: TrainingPlan, studentNumber: String) {
        guard let url = cacheURL(studentNumber: studentNumber),
              let data = try? JSONEncoder().encode(plan) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func remove(studentNumber: String) {
        guard let url = cacheURL(studentNumber: studentNumber) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
