import Foundation
import Compression
import CryptoKit

/// Private to the new Windows preview service. Never use for a physical TSPL printer.
enum PreviewPackets {
    static func frames(_ job: Data, mtu: Int) throws -> [Data] {
        guard (20...512).contains(mtu), !job.isEmpty, job.count <= 174080 else {
            throw Notice("Kích thước dữ liệu máy in ảo không hợp lệ.")
        }
        var bytes = [UInt8](repeating:0,count:job.count + 4096)
        let capacity = bytes.count
        let length = job.withUnsafeBytes { (raw:UnsafeRawBufferPointer) -> Int in
            compression_encode_buffer(&bytes,capacity,raw.bindMemory(to:UInt8.self).baseAddress!,
                                      raw.count,nil,COMPRESSION_ZLIB)
        }
        guard length > 0 else { throw Notice("Chưa nén được tem cho máy in ảo.") }
        var payload = Data()
        func append<T:FixedWidthInteger>(_ x:T, to destination:inout Data) {
            var little = x.littleEndian
            withUnsafeBytes(of:&little) { destination.append(contentsOf:$0) }
        }
        append(UInt32(job.count),to:&payload)
        payload.append(contentsOf:SHA256.hash(data:job))
        payload.append(contentsOf:bytes.prefix(length))
        let id = UInt32.random(in:1...UInt32.max)
        let size = mtu-8
        let count = (payload.count+size-1)/size
        return (0..<count).map { index in
            var packet = Data(capacity:mtu)
            append(id,to:&packet)
            append(UInt16(index),to:&packet)
            append(UInt16(count),to:&packet)
            packet.append(payload[(index*size)..<min(payload.count,(index+1)*size)])
            return packet
        }
    }
}
