import WebKit

/// The official A7 endpoint can return a complete HTML document instead of a PDF.
/// Render it separately from the application WebView and its native actions.
@MainActor
final class A7Report: NSObject, WKNavigationDelegate {
    private let base = URL(string:"https://print.viettelpost.vn/")!
    private var opened = false

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Only the document passed to loadHTMLString. Never navigate on a refresh or link.
        guard !opened, action.targetFrame?.isMainFrame == true,
              action.request.url == base || action.request.url?.absoluteString == "about:blank" else {
            decisionHandler(.cancel)
            return
        }
        opened = true
        decisionHandler(.allow)
    }

    static func render(_ html: String, order: String) async throws -> Data {
        guard !order.isEmpty, html.contains("mainPrints"), html.contains("img-A7") else {
            throw Notice("Liên kết in đã hết hạn hoặc Viettel Post chưa trả phiếu A7. Hãy bấm In lại.")
        }
        let renderer = A7Report()
        defer { withExtendedLifetime(renderer) {} } // WKWebView holds its delegate weakly.
        do { return try await renderer.makePDF(html, order:order) }
        catch let notice as Notice { throw notice }
        catch { throw Notice("Không dựng được phiếu A7 từ trang in Viettel Post. Hãy thử lại.") }
    }

    private func makePDF(_ html: String, order: String) async throws -> Data {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let web = WKWebView(frame:CGRect(x:0,y:0,width:1024,height:600),configuration:config)
        web.navigationDelegate = self
        defer { web.stopLoading(); web.navigationDelegate = nil }
        let header = """
        <meta charset="utf-8">
        <meta name="viewport" content="width=1024,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline' https://print.viettelpost.vn; img-src data: https://print.viettelpost.vn; font-src https://print.viettelpost.vn; base-uri 'none'; form-action 'none'">
        """
        // Keep standards mode, the relative asset paths and VTP's own A7 stylesheet.
        var source = html
        if let head = source.range(of:"<head>",options:.caseInsensitive) {
            source.insert(contentsOf:header,at:head.upperBound)
        } else {
            source = "<!doctype html>" + header + source
        }
        web.loadHTMLString(source,baseURL:base)
        for _ in 0..<150 {
            try await Task.sleep(nanoseconds:100_000_000)
            if opened && !web.isLoading { break }
        }
        guard opened, !web.isLoading else {
            throw Notice("Tải mẫu A7 quá lâu. Kiểm tra mạng rồi bấm In lại.")
        }

        // Only native code runs in the isolated content world. Never evaluate server scripts.
        let inspect = #"""
        const doc = document;
        const all = (selector,root=doc) => [...root.querySelectorAll(selector)];
        if (doc.readyState !== 'complete') return 'incomplete';
        const labels = all('.mainPrints');
        if (labels.length !== 1 || !all('img.img-A7',labels[0]).length) return 'layout';
        const label = labels[0];
        if (all('link[rel=stylesheet]').some(l => !l.sheet)) return 'incomplete';
        const imgs = all('img',label);
        if (imgs.some(i => !i.complete || !i.naturalWidth || !i.naturalHeight)) return 'incomplete';
        const codes = imgs.filter(i => i.src.startsWith('data:image/'));
        const bars = codes.filter(i => i.naturalWidth > i.naturalHeight * 2);
        if (bars.length !== 1 || !codes.some(i => i.naturalWidth === i.naturalHeight)) return 'codes';
        // The A7 number can be split into spans or wrapped in a telephone link by iOS.
        // Restrict comparison to the two waybill fields. Never search addresses or notes.
        const block = bars[0].closest('#barCode_Code') || bars[0].parentElement;
        const fields = all('.label',block);
        if (!fields.length) fields.push(block);
        fields.push(...all('#block_2 .right',label));
        const clean = s => String(s).replace(/[\s\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u206f]/g,'');
        const ids = fields.map(f => clean(f.textContent)).filter(Boolean);
        if (!ids.length || ids.some(id => id !== clean(order))) return 'mismatch';
        const style = doc.createElement('style');
        style.textContent = 'body,html,.page,.mainPrints{margin:0!important;padding:0!important;-webkit-text-size-adjust:none!important}' +
          '.group-btn{display:none!important} .page{width:1024px!important} img[src^="data:image/"]{image-rendering:pixelated}';
        doc.head.appendChild(style);
        const r = label.getBoundingClientRect();
        if (r.width < 370 || r.width > 390 || r.height < 265 || r.height > 285 ||
            r.x < 0 || r.y < 0 || r.right > innerWidth || r.bottom > innerHeight) return 'layout';
        return [r.x,r.y,r.width,r.height];
        """#
        let info: Any = try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(inspect,arguments:["order":order],in:nil,in:.defaultClient) { result in
                switch result {
                case .success(let value): continuation.resume(returning:value as Any)
                case .failure(let error): continuation.resume(throwing:error)
                }
            }
        }
        guard let box = info as? [NSNumber], box.count == 4 else {
            switch info as? String {
            case "mismatch": throw Notice("Mã dưới mã vạch khác đơn đã chọn. Đã dừng để tránh in nhầm.")
            case "codes": throw Notice("Phiếu A7 thiếu mã vạch hoặc mã QR. Hãy bấm In lại.")
            case "incomplete": throw Notice("Chưa tải đủ hình và mẫu A7. Kiểm tra mạng rồi bấm In lại.")
            default: throw Notice("Trang in Viettel Post không có đúng một tem A7. Đã dừng để tránh in nhầm.")
            }
        }
        let options = WKPDFConfiguration()
        options.rect = CGRect(x:box[0].doubleValue,y:box[1].doubleValue,
                              width:box[2].doubleValue,height:box[3].doubleValue).integral
        return try await web.pdf(configuration:options)
    }
}
