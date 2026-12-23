import Foundation

public struct CampusCardKeyboard: Decodable, Sendable {
    public let numberKeyboard: String
    public let numberKeyboardImage: [Data]

    enum CodingKeys: String, CodingKey { case numberKeyboard, numberKeyboardImage }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        numberKeyboard = try container.decode(String.self, forKey: .numberKeyboard)
        let encodedImages = try container.decode([String].self, forKey: .numberKeyboardImage)
        numberKeyboardImage = try encodedImages.map { encoded in
            guard let data = Data(base64Encoded: encoded) else {
                throw DecodingError.dataCorruptedError(forKey: .numberKeyboardImage, in: container, debugDescription: "Invalid keyboard image")
            }
            return data
        }
    }
}

public struct CampusCardUser: Decodable, Sendable {
    public let id: Int?
    public let account: String?
    public let name: String?
    public let sno: String?
    public let cardAccount: String?

    enum CodingKeys: String, CodingKey { case id, account, name, sno, cardAccount }
}

public struct CampusCardBalance: Decodable, Sendable, Identifiable {
    public let account: String
    public let name: String?
    public let balance: Double?
    public let status: Int?
    public let cardType: String?
    public let studentNumber: String?

    public var id: String { account }

    enum CodingKeys: String, CodingKey {
        case account, name, balance = "db_balance", status = "acc_status"
        case cardType = "cardtype", studentNumber = "sno"
    }
}

public struct CampusCardBalanceResponse: Decodable, Sendable {
    public let code: Int
    public let success: Bool
    public let message: String?
    public let cards: [CampusCardBalance]

    enum CodingKeys: String, CodingKey { case code, success, message = "msg", data }
    private enum DataKeys: String, CodingKey { case card }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decode(Int.self, forKey: .code)
        success = try container.decode(Bool.self, forKey: .success)
        message = try container.decodeIfPresent(String.self, forKey: .message)
        let data = try container.nestedContainer(keyedBy: DataKeys.self, forKey: .data)
        cards = try data.decode([CampusCardBalance].self, forKey: .card)
    }
}

public struct CampusFeeOption: Codable, Sendable, Equatable, Identifiable {
    public let name: String
    public let value: String

    public var id: String { value }

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct CampusFeeItem: Decodable, Sendable, Identifiable {
    public let feeItemID: Int
    public let name: String
    public let status: Int?
    public let billingUnit: String?

    public var id: Int { feeItemID }

    enum CodingKeys: String, CodingKey {
        case feeItemID = "feeitemid", name, status, billingUnit = "billing_unit"
    }
}

public struct CampusElectricityResult: Decodable, Sendable {
    public let message: String
    public let code: Int
    public let displayData: [String: String]
    public let roomID: String?
    public let campusID: String?
    public let buildingID: String?
    public let totalElectricity: String?
    public let usedElectricity: String?

    public var remainingElectricity: String? { displayData["剩余电量"] }

    enum CodingKeys: String, CodingKey { case message = "msg", code, map }
    private enum MapKeys: String, CodingKey { case showData, data }
    private enum DetailKeys: String, CodingKey {
        case roomID = "room_id", campusID = "xiaoqu_id", buildingID = "loudong_id"
        case totalElectricity = "allAmp", usedElectricity = "usedAmp"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try container.decode(String.self, forKey: .message)
        code = try container.decode(Int.self, forKey: .code)
        let map = try container.nestedContainer(keyedBy: MapKeys.self, forKey: .map)
        displayData = try map.decode([String: String].self, forKey: .showData)
        let detail = try map.nestedContainer(keyedBy: DetailKeys.self, forKey: .data)
        roomID = try detail.decodeIfPresent(String.self, forKey: .roomID)
        campusID = try detail.decodeIfPresent(String.self, forKey: .campusID)
        buildingID = try detail.decodeIfPresent(String.self, forKey: .buildingID)
        totalElectricity = try detail.decodeIfPresent(String.self, forKey: .totalElectricity)
        usedElectricity = try detail.decodeIfPresent(String.self, forKey: .usedElectricity)
    }
}

struct CampusFeeOptionsResponse: Decodable, Sendable {
    struct Payload: Decodable, Sendable {
        let data: [CampusFeeOption]
    }
    let message: String
    let code: Int
    let map: Payload

    enum CodingKeys: String, CodingKey { case message = "msg", code, map }
}
