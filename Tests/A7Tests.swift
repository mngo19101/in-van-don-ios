import XCTest
import PDFKit
import WebKit
@testable import InVanDon

final class A7Tests: XCTestCase {
    func testDraftsAreNotMergedByName() throws {
        let rows: [Object] = [["ORDER_NUMBER":"A","RECEIVER_FULLNAME":"An","ORDER_STATUS":-100],
                              ["ORDER_NUMBER":"B","RECEIVER_FULLNAME":"An","ORDER_STATUS":"-100"],
                              ["ORDER_NUMBER":"C","RECEIVER_FULLNAME":"An","ORDER_STATUS":101]]
        let page = try Draft.read(["data":["data":["LIST_ORDER":rows],"totalElements":3] as Object])
        XCTAssertEqual(page.drafts.map(\.id), ["A","B"])
        XCTAssertEqual(page.count,3)
        XCTAssertEqual(page.total,3)
        XCTAssertThrowsError(try Draft.read(["data":["other":4]]))
        let query = Draft.query(page:2,start:"01/02/2026",end:"10/02/2026")
        XCTAssertEqual(query.string("ORDER_STATUS"),"-100")
        XCTAssertEqual(query.string("PAGE_INDEX"),"2")
    }

    @MainActor func testLinksAndSelection() async throws {
        XCTAssertFalse(ViettelPost.validLink(URL(string:"https://viettelpost.vn.invalid/a")!))
        XCTAssertFalse(ViettelPost.validLink(URL(string:"http://api.viettelpost.vn")!))
        XCTAssertTrue(ViettelPost.validLink(URL(string:"https://digitalize.viettelpost.vn/a")!))
        let args = ViettelPost.printBody("A")
        XCTAssertEqual(args.string("TYPE"),"100")
        XCTAssertTrue(args.string("ORDER_NUMBER").hasPrefix("A,"))
        XCTAssertEqual(args.string("PRINT_COPY"),"1")
        let drafts = ["A":Draft(id:"A",name:"Mai"),"B":Draft(id:"B",name:"Mai")]
        XCTAssertEqual(try Home.selection(["B","A"],in:drafts).map(\.id),["B","A"])
        XCTAssertThrowsError(try Home.selection(["A","A"],in:drafts))
        XCTAssertThrowsError(try Home.selection(["X"],in:drafts))
    }

    @MainActor func testLabelJobs() async throws {
        for size in ["74x105","75x100","70x100"] {
            for dpi in ["203","300"] {
                let p = Paper(size,dpi)
                let pdf = p.testSheet()
                let payload = try p.job(pdf)
                let header = Data(",\(p.columns/8),\(p.rows),0,".utf8)
                let range = try XCTUnwrap(payload.range(of:header))
                XCTAssertEqual(payload.count-range.upperBound,p.columns/8*p.rows+Data("\r\nPRINT 1,1\r\n".utf8).count)
                let combo = PDFDocument()
                for _ in 0..<3 { try p.append(pdf,to:combo) }
                XCTAssertEqual(combo.pageCount,3)
                XCTAssertEqual(combo.page(at:0)!.bounds(for:.mediaBox).width,p.page.width,accuracy:1)
                XCTAssertThrowsError(try p.job(Data("invalid".utf8)))
                XCTAssertThrowsError(try p.job(combo.dataRepresentation()!))
                let blank = UIGraphicsPDFRenderer(bounds:p.page).pdfData { $0.beginPage() }
                XCTAssertThrowsError(try p.job(blank))
            }
        }
    }

    @MainActor func testOnDeviceWebBridge() async throws {
        let home = Home()
        home.loadViewIfNeeded()
        let view = try XCTUnwrap(home.web)
        for _ in 0..<100 {
            if let active = try? await view.evaluateJavaScript("typeof window.eventFromApp === 'function' && !!document.getElementById('machine').textContent") as? Bool, active { break }
            try await Task.sleep(nanoseconds:100_000_000)
        }
        let status = try await view.callAsyncJavaScript("""
          const answer = await window.webkit.messageHandlers.ios.postMessage({action:'boot'});
          const title = document.querySelector('#login h1').textContent;
          const loaded = document.getElementById('sentImage').naturalWidth > 0;
          return answer.printer && loaded ? title : 'error';
        """,arguments:[:],in:nil,contentWorld:.page)
        XCTAssertEqual(status as? String,"In vận đơn")
    }
}
