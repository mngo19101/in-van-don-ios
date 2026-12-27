import XCTest
import PDFKit
import WebKit
import CoreBluetooth
@testable import InVanDon

final class A7Tests: XCTestCase {
    @MainActor func testVirtualPrinterBeforeLogin() async throws {
        XCTAssertTrue(Printer.isVirtual([CBAdvertisementDataServiceUUIDsKey:[Printer.virtualService]]))
        XCTAssertTrue(Printer.isVirtual([CBAdvertisementDataServiceDataKey:[Printer.virtualService:Data()]]))
        XCTAssertFalse(Printer.isVirtual([CBAdvertisementDataServiceUUIDsKey:[CBUUID(string:"180A")]]))
    }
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

    @MainActor func testDraftBarcode() async throws {
        let p = Paper("74x105","203")
        let mock = Draft(id:"123456789012",name:"Nguyễn Thị Mai")
        let pdf = try p.draftLabel(mock)
        let doc = try XCTUnwrap(PDFDocument(data:pdf))
        XCTAssertEqual(doc.pageCount,1)
        XCTAssertTrue(doc.string?.contains(mock.id) == true)
        XCTAssertThrowsError(try p.draftLabel(Draft(id:"",name:"An")))
        let job = try p.job(pdf)
        XCTAssertTrue(job.starts(with:Data("SIZE 74 mm,105 mm".utf8)))
        let bitmap = try XCTUnwrap(job.range(of:Data("BITMAP 8,8,72,824,0,".utf8)))
        let row = bitmap.upperBound + 72 * 480
        let line = job[row..<(row+72)]
        let first = try XCTUnwrap(line.firstIndex(where: { $0 != 255 }))
        let last = try XCTUnwrap(line.lastIndex(where: { $0 != 255 }))
        XCTAssertGreaterThan(last-first,40,"The barcode must span most of the label width")
        let folder = try FileManager.default.url(for:.documentDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        try pdf.write(to:folder.appendingPathComponent("A7-sample.pdf"))
        try job.write(to:folder.appendingPathComponent("A7-test.bin"))
        for (size,dpi,code) in [("74x105","300","VTP123456789VN"),("70x100","203","12345678901"),("75x100","203","A12345678")] {
            let variant = Paper(size,dpi)
            let source = try variant.draftLabel(Draft(id:code,name:"Khách thử"))
            try variant.job(source).write(to:folder.appendingPathComponent("A7-"+code+".bin"))
            let document = PDFDocument()
            try variant.append(source,to:document)
            try XCTUnwrap(document.dataRepresentation()).write(to:folder.appendingPathComponent("A7-"+code+".pdf"))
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
        let body = """
          const answer = await window.webkit.messageHandlers.ios.postMessage({action:'boot'});
          const title = document.querySelector('#login h1').textContent;
          const loaded = document.getElementById('sentImage').naturalWidth > 0;
          const styled = getComputedStyle(document.querySelector('.hero')).backgroundColor;
          return [title, !!answer.printer, loaded, styled, document.getElementById('label').value].join('|');
        """
        let status: String = try await withCheckedThrowingContinuation { continuation in
            view.callAsyncJavaScript(body,arguments:[:],in:nil,in:.page) { result in
                switch result {
                case .success(let value): continuation.resume(returning:value as? String ?? "")
                case .failure(let error): continuation.resume(throwing:error)
                }
            }
        }
        XCTAssertEqual(status,"In vận đơn|true|true|rgb(200, 16, 46)|official")
        let picked = try await view.evaluateJavaScript("""
          items = [{id:'a',name:'Nguyễn An'},{id:'b',name:'Nguyễn An'},{id:'c',name:'Lê Hà'}];
          render();
          document.querySelector('.pick').click();
          document.getElementById('search').value='le ha';
          document.getElementById('search').dispatchEvent(new Event('input'));
          document.getElementById('toggleAll').click();
          Array.from(selected).join(',');
        """)
        XCTAssertEqual(picked as? String,"a,c")
        let states = try await view.evaluateJavaScript("""
          window.eventFromApp('printed',{id:'b'});
          document.getElementById('search').value='';
          render();
          Array.from(document.querySelectorAll('.print-state'),e=>e.textContent).join('|');
        """)
        XCTAssertEqual(states as? String,"Chưa in|Đã in|Chưa in")
    }
}
