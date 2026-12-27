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

    static func render(_ html: String, order: String, assets: WKWebsiteDataStore? = nil) async throws -> Data {
        guard !order.isEmpty, html.localizedCaseInsensitiveContains("mainPrints") ||
                html.localizedCaseInsensitiveContains("img-A7") else {
            throw Notice("Liên kết in đã hết hạn hoặc Viettel Post chưa trả phiếu A7. Hãy bấm In lại.")
        }
        let renderer = A7Report()
        defer { withExtendedLifetime(renderer) {} } // WKWebView holds its delegate weakly.
        do { return try await renderer.makePDF(html, order:order, assets:assets) }
        catch let notice as Notice { throw notice }
        catch { throw Notice("Không dựng được phiếu A7 từ trang in Viettel Post. Hãy thử lại.") }
    }

    private func makePDF(_ html: String, order: String, assets: WKWebsiteDataStore?) async throws -> Data {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = assets ?? .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let web = WKWebView(frame:CGRect(x:0,y:0,width:1024,height:600),configuration:config)
        web.navigationDelegate = self
        defer { web.stopLoading(); web.navigationDelegate = nil }
        let header = """
        <meta charset="utf-8">
        <meta name="format-detection" content="telephone=no">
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
        for _ in 0..<1000 {
            try await Task.sleep(nanoseconds:15_000_000)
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
        const marker = 'img[class~="img-A7" i],img[src*="/A7_" i]';
        const roots = new Set(all('.mainPrints'));
        for (const image of all(marker)) {
            if (!image.closest('.mainPrints')) {
                const parent = image.parentElement;
                if (parent !== doc.body && parent.querySelector('#barCode_Code') &&
                    parent.querySelector('#qr_code')) roots.add(parent);
            }
        }
        // A report may contain an empty print slot or a wrapper around another slot.
        // A second populated label must never be silently discarded.
        const labels = [...roots].filter(el => !el.querySelector('.mainPrints') &&
            el.querySelector('#barCode_Code,#qr_code,img[src^="data:image/"]:not(.img-A7)'));
        if (!labels.length) return 'missing';
        if (all('link[rel=stylesheet]').some(l => !l.sheet)) return 'incomplete';
        const clean = s => String(s).replace(/[\s\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u206f]/g,'');
        const expected = clean(order);
        let selected;
        for (const label of labels) {
            if (!label.querySelector(marker)) return 'template';
            const imgs = all('img',label);
            if (imgs.some(i => !i.complete || !i.naturalWidth || !i.naturalHeight)) return 'incomplete';
            const codes = imgs.filter(i => i.src.startsWith('data:image/') && !i.matches(marker));
            const bars = codes.filter(i => i.naturalWidth > i.naturalHeight * 2);
            const qrs = codes.filter(i => i.naturalWidth === i.naturalHeight);
            if (bars.length !== 1 || qrs.length !== 1) return 'codes';
            const bar = bars[0], qr = qrs[0];
            const block = bar.closest('#barCode_Code') || bar.parentElement;
            const fields = all('.label',block);
            if (!fields.length) fields.push(block);
            fields.push(...all('#block_2 .right',label));
            const ids = fields.map(f => clean(f.textContent)).filter(Boolean);
            if (!expected || !ids.length || ids.some(id => id !== expected)) {
                return labels.length > 1 ? 'multiple' : 'mismatch';
            }
            // Only collapse copies of the same verified label, including the same QR.
            if (!selected) selected = {label,bar,qr};
            else if (bar.src !== selected.bar.src || qr.src !== selected.qr.src ||
                     clean(label.textContent) !== clean(selected.label.textContent)) return 'multiple';
        }

        // Measure the official artwork independently of the desktop page, its zoom
        // and its scroll position. Preserve VTP's internal positions and styles.
        const {label,bar,qr} = selected;
        for (const sheet of all('body style,body link[rel=stylesheet]')) doc.head.appendChild(sheet);
        const page = doc.createElement('div');
        page.className = 'page';
        page.appendChild(label);
        doc.body.replaceChildren(page);
        for (const el of [doc.documentElement,doc.body,page,label]) {
            el.removeAttribute('hidden');
            el.style.cssText += ';display:block!important;visibility:visible!important;opacity:1!important;' +
                'position:relative!important;inset:auto!important;float:none!important;margin:0!important;' +
                'padding:0!important;transform:none!important;zoom:1!important;max-width:none!important;' +
                'max-height:none!important;min-height:0!important;min-width:0!important;' +
                'width:1024px!important;height:auto!important;overflow:visible!important;' +
                'box-sizing:content-box!important;-webkit-text-size-adjust:none!important;';
        }
        label.style.cssText += ';width:100mm!important;height:72mm!important;overflow:hidden!important;';
        const style = doc.createElement('style');
        style.textContent = '.group-btn{display:none!important} img[src^="data:image/"]{image-rendering:pixelated}';
        doc.head.appendChild(style);
        window.scrollTo(0,0);
        const r = label.getBoundingClientRect();
        if (r.width < 1 || r.height < 1 || r.width/r.height < 1.3 || r.width/r.height > 1.5) return 'size';
        for (const image of [bar,qr]) {
            const b = image.getBoundingClientRect();
            if (b.width < 1 || b.height < 1 || b.left < r.left-1 || b.top < r.top-1 ||
                b.right > r.right+1 || b.bottom > r.bottom+1 || getComputedStyle(image).visibility !== 'visible')
                return 'clipped';
        }
        return [r.x+scrollX,r.y+scrollY,r.width,r.height];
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
            case "missing": throw Notice("Trang in chưa có nội dung tem. Hãy tải lại danh sách đơn nháp rồi thử lại.")
            case "template": throw Notice("Chưa nhận diện được mẫu A7 của Viettel Post. Kiểm tra mẫu trên trang In A7.")
            case "multiple": throw Notice("Trang in có nhiều phiếu khác nhau cho một đơn. Đã dừng để tránh in nhầm.")
            case "size": throw Notice("Không xác định được kích thước khung A7. Chưa gửi tem.")
            case "clipped": throw Notice("Mã vạch hoặc QR trên phiếu A7 bị cắt. Chưa gửi tem.")
            default: throw Notice("Không đọc được thông tin khung in A7 trên iPhone. Chưa gửi tem.")
            }
        }
        let rect = CGRect(x:box[0].doubleValue,y:box[1].doubleValue,
                          width:box[2].doubleValue,height:box[3].doubleValue).integral
        guard rect.minX >= 0, rect.minY >= 0, rect.maxX <= web.bounds.width,
              rect.maxY <= web.bounds.height, !rect.isEmpty else {
            throw Notice("Tem A7 nằm ngoài vùng xuất PDF. Chưa gửi tem.")
        }
        let options = WKPDFConfiguration()
        options.rect = rect
        return try await web.pdf(configuration:options)
    }
}
