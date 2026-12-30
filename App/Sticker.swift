import UIKit

/// A sticker has no draft identifier, server URL or customer data.
struct Sticker: Decodable {
    let id: String
    let name: String
    var item: Object { ["id":id, "name":name] }

    static let catalog: [Sticker] = {
        guard let url = Bundle.main.url(forResource:"catalog",withExtension:"json",subdirectory:"Web/tem"),
              let data = try? Data(contentsOf:url),
              let list = try? JSONDecoder().decode([Sticker].self,from:data)
        else { return [] }
        return list
    }()

    func artwork() throws -> Data {
        guard let url = Bundle.main.url(forResource:id,withExtension:"pdf",subdirectory:"Web/tem"),
              let data = try? Data(contentsOf:url) else { throw Notice("Không mở được tem đã chọn.") }
        return data
    }
}

struct StickerRequest {
    let sticker: Sticker
    let copies: Int
    static let range = 1...99

    init(id: String, copies: Int) throws {
        guard let entry = Sticker.catalog.first(where:{ $0.id == id }) else {
            throw Notice("Hãy chọn lại tem trong danh sách.")
        }
        guard Self.range.contains(copies) else { throw Notice("Chọn số lượng từ 1 đến 99 tem.") }
        self.sticker = entry
        self.copies = copies
    }

    /// The A7 simulator decodes one label per message. On hardware, the printer
    /// repeats the same bitmap, so the BLE transfer stays the size of one label.
    func packets(_ paper: Paper, virtual: Bool) throws -> (data: Data, count: Int) {
        let data = try paper.job(sticker.artwork(),copies:virtual ? 1 : copies)
        return (data,virtual ? copies : 1)
    }

    func pdf(_ paper: Paper) throws -> Data {
        let label = try paper.validPage(sticker.artwork())
        return UIGraphicsPDFRenderer(bounds:paper.page).pdfData { renderer in
            for _ in 0..<copies {
                renderer.beginPage()
                let context = renderer.cgContext
                context.translateBy(x:0,y:paper.page.height)
                context.scaleBy(x:1,y:-1)
                paper.draw(label,on:context,in:paper.page.insetBy(dx:2.8,dy:2.8))
            }
        }
    }
}
