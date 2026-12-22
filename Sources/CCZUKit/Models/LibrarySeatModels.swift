import Foundation

/// 图书馆座位系统的独立登录凭据。
///
/// 图书馆账号可能与教务企业微信账号不同，因此不复用 Account 实例。
public struct LibrarySeatCredentials: Sendable, Equatable {
    public let username: String
    public let password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public struct LibraryAPIResponse<Value: Decodable & Sendable>: Decodable, Sendable {
    public let status: String
    public let data: Value
    public let message: String
    public let code: String

    enum CodingKeys: String, CodingKey { case status, data, message, code }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try Self.decodeString(container, forKey: .status)
        data = try container.decode(Value.self, forKey: .data)
        message = (try? Self.decodeString(container, forKey: .message)) ?? ""
        code = (try? Self.decodeString(container, forKey: .code)) ?? "0"
        guard status.lowercased() == "success" || status == "0" || code == "0" else {
            throw CCZUError.unknown(message.isEmpty ? "图书馆接口请求失败" : message)
        }
    }

    private static func decodeString(_ container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) throws -> String {
        if let value = try container.decodeIfPresent(String.self, forKey: key) { return value }
        if let value = try container.decodeIfPresent(Int.self, forKey: key) { return String(value) }
        if let value = try container.decodeIfPresent(Bool.self, forKey: key) { return value ? "true" : "false" }
        throw DecodingError.valueNotFound(String.self, .init(codingPath: container.codingPath, debugDescription: "Missing \(key)"))
    }
}

public struct LibraryBuilding: Codable, Sendable, Equatable {
    public let id: Int
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        id = try container.decode(Int.self)
        name = try container.decode(String.self)
    }
}

public struct LibraryRoom: Codable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let buildingId: Int?
    public let floorId: Int?

    public init(id: Int, name: String, buildingId: Int? = nil, floorId: Int? = nil) {
        self.id = id
        self.name = name
        self.buildingId = buildingId
        self.floorId = floorId
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        id = try container.decode(Int.self)
        name = try container.decode(String.self)
        buildingId = try container.decodeIfPresent(Int.self)
        floorId = try container.decodeIfPresent(Int.self)
    }
}

public struct LibraryFloor: Codable, Sendable, Equatable {
    public let buildingId: Int
    public let building: String
    public let floorId: Int
    public let floorName: String
    public let floorNumber: Int

    enum CodingKeys: String, CodingKey { case buildingId, building, floorId, floorName, floorNumber = "floorNum" }
}

public struct LibrarySeat: Codable, Sendable, Equatable {
    public let roomId: Int?
    public let roomName: String?
    public let id: Int
    public let name: String
    public let type: String
    public let status: String
    public let window: Bool
    public let power: Bool
    public let computer: Bool
    public let local: Bool
    public let enabled: Bool
    public let direction: Int?
}

public struct LibrarySeatTime: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: Int
    public let value: String

    private enum CodingKeys: String, CodingKey { case id, value }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let id = try? container.decode(Int.self, forKey: .id) {
            self.id = id
        } else {
            self.id = try Int(container.decode(String.self, forKey: .id)) ?? 0
        }
        self.value = try container.decode(String.self, forKey: .value)
    }

    public init(id: Int, value: String) {
        self.id = id
        self.value = value
    }
}

public struct LibraryCaptcha: Sendable {
    public let imageData: Data

    public init(imageData: Data) {
        self.imageData = imageData
    }
}

/// 点选验证码挑战。
///
/// `token` 即预约时 `reserveSeat(authId:)` 需要的 authId。
/// `wordImageData` 是「请依次点击」的提示图，`imageData` 是需要点选的背景图。
public struct LibraryCaptchaChallenge: Identifiable, Sendable {
    public let token: String
    public let wordCheckCount: Int
    public let wordImageData: Data
    public let imageData: Data

    public var id: String { token }

    public init(token: String, wordCheckCount: Int, wordImageData: Data, imageData: Data) {
        self.token = token
        self.wordCheckCount = wordCheckCount
        self.wordImageData = wordImageData
        self.imageData = imageData
    }
}

public struct LibraryCaptchaPoint: Codable, Sendable, Equatable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

public struct LibraryRoomLayout: Codable, Sendable {
    public let id: Int
    public let name: String
    public let columns: Int
    public let rows: Int
    public let layout: [String: LibrarySeat]

    enum CodingKeys: String, CodingKey { case id, name, columns = "cols", rows, layout }
}

public struct LibraryUser: Codable, Sendable {
    public let id: Int
    public let name: String
    public let username: String
    public let checkedIn: Bool
}

public struct LibraryReservation: Codable, Sendable {
    public let id: Int
    public let receipt: String?
    public let onDate: String
    public let seatId: Int?
    public let status: String?
    public let location: String?
    public let begin: String?
    public let end: String?
    public let actualBegin: String?
    public let awayBegin: String?
    public let awayEnd: String?
    public let userEnded: Bool?
    public let message: String?

    enum CodingKeys: String, CodingKey {
        case id, receipt
        case onDate
        case date
        case seatId
        case status
        case stat
        case location
        case loc
        case begin, end, actualBegin, awayBegin, awayEnd, userEnded, message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        receipt = try container.decodeIfPresent(String.self, forKey: .receipt)
        let onDateValue = try container.decodeIfPresent(String.self, forKey: .onDate)
        let dateValue = try container.decodeIfPresent(String.self, forKey: .date)
        onDate = onDateValue ?? dateValue ?? ""
        seatId = try container.decodeIfPresent(Int.self, forKey: .seatId)
        let statusValue = try container.decodeIfPresent(String.self, forKey: .status)
        let statValue = try container.decodeIfPresent(String.self, forKey: .stat)
        status = statusValue ?? statValue
        let locationValue = try container.decodeIfPresent(String.self, forKey: .location)
        let locValue = try container.decodeIfPresent(String.self, forKey: .loc)
        location = locationValue ?? locValue
        begin = try container.decodeIfPresent(String.self, forKey: .begin)
        end = try container.decodeIfPresent(String.self, forKey: .end)
        actualBegin = try container.decodeIfPresent(String.self, forKey: .actualBegin)
        awayBegin = try container.decodeIfPresent(String.self, forKey: .awayBegin)
        awayEnd = try container.decodeIfPresent(String.self, forKey: .awayEnd)
        userEnded = try container.decodeIfPresent(Bool.self, forKey: .userEnded)
        message = try container.decodeIfPresent(String.self, forKey: .message)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(receipt, forKey: .receipt)
        try container.encode(onDate, forKey: .onDate)
        try container.encodeIfPresent(seatId, forKey: .seatId)
        try container.encodeIfPresent(status, forKey: .status)
        try container.encodeIfPresent(location, forKey: .location)
        try container.encodeIfPresent(begin, forKey: .begin)
        try container.encodeIfPresent(end, forKey: .end)
        try container.encodeIfPresent(actualBegin, forKey: .actualBegin)
        try container.encodeIfPresent(awayBegin, forKey: .awayBegin)
        try container.encodeIfPresent(awayEnd, forKey: .awayEnd)
        try container.encodeIfPresent(userEnded, forKey: .userEnded)
        try container.encodeIfPresent(message, forKey: .message)
    }
}

public struct LibraryCancelResult: Codable, Sendable {
    public let totalCancelled: Int
    public let allowedCancel: Int
}
