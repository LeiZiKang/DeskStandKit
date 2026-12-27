import XCTest
@testable import DeskStandKit

@MainActor
final class DeskStandCutoutDeliveryTests: XCTestCase {
    func testEdgeWaitsUntilTheViewUpdateReturns() async {
        let delivery = DeskStandCutoutDelivery()
        var edges: [DeskStandCutoutEdge] = []
        delivery.onChange = { edges.append($0) }
        delivery.submit(.none)
        XCTAssertTrue(edges.isEmpty)
        await delivery.pending?.value
        XCTAssertEqual(edges, [.none])
        delivery.submit(.none)
        XCTAssertNil(delivery.pending)
    }

    func testRapidRotationDeliversOnlyTheLatestEdge() async {
        let delivery = DeskStandCutoutDelivery()
        var edges: [DeskStandCutoutEdge] = []
        delivery.onChange = { edges.append($0) }
        delivery.submit(.leading)
        delivery.submit(.trailing)
        delivery.submit(.trailing)
        XCTAssertTrue(edges.isEmpty)
        await delivery.pending?.value
        XCTAssertEqual(edges, [.trailing])

        delivery.submit(.leading)
        delivery.submit(.trailing)
        await delivery.pending?.value
        XCTAssertEqual(edges, [.trailing])
    }

    func testDetachCancelsTheOldNotificationAndReattachmentReportsAgain() async {
        let delivery = DeskStandCutoutDelivery()
        var edges: [DeskStandCutoutEdge] = []
        delivery.onChange = { edges.append($0) }
        delivery.submit(.leading)
        await delivery.pending?.value
        delivery.submit(.trailing)
        let retired = delivery.pending
        delivery.reset()
        delivery.submit(.leading)
        let current = delivery.pending
        await retired?.value
        await current?.value
        XCTAssertEqual(edges, [.leading, .leading])
    }

    func testReplacementAndReentrantDelivery() async {
        let delivery = DeskStandCutoutDelivery()
        delivery.onChange = { _ in XCTFail("Retired callback") }
        delivery.submit(.leading)
        var edges: [DeskStandCutoutEdge] = []
        delivery.onChange = { [weak delivery] edge in
            edges.append(edge)
            if edge == .leading { delivery?.submit(.trailing) }
        }
        await delivery.pending?.value
        await delivery.pending?.value
        XCTAssertEqual(edges, [.leading, .trailing])
    }

    func testPendingTaskDoesNotRetainItsOwner() async {
        var owner: DeskStandCutoutDelivery? = DeskStandCutoutDelivery()
        let probe = { [weak owner] in owner }
        owner?.onChange = { _ in XCTFail("Callback after deallocation") }
        owner?.submit(.trailing)
        let pending = owner?.pending
        owner = nil
        XCTAssertNil(probe())
        await pending?.value
    }
}
