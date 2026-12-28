import Foundation
import CryptoKit
import Security
import WebKit

typealias Object = [String: Any]
struct Notice: LocalizedError {
    let message: String
    init(_ text: String) { message = text }
    var errorDescription: String? { message }
}

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String {
        if let n = self[key] as? NSNumber { return n.stringValue }
        return (self[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func yes(_ key: String) -> Bool { ["1", "true"].contains(string(key).lowercased()) }
    func object(_ key: String) -> Object { self[key] as? Object ?? [:] }
}

struct Draft: Equatable {
    let id: String
    let name: String
    var item: Object { ["id":id, "name":name] }

    static func query(page: Int, start: String, end: String) -> Object {
        ["PAGE_INDEX":page, "PAGE_SIZE":100, "SOURCE":"WEB", "TYPE":0, "INVENTORY":NSNull(),
         "DATE_FROM":start, "DATE_TO":end, "ORDER_STATUS":"-100", "ORDER_PROPERTIES":"",
         "ORDER_PAYMENT":"", "ORDER_PAYMENT_TYPE":"", "IS_FAST_DELIVERY":false,
         "REASON_RETURN":NSNull(), "COD_STATUS":NSNull(), "CUS_ID_LIST":NSNull()]
    }

    static func read(_ result: Object) throws -> (drafts:[Draft], count:Int, total:Int?) {
        let page = result.object("data")
        let inner = page.object("data")
        let total = Int(page.string("totalElements")) ?? Int(inner.string("TOTAL"))
        guard let list = inner["LIST_ORDER"] as? [Object] ?? page["LIST_ORDER"] as? [Object] else {
            if total == 0 { return ([], 0, 0) }
            throw Notice("Viettel Post chưa trả đúng danh sách đơn nháp. Hãy tải lại.")
        }
        var drafts = [Draft]()
        for order in list {
            let status = order.string("ORDER_STATUS").isEmpty ? order.string("status") : order.string("ORDER_STATUS")
            guard status.isEmpty || status == "-100" else { continue }
            let id = order.string("ORDER_NUMBER")
            let name = order.string("RECEIVER_FULLNAME")
            guard !id.isEmpty, !id.contains(","), !id.contains(";"), !name.isEmpty else {
                throw Notice("Đơn nháp thiếu mã hoặc tên người nhận. Kiểm tra trên Viettel Post.")
            }
            drafts.append(Draft(id:id, name:name))
        }
        if !list.isEmpty && drafts.isEmpty { throw Notice("Không xác định được trạng thái nháp. Hãy tải lại.") }
        return (drafts, list.count, total)
    }
}

private enum Vault {
    static func query(_ name: String) -> Object {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"vn.invandon.a7",
         kSecAttrAccount as String:name]
    }
    static func read(_ name: String) -> Data? {
        var q = query(name)
        q[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }
    static func save(_ name: String, _ data: Data) throws {
        var q = query(name)
        let fields: Object = [kSecValueData as String:data,
                              kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if status == errSecSuccess { return }
        q.merge(fields) { _,new in new }
        guard status == errSecItemNotFound, SecItemAdd(q as CFDictionary, nil) == errSecSuccess
        else { throw Notice("Không lưu được phiên. Kiểm tra chữ ký cài đặt và Keychain.") }
    }
    static func delete(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { throw Notice("Chưa xóa được phiên. Mở khóa máy và thử lại.") }
    }
}

extension Data {
    var url64: String { base64EncodedString().replacingOccurrences(of:"+",with:"-")
        .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"") }
}

struct SessionAccount: Codable {
    let name: String
    let phone: String
    var token: String
    var refresh: String
    var profile: Object { ["name":name, "phone":phone] }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class ViettelPost {
    private let sso = "https://oms-sso-2-api.viettelpost.vn"
    private let otp = "https://otp-verify.okd.viettelpost.vn"
    private let api = "https://api.viettelpost.vn"
    private static let printPath = "/api/setting/encryptLinkPrintV2"
    private struct PrintResponseError: Error { let status: Int }
    private var useServerPostage = false
    private var printAssets: WKWebsiteDataStore?
    private var nonce: String?
    private var key: P256.Signing.PrivateKey?
    private var pending: Object = [:]
    private(set) var account: SessionAccount?
    private let http: URLSession
    private let device: String
    private let deviceToken: String

    init(configuration: URLSessionConfiguration = .ephemeral) {
        http = URLSession(configuration:configuration, delegate:NoRedirect(), delegateQueue:nil)
        let prefs = UserDefaults.standard
        device = prefs.string(forKey:"device") ?? String(Int(Date().timeIntervalSince1970*1000), radix:36) + UUID().uuidString.prefix(8).lowercased()
        deviceToken = prefs.string(forKey:"deviceToken") ?? UUID().uuidString.lowercased()
        prefs.set(device, forKey:"device")
        prefs.set(deviceToken, forKey:"deviceToken")
        if let data = Vault.read("signing") { key = try? P256.Signing.PrivateKey(rawRepresentation:data) }
        if key != nil, let data = Vault.read("session") { account = try? JSONDecoder().decode(SessionAccount.self, from:data) }
    }

    private func signature(_ url: URL, token: String?) throws -> String {
        if key == nil {
            let new = P256.Signing.PrivateKey()
            try Vault.save("signing", new.rawRepresentation)
            key = new
        }
        guard let key else { throw Notice("Chưa tạo được khóa thiết bị.") }
        let raw = key.publicKey.rawRepresentation
        let header: Object = ["typ":"dpop+jwt", "alg":"ES256",
                              "jwk":["kty":"EC", "crv":"P-256", "x":raw.prefix(32).url64, "y":Data(raw.suffix(32)).url64]]
        var claims: Object = ["jti":UUID().uuidString.lowercased(), "htm":"POST", "htu":url.absoluteString,
                              "iat":Int(Date().timeIntervalSince1970)]
        if let token { claims["ath"] = Data(SHA256.hash(data:Data(token.utf8))).url64 }
        if let nonce { claims["nonce"] = nonce }
        let signing = try JSONSerialization.data(withJSONObject:header).url64 + "." + JSONSerialization.data(withJSONObject:claims).url64
        return try signing + "." + key.signature(for:Data(signing.utf8)).rawRepresentation.url64
    }

    private func post(_ address: String, _ body: Object, auth: String? = nil, refresh: String? = nil,
                      retry: Bool = true) async throws -> Object {
        guard let url = URL(string:address) else { throw Notice("Sai địa chỉ Viettel Post.") }
        var req = URLRequest(url:url, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval:30)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject:body)
        req.setValue("application/json", forHTTPHeaderField:"Content-Type")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField:"Accept")
        if address.hasPrefix(api + "/") {
            req.setValue(device, forHTTPHeaderField:"deviceId")
            req.setValue(try signature(url,token:auth), forHTTPHeaderField:"X-Token")
            req.setValue(auth, forHTTPHeaderField:"token")
            req.setValue(refresh, forHTTPHeaderField:"refresh-token")
        } else if address.hasPrefix(sso + "/") { req.setValue("",forHTTPHeaderField:"Token") }
        let (data, response) = try await http.data(for:req)
        try Task.checkCancellation()
        guard let res = response as? HTTPURLResponse else { throw Notice("Không kết nối được Viettel Post.") }
        let result = (try? JSONSerialization.jsonObject(with:data)) as? Object ?? [:]
        if address.hasPrefix(api + "/"), let value = res.value(forHTTPHeaderField:"X-Token-Nonce"), !value.isEmpty {
            nonce = value
            if retry && (res.statusCode == 401 || result.string("messageKey") == "USE_DPOP_NONCE") {
                return try await post(address,body,auth:auth,refresh:refresh,retry:false)
            }
        }
        if auth != nil && (res.statusCode == 401 || result.string("messageKey") == "EXPIRED_TOKEN") {
            throw Expired()
        }
        if res.statusCode == 429 { throw Notice("Viettel Post đang giới hạn yêu cầu. Chờ ít phút rồi thử lại.") }
        guard (200..<300).contains(res.statusCode), !result.isEmpty else {
            if address == api + Self.printPath { throw PrintResponseError(status:res.statusCode) }
            throw Notice("Viettel Post chưa chấp nhận yêu cầu (HTTP \(res.statusCode)).")
        }
        return result
    }

    private struct Expired: Error {}
    private func save(_ profile: SessionAccount) throws {
        try Vault.save("session", JSONEncoder().encode(profile))
        account = profile
    }
    func logout() throws {
        try Vault.delete("session")
        account = nil
        printAssets = nil
        useServerPostage = false
        nonce = nil
        pending = [:]
    }
    func cancelOTP() { pending = [:] }

    func login(user: String, password: String) async throws -> Object {
        guard !user.isEmpty, !password.isEmpty else { throw Notice("Nhập số điện thoại và mật khẩu.") }
        pending = [:]
        let j = try await post(sso+"/api/v2/Login/PasswordCaptcha",
                               ["clientId":"vtp.web","clientSecret":"vtp.web","deviceId":device,
                                "username":user, "password":password])
        guard j.yes("status") else { throw Notice("Không đăng nhập được. Kiểm tra tài khoản và mật khẩu Viettel Post.") }
        if !j.string("accessToken").isEmpty { return try await finish(j.string("accessToken"),user) }
        guard j.yes("checkCaptcha") || !j.string("verifyOtpKey").isEmpty else {
            throw Notice("Hãy hoàn tất xác minh trên trang Viettel Post rồi đăng nhập lại.")
        }
        pending = ["user":user, "PHONE":j.string("phoneNumber").isEmpty ? user : j.string("phoneNumber"),
                   "EMAIL":j.string("email"), "key":j.string("verifyOtpKey"),
                   "function":j.yes("checkCaptcha") ? "SSO_OTP_FALLBACK" : "SSO_VERIFY_LOGIN"]
        return ["otp":true, "email":!j.string("email").isEmpty]
    }
    func sendOTP(_ channel: String) async throws {
        guard ["PHONE","EMAIL"].contains(channel), !pending.string(channel).isEmpty else { throw Notice("Đăng nhập lại để lấy mã.") }
        let j = try await post(otp+"/api/otp/sendOTP",["function":pending.string("function"), "otpType":"NUMBER",
                                                      "type":channel, "deviceId":"", "account":pending.string(channel)])
        guard j.yes("status") else { throw Notice("Chưa gửi được OTP. Vui lòng thử lại sau.") }
        pending["channel"] = channel
    }
    func verify(_ code: String) async throws -> Object {
        let channel = pending.string("channel")
        guard !channel.isEmpty, !code.isEmpty else { throw Notice("Hãy nhận và nhập mã OTP.") }
        let j = try await post(otp+"/api/otp/verifyOTPV2",["function":pending.string("function"), "type":channel,
                           "deviceId":"", "account":pending.string(channel), "otp":code, "secretValue":NSNull(), "expiredType":NSNull()])
        guard j.yes("status"), !j.string("data").isEmpty else { throw Notice("OTP sai hoặc đã hết hạn.") }
        let result: Object
        if pending.string("function") == "SSO_OTP_FALLBACK" {
            result = try await post(sso+"/api/v2/Login/otp-fallback",["userName":pending.string(channel), "token":j.string("data")])
        } else {
            result = try await post(sso+"/api/Login/LoginUserPassTwoFAVerifyOtp",
                ["tokenOtp":j.string("data"), "deviceId":device, "verifyOtpKey":pending.string("key")])
        }
        return try await finish(result.string("accessToken"),pending.string("user"))
    }
    private func finish(_ access: String, _ user: String) async throws -> Object {
        guard !access.isEmpty else { throw Notice("Xác minh chưa thành công. Đăng nhập lại để nhận mã mới.") }
        let j = try await post(api+"/api/user/ssoUpdateUser",["TokenSSO":access, "Type":"VTP", "Source":3,
             "DeviceName":"In vận đơn (iPhone)", "DeviceToken":deviceToken, "deviceId":device, "deviceType":"WEB", "browser":"Safari"])
        let d = j.object("data")
        guard !j.yes("error"), !d.string("TokenKey").isEmpty else { throw Notice("Viettel Post chưa cấp phiên đăng nhập.") }
        let profile = SessionAccount(name:d.string("UserName").isEmpty ? "Viettel Post" : d.string("UserName"),
                 phone:d.string("Phone").isEmpty ? user : d.string("Phone"), token:d.string("TokenKey"), refresh:d.string("refreshToken"))
        try save(profile)
        pending = [:]
        return profile.profile
    }
    private func call(_ path: String, _ body: Object) async throws -> Object {
        guard var current = account else { throw Expired() }
        do {
            do { return try await post(api+path, body, auth:current.token) }
            catch is Expired {
                guard !current.refresh.isEmpty else { throw Expired() }
                let j = try await post(api+"/api/sessions/refresh/v1", [:], auth:current.token, refresh:current.refresh)
                let d = j.object("data")
                current.token = d.string("token").isEmpty ? d.string("TokenKey") : d.string("token")
                guard !j.yes("error"), !current.token.isEmpty else { throw Expired() }
                if !d.string("refreshToken").isEmpty { current.refresh = d.string("refreshToken") }
                try save(current)
                return try await post(api+path, body, auth:current.token)
            }
        } catch is Expired {
            try logout()
            throw Notice("Phiên hết hạn. Vui lòng đăng nhập lại.")
        }
    }
    func drafts(days: Int) async throws -> [Draft] {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(identifier:"Asia/Ho_Chi_Minh")!
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier:"en_US_POSIX")
        fmt.timeZone = cal.timeZone
        fmt.dateFormat = "dd/MM/yyyy"
        let now = Date()
        var seen = Set<String>(), found = [Draft]()
        for offset in stride(from:0,to:days,by:30) {
            let start = fmt.string(from:cal.date(byAdding:.day,value:1-min(offset+30,days),to:now)!)
            let end = fmt.string(from:cal.date(byAdding:.day,value:-offset,to:now)!)
            var page = 1, processed = 0
            while true {
                let j = try await call("/api/supperapp/get-list-order-by-status-v2",Draft.query(page:page,start:start,end:end))
                guard !j.yes("error") else { throw Notice("Không tải được đơn nháp. Kiểm tra quyền tài khoản Viettel Post.") }
                let batch = try Draft.read(j)
                let previous = found.count
                found.append(contentsOf:batch.drafts.filter { seen.insert($0.id).inserted })
                processed += batch.count
                if let total = batch.total, processed >= total { break }
                if batch.total == nil && batch.count < 100 { break }
                guard batch.count > 0, previous < found.count, page < 500 else { throw Notice("Danh sách vừa thay đổi. Hãy tải lại.") }
                page += 1
            }
        }
        return found
    }

    static func validLink(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return false }
        return host == "viettelpost.vn" || host.hasSuffix(".viettelpost.vn")
    }
    static func printBody(_ id: String, serverPostage: Bool = false) -> Object {
        var body: Object = ["ORDER_NUMBER":"\(id),\(Int(Date().timeIntervalSince1970 * 1000) + 3600000)",
                            "TYPE":100, "PRINT_COPY":1]
        if !serverPostage { body["IS_SHOW_POSTAGE"] = 0 }
        return body
    }
    // This POST only issues a link. Do not resolve it, follow it or send a HEAD here.
    func link(_ draft: Draft) async throws -> URL {
        try Task.checkCancellation()
        let j: Object
        do {
            do {
                j = try await call(Self.printPath, Self.printBody(draft.id, serverPostage:useServerPostage))
            } catch let e as PrintResponseError where !useServerPostage && [400,422].contains(e.status) {
                // Request a link only. Optional field absent = use the shop setting.
                j = try await call(Self.printPath, Self.printBody(draft.id, serverPostage:true))
                if !j.yes("error") && !j.object("data").string("enCryptUrl").isEmpty { useServerPostage = true }
            }
        } catch let e as PrintResponseError {
            throw Notice("Không lấy được liên kết in A7 từ Viettel Post (HTTP \(e.status)). Đơn vẫn là nháp.")
        } catch is URLError {
            throw Notice("Lỗi mạng khi xin liên kết in A7. Vui lòng thử lại.")
        }
        let payload = j.object("data")
        let raw = payload.string("enCryptUrl").isEmpty ? payload.string("encryptUrl") : payload.string("enCryptUrl")
        guard !j.yes("error"), let url = URL(string:raw), Self.validLink(url)
        else { throw Notice("Viettel Post chưa trả liên kết in A7. Đơn vẫn là nháp.") }
        return url
    }
    struct ExpiredLink: Error {}

    // GET /report is the print-status boundary. Only an explicit batch may get here.
    func pdf(_ draft: Draft, from link: URL) async throws -> Data {
        guard account != nil, Self.validLink(link) else {
            throw Notice("Phiên hoặc liên kết in không hợp lệ. Hãy tải lại danh sách.")
        }
        var download = link
        for _ in 0...3 {
            try Task.checkCancellation()
            var request = URLRequest(url:download, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval:35)
            request.setValue("text/html,application/xhtml+xml,application/pdf", forHTTPHeaderField:"Accept")
            let data: Data, reply: URLResponse
            do { (data,reply) = try await http.data(for:request) }
            catch { throw Notice("Lỗi mạng khi tải phiếu A7 của Viettel Post.") }
            try Task.checkCancellation()
            guard let res = reply as? HTTPURLResponse else { break }
            if (300...399).contains(res.statusCode), let location = res.value(forHTTPHeaderField:"Location"),
               let next = URL(string:location,relativeTo:download)?.absoluteURL, Self.validLink(next) { download = next; continue }
            if [401,403,404,410].contains(res.statusCode) { throw ExpiredLink() }
            guard res.statusCode == 200 else { throw Notice("Tải phiếu A7 thất bại (HTTP \(res.statusCode)).") }
            guard !data.isEmpty, data.count <= 16000000 else { break }
            if data.starts(with:Data("%PDF-".utf8)) { return data }
            if download.host?.lowercased() == "print.viettelpost.vn", download.path == "/report",
               let html = String(data:data,encoding:.utf8) {
                if printAssets == nil { printAssets = .nonPersistent() }
                return try await A7Report.render(html, order:draft.id, assets:printAssets)
            }
            break
        }
        throw Notice("Viettel Post chưa trả đúng phiếu A7. Không in trang lỗi.")
    }
}
