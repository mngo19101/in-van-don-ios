import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

extension Paper {
    // Local picking label only. It never changes the state of a shipment.
    func draftLabel(_ draft: Draft) throws -> Data {
        guard !draft.id.isEmpty, draft.id.utf8.count <= 32,
              draft.id.utf8.allSatisfy({ $0 >= 32 && $0 <= 126 }) else {
            throw Notice("Mã nháp không phù hợp mã vạch Code 128. Không in tem lỗi.")
        }
        let generator = CIFilter.code128BarcodeGenerator()
        generator.message = Data(draft.id.utf8)
        generator.quietSpace = 12
        generator.barcodeHeight = 40
        guard let bars = generator.outputImage, let image = CIContext(options:[.useSoftwareRenderer:true]).createCGImage(bars,from:bars.extent) else {
            throw Notice("Không tạo được mã vạch từ mã đơn nháp.")
        }
        let dots = columns - 8
        let module = dots / image.width
        guard module >= 2 else { throw Notice("Mã nháp quá dài để in rõ trên khổ giấy này.") }
        return UIGraphicsPDFRenderer(bounds:page).pdfData { out in
            out.beginPage()
            let ctx = out.cgContext
            let width = page.width
            let height = page.height
            let center = NSMutableParagraphStyle()
            center.alignment = .center
            center.lineBreakMode = .byCharWrapping
            let ink = UIColor.black
            func line(_ text: String, _ top: CGFloat, _ limit: CGFloat, _ fontSize: CGFloat, _ bold: Bool) {
                var size = fontSize
                let box = CGRect(x:10,y:top,width:width-20,height:limit)
                var style: [NSAttributedString.Key: Any] = [.foregroundColor:ink,.paragraphStyle:center]
                let value = text as NSString
                var needed: CGFloat = 0
                repeat {
                    style[.font] = bold ? UIFont.boldSystemFont(ofSize:size) : UIFont.systemFont(ofSize:size)
                    needed = value.boundingRect(with:CGSize(width:box.width,height:1000),
                         options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:style,context:nil).height
                    size -= 1
                } while needed > box.height && size >= 7
                value.draw(with:box.offsetBy(dx:0,dy:max(0,(box.height-needed)/2)),
                   options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:style,context:nil)
            }
            line("ĐƠN NHÁP",height*0.06,height*0.10,14,true)
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(0.75)
            ctx.move(to:CGPoint(x:15,y:height*0.18))
            ctx.addLine(to:CGPoint(x:width-15,y:height*0.18))
            ctx.strokePath()
            line(draft.name,height*0.20,height*0.24,21,true)
            let w = CGFloat(module*image.width) * (width-5.6) / CGFloat(columns)
            ctx.interpolationQuality = .none
            ctx.setShouldAntialias(false)
            UIImage(cgImage:image).draw(in:CGRect(x:(width-w)/2,y:height*0.48,width:w,height:height*0.20))
            ctx.setShouldAntialias(true)
            line(draft.id,height*0.68,height*0.105,14,true)
            line("Chưa duyệt gửi hàng",height*0.84,height*0.09,11,false)
        }
    }
}
