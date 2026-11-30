import XCTest
@testable import MarketPulse

final class ServerAddressTests: XCTestCase {
    func testOriginKeepsOnlySchemeHostAndPort() {
        XCTAssertEqual(ServerAddress.origin("https://stock.example.com")?.absoluteString, "https://stock.example.com/")
        XCTAssertEqual(ServerAddress.origin(" https://pulse.example.com:8443/ ")?.absoluteString, "https://pulse.example.com:8443/")
    }

    func testOriginRejectsAnythingElse() {
        let rejected = ["", "stock.example.com", "http://stock.example.com", "https://", "https://user:pass@stock.example.com",
                        "https://stock.example.com/api", "https://stock.example.com/?next=1", "https://stock.example.com/#top",
                        "https://stock.example.com:0", "https://stock.example.com:70000"]
        for value in rejected { XCTAssertNil(ServerAddress.origin(value), value) }
    }

    func testSameOriginIgnoresCaseAndPortSpelling() {
        let origin = ServerAddress.origin("https://Stock.Example.com:8443")!
        XCTAssertTrue(ServerAddress.isSameOrigin(URL(string: "https://stock.example.com:8443/api/session")!, as: origin))
        XCTAssertFalse(ServerAddress.isSameOrigin(URL(string: "https://stock.example.com/")!, as: origin))
        XCTAssertFalse(ServerAddress.isSameOrigin(URL(string: "http://stock.example.com:8443/")!, as: origin))
        XCTAssertFalse(ServerAddress.isSameOrigin(URL(string: "https://stock.example.com:8443@evil.example/")!, as: origin))
    }

    func testLabelNamesHostAndExplicitPort() {
        XCTAssertEqual(ServerAddress.label(URL(string: "https://pulse.example.com:8443/")!), "pulse.example.com:8443")
        XCTAssertEqual(ServerAddress.label(URL(string: "https://stock.example.com/")!), "stock.example.com")
    }
}
