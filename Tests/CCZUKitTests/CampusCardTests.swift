import XCTest
@testable import CCZUKit

final class CampusCardTests: XCTestCase {
    func testDecodesWaterCardBalance() throws {
        let data = Data("""
        {
          "code": 200,
          "success": true,
          "data": {
            "retcode": "0",
            "card": [{
              "account": "123456",
              "name": "Test User",
              "db_balance": 360,
              "acc_status": 0,
              "cardtype": "正式卡",
              "sno": "2400000000"
            }]
          },
          "msg": "操作成功"
        }
        """.utf8)

        let response = try JSONDecoder().decode(CampusCardBalanceResponse.self, from: data)
        XCTAssertTrue(response.success)
        XCTAssertEqual(response.cards.first?.account, "123456")
        XCTAssertEqual(response.cards.first?.balance, 360)
        XCTAssertEqual(response.cards.first?.studentNumber, "2400000000")
    }

    func testDecodesElectricityOptionsAndResult() throws {
        let optionsData = Data("""
        {
          "msg": "success",
          "code": 200,
          "map": {
            "total": [{"code": "xiaoqu_id", "level": 1, "name": "校区"}],
            "data": [{"name": "西太湖校区", "value": "23&西太湖校区"}]
          }
        }
        """.utf8)
        let options = try JSONDecoder().decode(CampusFeeOptionsResponse.self, from: optionsData)
        XCTAssertEqual(options.map.data.first?.name, "西太湖校区")
        XCTAssertEqual(options.map.data.first?.value, "23&西太湖校区")

        let resultData = Data("""
        {
          "msg": "success",
          "code": 200,
          "map": {
            "showData": {"剩余电量": "331.95"},
            "data": {
              "room_id": "10121001&1001",
              "allAmp": "331.95",
              "xiaoqu_id": "1&西太湖校区",
              "loudong_id": "12&12栋"
            }
          },
          "surplusCharge": null
        }
        """.utf8)
        let result = try JSONDecoder().decode(CampusElectricityResult.self, from: resultData)
        XCTAssertEqual(result.remainingElectricity, "331.95")
        XCTAssertEqual(result.roomID, "10121001&1001")
    }

    func testDecodesDynamicKeyboardImages() throws {
        let data = Data("""
        {"numberKeyboard":"0123456789","numberKeyboardImage":["AQID"]}
        """.utf8)
        let keyboard = try JSONDecoder().decode(CampusCardKeyboard.self, from: data)
        XCTAssertEqual(keyboard.numberKeyboard, "0123456789")
        XCTAssertEqual(keyboard.numberKeyboardImage, [Data([1, 2, 3])])
    }
}
