import XCTest
import UIKit
@testable import InVanDon

#if targetEnvironment(simulator)
/// A local, closed URL protocol fixture. Any unrecognised route fails the test.
private final class Fixture: URLProtocol {
    static var page = Data()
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
        let binary = url.path == "/sample.pdf"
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
            let row: Object = ["ORDER_NUMBER":"X"+args.string("PAGE_INDEX"),"ORDER_STATUS":-100,
                               "RECEIVER_FULLNAME":"An","IS_PRINTED":true]
            let page: Object = ["totalElements":2,"data":["LIST_ORDER":[row]]]
            result = ["error":false,"data":page]
        case "/api/setting/encryptLinkPrintV2":
            if args.string("TYPE") == "100" && args.string("PRINT_COPY") == "1",
               let id = args.string("ORDER_NUMBER").split(separator:",").first {
                Self.ids.append(String(id))
                result = ["error":false,"data":["enCryptUrl":"https://digitalize.viettelpost.vn/sample.pdf"]]
            }
        case "/sample.pdf":
            if request.value(forHTTPHeaderField:"token") != nil || request.value(forHTTPHeaderField:"X-Token") != nil {
                XCTFail("Download must be separate from the authenticated API request")
            }
        default:
            XCTFail("Unexpected request")
            client?.urlProtocol(self,didFailWithError:URLError(.unsupportedURL))
            return
        }
        let bytes = binary ? Self.page : try! JSONSerialization.data(withJSONObject:result)
        let reply = HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,
                                  headerFields:["Content-Type":binary ? "application/pdf":"application/json"])!
        client?.urlProtocol(self,didReceive:reply,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class ViettelPostTests: XCTestCase {
    @MainActor func testOTPAndMultiPageDraftPrintingWithoutApproval() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Fixture.self]
        let api = ViettelPost(configuration:config)
        guard api.account == nil else { throw XCTSkip("Requires a fresh simulator") }
        defer { try? api.logout() }
        let paper = Paper("74x105","203")
        Fixture.page = paper.testSheet()
        Fixture.ids = []
        Fixture.queries = []
        Fixture.paths = []
        let auth = try await api.login(user:"0900000000",password:UUID().uuidString)
        XCTAssertTrue(auth.yes("otp"))
        try await api.sendOTP("PHONE")
        let shop = try await api.verify("000000")
        XCTAssertEqual(shop.string("name"),"Shop mẫu")
        let list = try await api.drafts(days:30)
        XCTAssertEqual(list.map(\.id),["X1","X2"])
        XCTAssertEqual(Fixture.queries.map { $0.string("ORDER_STATUS") },["-100","-100"])
        for item in list {
            let file = try await api.pdf(item)
            XCTAssertEqual(file,Fixture.page)
            XCTAssertGreaterThan(try paper.job(file).count,50000)
        }
        XCTAssertEqual(Fixture.ids,["X1","X2"])
        XCTAssertEqual(Fixture.paths.filter { $0 == "/sample.pdf" }.count,2)
        XCTAssertFalse(Fixture.paths.contains("/api/tmdt/UpdateOrder"))
        try api.logout()
        XCTAssertNil(api.account)
    }
}
#endif
