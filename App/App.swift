import UIKit
import WebKit
import PDFKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        let w = UIWindow(frame:UIScreen.main.bounds)
        w.rootViewController = Home()
        w.overrideUserInterfaceStyle = .light
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

@MainActor
final class Home: UIViewController, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private let vtp = ViettelPost()
    private let printer = Printer()
    private(set) var web: WKWebView!
    private var available = [String:Draft]()
    private var busy = false
    private var cancelled = false
    private let index = Bundle.main.url(forResource:"index",withExtension:"html",subdirectory:"Web")!

    override func viewDidLoad() {
        super.viewDidLoad()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(self, contentWorld:.page, name:"ios")
        web = WKWebView(frame:.zero,configuration:config)
        web.navigationDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([web.leadingAnchor.constraint(equalTo:view.leadingAnchor),
           web.trailingAnchor.constraint(equalTo:view.trailingAnchor),web.topAnchor.constraint(equalTo:view.topAnchor),
           web.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
        printer.changed = { [weak self] in
            if let self { self.emit("bluetooth", self.printer.state) }
        }
        web.loadFileURL(index,allowingReadAccessTo:index.deletingLastPathComponent())
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
    func assertLocal(_ url: URL?) -> Bool { url?.isFileURL == true && url?.standardizedFileURL.path == index.standardizedFileURL.path }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy)->Void) {
        decisionHandler(assertLocal(action.request.url) && action.targetFrame?.isMainFrame == true ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        cancelled = true
        webView.loadFileURL(index,allowingReadAccessTo:index.deletingLastPathComponent())
    }
    private func emit(_ name: String, _ value: Object) {
        web.callAsyncJavaScript("window.eventFromApp?.(eventName, info)", arguments:["eventName":name,"info":value],
                                in:nil,in:.page,completionHandler:nil)
    }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, assertLocal(web.url), let args = message.body as? Object else {
            replyHandler(nil,"Yêu cầu không hợp lệ.")
            return
        }
        let action = args.string("action")
        if action == "cancel" { cancelled = true; replyHandler([:],nil); return }
        if busy { replyHandler(["error":"Đang xử lý. Vui lòng đợi."],nil); return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do { replyHandler(try await handle(action,args),nil) }
            catch { replyHandler(["error":Self.reason(error),"signedOut":vtp.account == nil],nil) }
        }
    }
    static func reason(_ error: Error) -> String {
        if let e = error as? Notice { return e.message }
        if error is URLError { return "Không liên lạc được với Viettel Post. Kiểm tra mạng rồi thử lại." }
        return "Chưa thể hoàn tất. Vui lòng thử lại."
    }
    private func handle(_ action: String, _ args: Object) async throws -> Object {
        switch action {
        case "boot":
            var result: Object = ["printer":printer.state]
            result["preferences"] = UserDefaults.standard.dictionary(forKey:"printOptions") ?? [:]
            if let profile = vtp.account?.profile { result["user"] = profile }
            return result
        case "login":
            guard vtp.account == nil else { throw Notice("Bạn đã đăng nhập.") }
            return try await vtp.login(user:args.string("user"),password:args["password"] as? String ?? "")
        case "sendOTP": try await vtp.sendOTP(args.string("channel")); return [:]
        case "verify": return try await vtp.verify(args.string("code"))
        case "cancelOTP": vtp.cancelOTP(); return [:]
        case "logout":
            try vtp.logout()
            printer.disconnect()
            available.removeAll()
            return [:]
        default: break
        }
        let localActions = ["preferences","scan","stop","connect","disconnect","test"]
        guard vtp.account != nil || localActions.contains(action) else {
            throw Notice("Phiên đã hết hạn. Vui lòng đăng nhập lại.")
        }
        let paper = Paper(args.string("size"),args.string("dpi"))
        switch action {
        case "preferences":
            var options: [String:String] = [:]
            let allowed = ["size":["74x105","75x100","70x100"], "dpi":["203","300"],
                           "days":["7","30","90","180","365"], "mode":["bt","pdf"], "label":["draft","official"]]
            for (k,values) in allowed where values.contains(args.string(k)) { options[k] = args.string(k) }
            UserDefaults.standard.set(options, forKey:"printOptions")
            return [:]
        case "drafts":
            available.removeAll()
            let days = [7,30,90,180,365].first(where: { String($0) == args.string("days") }) ?? 30
            let list = try await vtp.drafts(days:days)
            available = Dictionary(uniqueKeysWithValues:list.map { ($0.id,$0) })
            return ["items":list.map(\.item)]
        case "scan": try await printer.scan(includeComputers:args.yes("computers"))
        case "stop": printer.stop()
        case "connect": try await printer.connect(args.string("id"))
        case "disconnect": printer.disconnect()
        case "test": try await printer.send(paper.job(paper.testSheet()))
        case "print":
            let orders = try Self.selection(args["ids"] as? [String] ?? [], in:available)
            return await send(orders,paper:paper,share:args.string("mode") == "pdf",official:args.string("label") != "draft")
        default: throw Notice("Thao tác không hợp lệ.")
        }
        return printer.state
    }

    static func selection(_ ids: [String], in available: [String:Draft]) throws -> [Draft] {
        guard !ids.isEmpty, ids.count == Set(ids).count else { throw Notice("Chọn lại đơn cần in.") }
        return try ids.map { id in
            guard let d = available[id] else { throw Notice("Đơn không còn trong danh sách. Hãy tải lại.") }
            return d
        }
    }

    private func send(_ orders: [Draft], paper: Paper, share: Bool, official: Bool) async -> Object {
        cancelled = false
        let combined = PDFDocument()
        var sent = [String]()
        var uncertain = ""
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        do {
            if !share && !printer.ready { throw Notice("Hãy kết nối máy in Bluetooth trước khi gửi.") }
            for (i,draft) in orders.enumerated() {
                if cancelled { break }
                emit("progress",["name":draft.name,"index":i+1,"total":orders.count])
                let file: Data
                if official { file = try await vtp.pdf(draft) }
                else { file = try paper.draftLabel(draft) }
                if cancelled { break }
                if share {
                    try paper.append(file,to:combined)
                } else {
                    let data = try paper.job(file)
                    uncertain = draft.id
                    try await printer.send(data)
                    uncertain = ""
                    sent.append(draft.id)
                }
            }
            if cancelled && sent.count != orders.count { return ["sent":sent, "notice":"Đã dừng theo yêu cầu."] }
            if share {
                guard let bytes = combined.dataRepresentation(), combined.pageCount == orders.count else {
                    throw Notice("Không tạo được PDF đầy đủ.")
                }
                let done = try await sharePDF(bytes)
                return done ? ["sent":orders.map(\.id),"shared":true] : ["sent":[],"notice":"Đã hủy chia sẻ PDF."]
            }
            return ["sent":sent]
        } catch {
            return ["sent":sent,"notice":Self.reason(error),"uncertain":uncertain,"signedOut":vtp.account == nil]
        }
    }
    private func sharePDF(_ bytes: Data) async throws -> Bool {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("A7-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let url = folder.appendingPathComponent("Van-don-A7.pdf")
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
        return await withCheckedContinuation { finish in
            let sheet = UIActivityViewController(activityItems:[url],applicationActivities:nil)
            sheet.popoverPresentationController?.sourceView = view
            sheet.completionWithItemsHandler = { _,done,_,error in finish.resume(returning:done && error == nil) }
            present(sheet,animated:true)
        }
    }
}
