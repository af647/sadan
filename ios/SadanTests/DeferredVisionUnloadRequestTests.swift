import XCTest
@testable import Sadan

final class DeferredVisionUnloadRequestTests: XCTestCase {
    func testBusyUnloadIsDeferredUntilOperationFinishes() {
        var request = DeferredVisionUnloadRequest()

        XCTAssertTrue(request.requestIfBusy(true))
        XCTAssertTrue(request.isPending)

        // analyze() consumes the request from defer after leaving its active section.
        XCTAssertTrue(request.consume())
        XCTAssertFalse(request.isPending)
        XCTAssertFalse(request.consume())
    }

    func testMultipleBusyUnloadRequestsCoalesce() {
        var request = DeferredVisionUnloadRequest()

        XCTAssertTrue(request.requestIfBusy(true))
        XCTAssertTrue(request.requestIfBusy(true))
        XCTAssertTrue(request.consume())
        XCTAssertFalse(request.consume())
    }

    func testIdleUnloadDoesNotCreateDeferredRequest() {
        var request = DeferredVisionUnloadRequest()

        XCTAssertFalse(request.requestIfBusy(false))
        XCTAssertFalse(request.isPending)
        XCTAssertFalse(request.consume())
    }
}
