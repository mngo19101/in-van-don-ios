import XCTest
import UIKit
import PDFKit
import CoreImage.CIFilterBuiltins
@testable import InVanDon

#if targetEnvironment(simulator)
/// A local, closed URL protocol fixture. Any unrecognised route fails the test.
private final class Fixture: URLProtocol {
    static var page = Data()
    static var report = Data()
    static var paths: [String] = []
    static var queries: [Object] = []
    static var ids: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url else { client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return }
        Self.paths.append(url.path)
        var input = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating:0,count:2048)
            while true {
                let count = stream.read(&buffer,maxLength:2048)
                if count <= 0 { break }
                input.append(contentsOf:buffer.prefix(count))
            }
        }
        let args = (try? JSONSerialization.jsonObject(with:input)) as? Object ?? [:]
        var result: Object = [:]
        var status = 200
        switch url.path {
        case "/api/v2/Login/PasswordCaptcha":
            result = ["status":true,"verifyOtpKey":UUID().uuidString]
        case "/api/otp/sendOTP":
            result = ["status":1]
        case "/api/otp/verifyOTPV2":
            result = ["status":1,"data":UUID().uuidString]
        case "/api/Login/LoginUserPassTwoFAVerifyOtp":
            result = ["accessToken":UUID().uuidString]
        case "/api/user/ssoUpdateUser":
            result = ["error":false,"data":["TokenKey":UUID().uuidString,"UserName":"Shop mẫu"]]
        case "/api/supperapp/get-list-order-by-status-v2":
            Self.queries.append(args)
            let row: Object = ["ORDER_NUMBER":args.string("PAGE_INDEX") == "1" ? "123456789012" : "X2","ORDER_STATUS":-100,
                               "RECEIVER_FULLNAME":"An","IS_PRINTED":true]
            let page: Object = ["totalElements":2,"data":["LIST_ORDER":[row]]]
            result = ["error":false,"data":page]
        case "/api/setting/encryptLinkPrintV2":
            XCTAssertEqual(request.httpMethod,"POST")
            if args.string("TYPE") == "100" && args.string("PRINT_COPY") == "1",
               let id = args.string("ORDER_NUMBER").split(separator:",").first {
                Self.ids.append(String(id))
                if let flag = args["IS_SHOW_POSTAGE"] as? NSNumber {
                    XCTAssertNotEqual(CFGetTypeID(flag),CFBooleanGetTypeID())
                    XCTAssertEqual(flag.intValue,0)
                }
                if id == "X2" {
                    if args["IS_SHOW_POSTAGE"] != nil { status = 400 }
                    else { result = ["error":false,"data":["enCryptUrl":"https://digitalize.viettelpost.vn/sample.pdf"]] }
                } else {
                    XCTAssertNotNil(args["IS_SHOW_POSTAGE"])
                    result = ["error":false,"data":["enCryptUrl":"https://print.viettelpost.vn/report?type=100&bill=example&printCopy=1"]]
                }
            }
        case "/sample.pdf","/report":
            XCTAssertEqual(request.httpMethod,"GET")
            if url.path == "/report" {
                XCTAssertTrue(request.value(forHTTPHeaderField:"Accept")?.contains("text/html") == true)
            }
            if request.value(forHTTPHeaderField:"token") != nil || request.value(forHTTPHeaderField:"X-Token") != nil {
                XCTFail("Download must be separate from the authenticated API request")
            }
        default:
            XCTFail("Unexpected request")
            client?.urlProtocol(self,didFailWithError:URLError(.unsupportedURL))
            return
        }
        let bytes: Data, mime: String
        switch url.path {
        case "/sample.pdf": (bytes,mime) = (Self.page,"application/pdf")
        case "/report": (bytes,mime) = (Self.report,"text/html; charset=utf-8")
        default: (bytes,mime) = (try! JSONSerialization.data(withJSONObject:result),"application/json")
        }
        let reply = HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:["Content-Type":mime])!
        client?.urlProtocol(self,didReceive:reply,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class ViettelPostTests: XCTestCase {
    // Synthetic landscape A7 with embedded codes. No web requests or customer data.
    @MainActor private func report() throws -> String {
        let bars = CIFilter.code128BarcodeGenerator()
        bars.message = Data("123456789012".utf8)
        bars.quietSpace = 10
        bars.barcodeHeight = 36
        let qr = CIFilter.qrCodeGenerator()
        qr.message = Data("A7-TEST".utf8)
        let context = CIContext(options:[.useSoftwareRenderer:true])
        func png(_ input: CIImage?, scale: CGFloat) throws -> String {
            let image = try XCTUnwrap(input).transformed(by:CGAffineTransform(scaleX:scale,y:scale))
            let bitmap = try XCTUnwrap(context.createCGImage(image,from:image.extent))
            return try XCTUnwrap(UIImage(cgImage:bitmap).pngData()).base64EncodedString()
        }
        let bg = "<svg xmlns='http://www.w3.org/2000/svg' width='315' height='222'><path d='M0 50h315M0 139h315' stroke='black'/></svg>"
        return """
        <!doctype html><html><head><style>
        .page{width:2000px} .group-btn{position:fixed;top:0;left:0}
        .mainPrints{width:100mm;height:72mm;position:relative;overflow:hidden;border:1px solid black;margin:2px auto}
        .img-A7{width:100%;height:100%;position:absolute} div{font:12px Arial}
        </style></head><body><div class="group-btn">OUTSIDE</div>
        <div class="page"><div class="mainPrints"><img class="img-A7" src="data:image/svg+xml;base64,\(Data(bg.utf8).base64EncodedString())">
        <div style="position:absolute;top:20px;left:10px">PHIẾU THỬ A7</div>
        <div id="block_2" style="position:absolute;right:10px;top:75px"><div class="right">123456789012</div></div>
        <div id="barCode_Code" style="text-align:center;position:absolute;top:100px;width:100%">
        <img width="140" height="40" src="data:image/png;base64,\(try png(bars.outputImage,scale:2))">
        <div class="label"><span>123456&#8203;789012</span></div></div>
        <div style="position:absolute;top:180px;left:10px">Người nhận thử</div>
        <div id="qr_code" style="position:absolute;right:10px;top:180px">
        <img width="56" height="56" src="data:image/png;base64,\(try png(qr.outputImage,scale:10))"></div>
        </div></div><script>document.body.innerHTML='Scripts should not run'</script></body></html>
        """
    }

    @MainActor func testA7NumberFormatting() async throws {
        let html = try report()
        let number = "123456789012"
        for formatted in ["123456789012", "<span>123</span>&nbsp;456&#8206;789012", "<a>123456789012</a>"] {
            let body = html.replacingOccurrences(of:"123456&#8203;789012",with:formatted)
            let pdf = try await A7Report.render(body,order:number)
            XCTAssertGreaterThan(try Paper("74x105","203").job(pdf).count,50000)
        }
    }

    @MainActor func testA7IsolatedFromDesktopPageAndEmptySlots() async throws {
        let html = try report()
        let page = try XCTUnwrap(html.range(of:"<div class=\"page\">"))
        let script = try XCTUnwrap(html.range(of:"<script>"))
        let original = String(html[page.lowerBound..<script.lowerBound])
        let blank = "<div class='mainPrints'></div>"
        let paper = Paper("74x105","203")
        for wrapper in [
            "<div style='display:flex;width:2000px;justify-content:center'>\(original)</div>",
            "<div style='zoom:.83;transform:translate(1200px,900px)'>\(original)</div>",
            blank + original + blank,
            original + original
        ] {
            let body = html.replacingOccurrences(of:original,with:wrapper)
            let bytes = try await A7Report.render(body,order:"123456789012")
            let rect = try paper.validPage(bytes).getBoxRect(.cropBox)
            XCTAssertEqual(rect.width/rect.height,1.39,accuracy:0.02)
            XCTAssertGreaterThan(try paper.job(bytes).count,50000)
        }
    }

    @MainActor func testRejectWrongOrIncompleteHTML() async throws {
        let html = try report()
        let missingQR = html.replacingOccurrences(of:#"<img width="56"[^>]*>"#,with:"",options:.regularExpression)
        let damaged = html.replacingOccurrences(of:#"data:image/png;base64,[^"]+"#,with:"data:image/png;base64,ZA==",options:.regularExpression)
        let another = html.replacingOccurrences(of:"123456789012",with:"123456789013")
        let differentContents = html.replacingOccurrences(of:"Người nhận thử",with:"Khách thử khác")
        let clipped = html.replacingOccurrences(of:"right:10px;top:180px",with:"right:-40px;top:180px")
        for (body,id,reason) in [("Link đã hết hạn sử dụng","123456789012","hết hạn"),
                                (html,"12345678901","in nhầm"),
                                (html.replacingOccurrences(of:"123456&#8203;789012",with:"123456789011"),"123456789012","in nhầm"),
                                (html.replacingOccurrences(of:"123456789012",with:"123456789013"),"123456789012","in nhầm"),
                                (html.replacingOccurrences(of:"123456&#8203;789012",with:"123456789012-2"),"123456789012","in nhầm"),
                                (html + another,"123456789012","nhiều phiếu"),
                                (html + differentContents,"123456789012","nhiều phiếu"),
                                (html.replacingOccurrences(of:"img-A7",with:"img-A6"),"123456789012","mẫu A7"),
                                (clipped,"123456789012","bị cắt"),
                                ("<div class='mainPrints'></div>","123456789012","chưa có nội dung"),
                                (missingQR,"123456789012","thiếu mã vạch hoặc mã QR"),
                                (damaged,"123456789012","tải đủ")] {
            do {
                _ = try await A7Report.render(body,order:id)
                XCTFail("Unsafe document was accepted")
            } catch let e as Notice { XCTAssertTrue(e.message.contains(reason),e.message) }
        }
    }

    @MainActor func testOTPAndMultiPageDraftPrintingWithoutApproval() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Fixture.self]
        let api = ViettelPost(configuration:config)
        guard api.account == nil else { throw XCTSkip("Requires a fresh simulator") }
        defer { try? api.logout() }
        let paper = Paper("74x105","203")
        Fixture.page = paper.testSheet()
        let desktop = try report().replacingOccurrences(of:"<body>",with:"<body><div style='zoom:.85;transform:translateX(1300px)'><div class='mainPrints'></div>")
                                  .replacingOccurrences(of:"</body>",with:"</div></body>")
        Fixture.report = Data(desktop.utf8)
        Fixture.ids = []
        Fixture.queries = []
        Fixture.paths = []
        let auth = try await api.login(user:"0900000000",password:UUID().uuidString)
        XCTAssertTrue(auth.yes("otp"))
        try await api.sendOTP("PHONE")
        let shop = try await api.verify("000000")
        XCTAssertEqual(shop.string("name"),"Shop mẫu")
        let list = try await api.drafts(days:30)
        XCTAssertEqual(list.map(\.id),["123456789012","X2"])
        XCTAssertEqual(Fixture.queries.map { $0.string("ORDER_STATUS") },["-100","-100"])
        let links = PrintLinks { draft in try await api.link(draft) }
        links.prepare(list)
        for _ in 0..<500 where links.preparing { try await Task.sleep(nanoseconds:5_000_000) }
        XCTAssertFalse(links.preparing)
        XCTAssertEqual(Fixture.ids,["123456789012","X2","X2"])
        XCTAssertFalse(Fixture.paths.contains("/report"))
        XCTAssertFalse(Fixture.paths.contains("/sample.pdf"))
        print("A7 preflight: 2 links, 0 reports and 0 PDFs opened")
        let batch = A7PrintBatch(orders:list,links:links) { draft,url in
            try await api.pdf(draft,from:url)
        }
        let combined = PDFDocument()
        for item in list {
            let file = try await batch.next(for:item)
            let job = try paper.job(file)
            XCTAssertGreaterThan(job.count,50000)
            try paper.append(file,to:combined)
            if item.id == "X2" { XCTAssertEqual(file,Fixture.page) }
            else {
                let box = try paper.validPage(file).getBoxRect(.cropBox)
                XCTAssertEqual(box.width / box.height,1.39,accuracy:0.02)
                let folder = try FileManager.default.url(for:.documentDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
                try XCTUnwrap(combined.dataRepresentation()).write(to:folder.appendingPathComponent("A7-report.pdf"))
                try job.write(to:folder.appendingPathComponent("A7-report.bin"))
                let frames = try PreviewPackets.frames(job,mtu:180)
                XCTAssertLessThan(frames.count,100)
                let sample = frames.map { $0.base64EncodedString() }.joined(separator:"\n")
                try Data(sample.utf8).write(to:folder.appendingPathComponent("A7-fast.txt"))
                print("A7 PACKETS \(frames.count) vs \((job.count+179)/180)")
            }
        }
        XCTAssertEqual(combined.pageCount,2)
        XCTAssertEqual(Fixture.ids,["123456789012","X2","X2"])
        XCTAssertEqual(Fixture.paths.filter { $0 == "/sample.pdf" }.count,1)
        XCTAssertEqual(Fixture.paths.filter { $0 == "/report" }.count,1)
        XCTAssertFalse(Fixture.paths.contains("/api/tmdt/UpdateOrder"))
        try api.logout()
        XCTAssertNil(api.account)
    }
}
#endif
