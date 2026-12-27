import XCTest
import CoreBluetooth
@testable import InVanDon

final class SpeedTests: XCTestCase {
    @MainActor func testHistoryPersistsByAccountAndOrder() async throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName:suite))
        defer { store.removePersistentDomain(forName:suite) }
        let h = PrintHistory(store:store)
        XCTAssertFalse(h.contains(account:"one",id:"A"))
        h.mark(account:"one",id:"A")
        h.mark(account:"one",id:"A")
        let restored = PrintHistory(store:store)
        XCTAssertTrue(restored.contains(account:"one",id:"A"))
        XCTAssertFalse(restored.contains(account:"two",id:"A"))
        XCTAssertFalse(restored.contains(account:"one",id:"B"))
        h.mark(account:"",id:"A")
        XCTAssertFalse(h.contains(account:"",id:"A"))
    }

    @MainActor func testSingleUseAndCoalescing() async throws {
        let d = Draft(id:"1",name:"Test")
        var requests = 0
        let q = LabelBuffer { _ in
            requests += 1
            return Data([UInt8(requests)])
        }
        q.prepare([d,d])
        q.prepare([d])
        let first = try await q.take(d)
        XCTAssertEqual(requests,1)
        XCTAssertEqual(first,Data([1]))
        let second = try await q.take(d)
        XCTAssertEqual(second,Data([2]))
        q.clear()
    }

    @MainActor func testExpiryAndLogoutDiscardPreparedLabels() async throws {
        let d = Draft(id:"1",name:"Test")
        var t: TimeInterval = 0
        var requests = 0
        let q = LabelBuffer(now:{ t }) { _ in
            requests += 1
            return Data([UInt8(requests)])
        }
        q.prepare([d])
        try await Task.sleep(nanoseconds:50_000_000)
        XCTAssertEqual(requests,1)
        t += 61
        let afterExpiry = try await q.take(d)
        XCTAssertEqual(afterExpiry,Data([2]))
        q.prepare([d])
        try await Task.sleep(nanoseconds:50_000_000)
        XCTAssertEqual(requests,3)
        q.clear()
        let afterLogout = try await q.take(d)
        XCTAssertEqual(afterLogout,Data([4]))
    }

    @MainActor func testFastServiceAndPacketSizes() async throws {
        XCTAssertTrue(Printer.isVirtual([CBAdvertisementDataServiceUUIDsKey:[Printer.fastService]]))
        let job = Data(repeating:0x55,count:174080)
        for mtu in [20,180,244,512] {
            let frames = try PreviewPackets.frames(job,mtu:mtu)
            XCTAssertFalse(frames.isEmpty)
            XCTAssertTrue(frames.allSatisfy { (9...mtu).contains($0.count) })
            XCTAssertTrue(frames.allSatisfy { $0.prefix(4) == frames[0].prefix(4) })
        }
        XCTAssertThrowsError(try PreviewPackets.frames(job,mtu:19))
    }
}
