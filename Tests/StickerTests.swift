import XCTest
import PDFKit
@testable import InVanDon

final class StickerTests: XCTestCase {
    func testOnlyBundledStickersAndValidCopies() throws {
        let catalog = Sticker.catalog
        XCTAssertGreaterThanOrEqual(catalog.count,6)
        XCTAssertEqual(catalog.first?.id,"camera")
        XCTAssertEqual(Set(catalog.map { $0.id }).count,catalog.count)
        for item in catalog {
            XCTAssertNotNil(Bundle.main.url(forResource:item.id,withExtension:"png",subdirectory:"Web/tem"))
            XCTAssertFalse(item.name.isEmpty)
        }
        for n in [-1,0,100,999] { XCTAssertThrowsError(try StickerRequest(id:"camera",copies:n)) }
        XCTAssertNoThrow(try StickerRequest(id:"camera",copies:99))
        XCTAssertThrowsError(try StickerRequest(id:"../camera",copies:1))
        XCTAssertThrowsError(try StickerRequest(id:"",copies:1))
    }

    func testQuantitiesAndArtworkAcrossAllSizes() throws {
        let folder = try FileManager.default.url(for:.documentDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        for sticker in Sticker.catalog {
            let request = try StickerRequest(id:sticker.id,copies:3)
            for size in ["74x105","75x100","70x100"] {
                for dpi in ["203","300"] {
                    let paper = Paper(size,dpi)
                    let job = try request.packets(paper,virtual:false)
                    XCTAssertEqual(job.count,1)
                    XCTAssertEqual(job.data.suffix(13),Data("\r\nPRINT 1,3\r\n".utf8))
                    let marker = Data(",\(paper.columns/8),\(paper.rows),0,".utf8)
                    let start = try XCTUnwrap(job.data.range(of:marker)).upperBound
                    let mask = job.data[start..<(job.data.count-13)]
                    XCTAssertEqual(mask.count,paper.columns/8*paper.rows)
                    XCTAssertTrue(mask.contains(0))
                    if size == "74x105" && dpi == "203" {
                        let preview = try request.packets(paper,virtual:true)
                        XCTAssertEqual(preview.count,3)
                        XCTAssertEqual(preview.data.suffix(13),Data("\r\nPRINT 1,1\r\n".utf8))
                        XCTAssertEqual(job.data.dropLast(13),preview.data.dropLast(13))
                        try preview.data.write(to:folder.appendingPathComponent("A7-sticker-\(sticker.id).bin"))
                    }
                }
            }
        }
    }

    func testPDFCopiesAreIndividualA7Pages() throws {
        let folder = try FileManager.default.url(for:.documentDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        for sticker in Sticker.catalog {
            let request = try StickerRequest(id:sticker.id,copies:3)
            let paper = Paper("74x105","203")
            let data = try request.pdf(paper)
            let doc = try XCTUnwrap(PDFDocument(data:data))
            XCTAssertEqual(doc.pageCount,3)
            for i in 0..<3 {
                let rect = try XCTUnwrap(doc.page(at:i)?.bounds(for:.mediaBox))
                XCTAssertEqual(rect.width,paper.page.width,accuracy:1)
                XCTAssertEqual(rect.height,paper.page.height,accuracy:1)
            }
            try data.write(to:folder.appendingPathComponent("A7-sticker-\(sticker.id).pdf"))
        }
    }
}
