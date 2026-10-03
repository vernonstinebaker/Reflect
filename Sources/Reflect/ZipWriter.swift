import Foundation

/// Minimal ZIP archive writer (STORED entries, no compression) in pure Swift
/// so export works on iOS, where there is no `/usr/bin/ditto` to shell out to.
/// Produces ordinary ZIP files readable by ditto, unzip, Finder, and Files.
public enum ZipWriter {
    public static func write(containing files: [(path: String, data: Data)], to destination: URL) throws {
        var out = Data()
        var central = Data()
        var count: UInt16 = 0

        for file in files {
            let nameData = Data(file.path.utf8)
            let crc = crc32(file.data)
            let (dosTime, dosDate) = dosDateTime(Date())

            let localOffset = UInt32(out.count)
            out.appendU32(0x0403_4b50)
            out.appendU16(20)              // version needed
            out.appendU16(0x0800)          // flags: UTF-8 names
            out.appendU16(0)               // method: stored
            out.appendU16(dosTime)
            out.appendU16(dosDate)
            out.appendU32(crc)
            out.appendU32(UInt32(file.data.count)) // compressed
            out.appendU32(UInt32(file.data.count)) // uncompressed
            out.appendU16(UInt16(nameData.count))
            out.appendU16(0)               // extra length
            out.append(nameData)
            out.append(file.data)

            central.appendU32(0x0201_4b50)
            central.appendU16(20)          // version made by
            central.appendU16(20)          // version needed
            central.appendU16(0x0800)
            central.appendU16(0)           // method: stored
            central.appendU16(dosTime)
            central.appendU16(dosDate)
            central.appendU32(crc)
            central.appendU32(UInt32(file.data.count))
            central.appendU32(UInt32(file.data.count))
            central.appendU16(UInt16(nameData.count))
            central.appendU16(0)           // extra
            central.appendU16(0)           // comment
            central.appendU16(0)           // disk start
            central.appendU16(0)           // internal attrs
            central.appendU32(0)           // external attrs
            central.appendU32(localOffset)
            central.append(nameData)

            guard count < UInt16.max else { continue }
            count += 1
        }

        let centralOffset = UInt32(out.count)
        out.append(central)
        out.appendU32(0x0605_4b50)
        out.appendU16(0)                   // this disk
        out.appendU16(0)                   // start disk
        out.appendU16(count)
        out.appendU16(count)
        out.appendU32(UInt32(central.count))
        out.appendU32(centralOffset)
        out.appendU16(0)                   // comment length

        try out.write(to: destination, options: .atomic)
    }

    // MARK: - Primitives

    private static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max((c.year ?? 1980) - 1980, 0)
        let dosDate = UInt16((year << 9) | ((c.month ?? 1) << 5) | (c.day ?? 1))
        let dosTime = UInt16(((c.hour ?? 0) << 11) | ((c.minute ?? 0) << 5) | ((c.second ?? 0) / 2))
        return (dosTime, dosDate)
    }

    private static let crcTable: [UInt32] = {
        (0..<256).map { i in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data {
            c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8)
        }
        return c ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendU16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func appendU32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
