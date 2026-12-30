import UIKit
import PDFKit

struct Paper {
    let width: Int
    let height: Int
    let dpi: Int
    var scale: Int { dpi == 300 ? 12 : 8 }
    init(_ size: String, _ resolution: String) {
        switch size {
        case "75x100": (width,height) = (75,100)
        case "70x100": (width,height) = (70,100)
        default: (width,height) = (74,105)
        }
        dpi = resolution == "300" ? 300 : 203
    }
    var page: CGRect { CGRect(x:0,y:0,width:Double(width)*72/25.4,height:Double(height)*72/25.4) }
    var columns: Int { ((width - 2) * scale / 8) * 8 }
    var rows: Int { (height - 2) * scale }

    func validPage(_ bytes: Data) throws -> CGPDFPage {
        guard let provider = CGDataProvider(data:bytes as CFData), let doc = CGPDFDocument(provider),
              !doc.isEncrypted, doc.numberOfPages == 1, let pdf = doc.page(at:1),
              !pdf.getBoxRect(.cropBox).isEmpty else { throw Notice("PDF không có đúng một tem. Đã dừng để tránh in nhầm.") }
        return pdf
    }

    func draw(_ pdf: CGPDFPage, on context: CGContext, in box: CGRect) {
        let rect = pdf.getBoxRect(.cropBox)
        let landscape = (rect.width > rect.height) != (pdf.rotationAngle % 180 != 0)
        // Quartz fits oversized pages but doesn't enlarge small ones. First set the
        // canvas scale explicitly, then let Quartz resolve the crop box and rotation.
        let oriented = CGRect(x:0,y:0,width:min(rect.width,rect.height),height:max(rect.width,rect.height))
        let fit = min(box.width/oriented.width, box.height/oriented.height)
        context.saveGState()
        context.translateBy(x:box.midX-oriented.midX*fit,y:box.midY-oriented.midY*fit)
        context.scaleBy(x:fit,y:fit)
        context.concatenate(pdf.getDrawingTransform(.cropBox,rect:oriented,rotate:landscape ? 90 : 0,preserveAspectRatio:true))
        context.drawPDFPage(pdf)
        context.restoreGState()
    }

    // Quartz draws PDFs with the origin at the lower left. Memory row zero is the top edge.
    func job(_ bytes: Data, copies: Int = 1) throws -> Data {
        guard StickerRequest.range.contains(copies) else { throw Notice("Số lượng tem không hợp lệ.") }
        let pdf = try validPage(bytes)
        let w = columns, h = rows
        guard let bitmap = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
             space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
        else { throw Notice("Không đủ bộ nhớ để dựng tem.") }
        let area = CGRect(x:0,y:0,width:w,height:h)
        bitmap.setFillColor(gray:1,alpha:1)
        bitmap.fill(area)
        bitmap.interpolationQuality = .none
        draw(pdf,on:bitmap,in:area)
        guard let raw = bitmap.data?.assumingMemoryBound(to:UInt8.self) else { throw Notice("Không đọc được tem.") }
        var mask = [UInt8](repeating:0xff,count:w*h/8)
        var dark = 0
        for i in 0..<(w*h) where raw[i] < 165 {
            mask[i/8] &= ~(0x80 >> (i%8))
            dark += 1
        }
        guard dark > 100, dark < w*h*9/10 else { throw Notice("Tem trắng hoặc quá đậm. Chưa gửi đến máy in.") }
        let left = (width*scale-w)/2
        var data = Data("SIZE \(width) mm,\(height) mm\r\nGAP 2 mm,0 mm\r\nDIRECTION 1\r\nREFERENCE 0,0\r\nCLS\r\nBITMAP \(left),\(scale),\(w/8),\(h),0,".utf8)
        data.append(contentsOf:mask)
        data.append(Data("\r\nPRINT 1,\(copies)\r\n".utf8))
        return data
    }

    func append(_ bytes: Data, to document: PDFDocument) throws {
        let pdf = try validPage(bytes)
        let normalized = UIGraphicsPDFRenderer(bounds:page).pdfData { renderer in
            renderer.beginPage()
            let ctx = renderer.cgContext
            ctx.translateBy(x:0,y:page.height)
            ctx.scaleBy(x:1,y:-1)
            draw(pdf,on:ctx,in:page.insetBy(dx:2.8,dy:2.8))
        }
        guard let next = PDFDocument(data:normalized)?.page(at:0) else { throw Notice("Không gộp được PDF.") }
        document.insert(next,at:document.pageCount)
    }

    func testSheet() -> Data {
        UIGraphicsPDFRenderer(bounds:page).pdfData { out in
            out.beginPage()
            UIColor.black.setStroke()
            UIBezierPath(rect:page.insetBy(dx:7,dy:7)).stroke()
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let message = "IN THỬ A7\n\n\(width) × \(height) mm\n\(dpi) dpi\n\nIn vận đơn\n\n↓"
            (message as NSString).draw(in:page.insetBy(dx:12,dy:42),withAttributes:[
                .font:UIFont.boldSystemFont(ofSize:16), .paragraphStyle:style, .foregroundColor:UIColor.black])
        }
    }
}
