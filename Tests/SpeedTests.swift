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
        let q = PrintLinks { _ in
            requests += 1
            return URL(fileURLWithPath:"/\(requests)")
        }
        q.prepare([d,d])
        q.prepare([d])
        let first = try await q.take(d)
        XCTAssertEqual(requests,1)
        XCTAssertEqual(first.lastPathComponent,"1")
        let second = try await q.take(d)
        XCTAssertEqual(second.lastPathComponent,"2")
        q.clear()
    }

    @MainActor func testExpiryAndLogoutDiscardLinks() async throws {
        let d = Draft(id:"1",name:"Test")
        var t: TimeInterval = 0
        var requests = 0
        let q = PrintLinks(now:{ t }) { _ in
            requests += 1
            return URL(fileURLWithPath:"/\(requests)")
        }
        q.prepare([d])
        try await Task.sleep(nanoseconds:50_000_000)
        XCTAssertEqual(requests,1)
        t += 601
        let afterExpiry = try await q.take(d)
        XCTAssertEqual(afterExpiry.lastPathComponent,"2")
        q.prepare([d])
        try await Task.sleep(nanoseconds:50_000_000)
        XCTAssertEqual(requests,3)
        q.clear()
        let afterLogout = try await q.take(d)
        XCTAssertEqual(afterLogout.lastPathComponent,"4")
    }

    @MainActor func testPrepareOnlyIssuesLinksAndBatchOpensSelectedOrdersInParallel() async throws {
        let rows = ["A","B","C","D"].map { Draft(id:$0,name:"Same") }
        var issued = [String](), opened = [String]()
        var active = 0, peak = 0
        let links = PrintLinks { d in
            issued.append(d.id)
            return URL(fileURLWithPath:"/"+d.id)
        }
        links.prepare(rows)
        for _ in 0..<250 where links.preparing { try await Task.sleep(nanoseconds:2_000_000) }
        XCTAssertEqual(issued,["A","B","C","D"])
        let chosen = [rows[1],rows[0],rows[3]]
        let batch = A7PrintBatch(orders:chosen,links:links) { draft,url in
            XCTAssertEqual(url.lastPathComponent,draft.id)
            opened.append(draft.id)
            active += 1
            peak = max(peak,active)
            defer { active -= 1 }
            try await Task.sleep(nanoseconds:draft.id == "B" ? 50_000_000 : 5_000_000)
            return Data(draft.id.utf8)
        }
        XCTAssertTrue(opened.isEmpty)
        for (i,draft) in chosen.enumerated() {
            let data = try await batch.next(for:draft)
            XCTAssertEqual(data,Data(draft.id.utf8))
            if i == 0 { XCTAssertEqual(Set(opened),Set(["A","B"])) }
        }
        XCTAssertEqual(peak,2)
        XCTAssertEqual(opened.count,3)
        XCTAssertFalse(opened.contains("C"))
        XCTAssertEqual(issued.count,4)
        links.clear()
    }

    @MainActor func testCancelDoesNotOpenRestOfBatch() async throws {
        let rows = ["A","B","C","D"].map { Draft(id:$0,name:"Test") }
        var opened = [String]()
        let links = PrintLinks { URL(fileURLWithPath:"/"+$0.id) }
        let batch = A7PrintBatch(orders:rows,links:links) { d,_ in
            opened.append(d.id)
            try await Task.sleep(nanoseconds:50_000_000)
            return Data([1])
        }
        let job = Task { try await batch.next(for:rows[0]) }
        for _ in 0..<50 where opened.isEmpty { try await Task.sleep(nanoseconds:1_000_000) }
        batch.cancel()
        do { _ = try await job.value; XCTFail("Cancelled batch sent data") } catch {}
        XCTAssertFalse(opened.isEmpty)
        XCTAssertTrue(Set(opened).isSubset(of:Set(["A","B"])))
        do { _ = try await batch.next(for:rows[1]); XCTFail("Restarted cancelled batch") } catch {}
    }

    @MainActor func testOnlyExplicitExpiryRetriesAndMisidentifiedLabelStops() async throws {
        let row = Draft(id:"A",name:"Test")
        var attempts = 0
        let links = PrintLinks { _ in
            attempts += 1
            return URL(fileURLWithPath:"/\(attempts)")
        }
        links.prepare([row])
        let batch = A7PrintBatch(orders:[row],links:links) { _,url in
            if url.lastPathComponent == "1" { throw ViettelPost.ExpiredLink() }
            return Data([2])
        }
        let value = try await batch.next(for:row)
        XCTAssertEqual(value,Data([2]))
        XCTAssertEqual(attempts,2)
        let bad = A7PrintBatch(orders:[row],links:links) { _,_ in throw Notice("mismatch") }
        do { _ = try await bad.next(for:row); XCTFail("Unexpected label") }
        catch let e as Notice { XCTAssertEqual(e.message,"mismatch") }
        XCTAssertEqual(attempts,3)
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
