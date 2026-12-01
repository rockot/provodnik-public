import Foundation

// Validate the ranges and metadata that ZIPFoundation uses when updating an untrusted archive.
public enum ZIPInspectionError: Error {
    case damaged, encrypted, unsupported
}

public extension Archive {
    func checkedEntries(beforeEntry: () throws -> Void) throws -> [Entry] {
        let end = endOfCentralDirectoryRecord
        let zip64 = zip64EndOfCentralDirectory
        guard end.numberOfDisk == 0, end.numberOfDiskStart == 0,
              end.totalNumberOfEntriesOnDisk == end.totalNumberOfEntriesInCentralDirectory else {
            throw ZIPInspectionError.unsupported
        }
        if let zip64 {
            let record = zip64.record
            guard record.numberOfDisk == 0, record.numberOfDiskStart == 0,
                  record.totalNumberOfEntriesOnDisk == record.totalNumberOfEntriesInCentralDirectory,
                  zip64.locator.totalNumberOfDisk == 1 else { throw ZIPInspectionError.unsupported }
        }
        guard fseeko(archiveFile, 0, SEEK_END) == 0 else { throw ZIPInspectionError.damaged }
        let length = ftello(archiveFile)
        let footer = EndOfCentralDirectoryRecord.size + end.zipFileCommentData.count
            + (zip64 == nil ? 0 : ZIP64EndOfCentralDirectoryLocator.size + ZIP64EndOfCentralDirectoryRecord.size)
        guard length >= footer else { throw ZIPInspectionError.damaged }
        let directoryEnd = UInt64(length - Int64(footer))
        let directoryStart = offsetToStartOfCentralDirectory
        guard directoryStart <= directoryEnd, sizeOfCentralDirectory == directoryEnd - directoryStart,
              totalNumberOfEntriesInCentralDirectory <= sizeOfCentralDirectory / UInt64(CentralDirectoryStructure.size)
        else { throw ZIPInspectionError.damaged }
        // The upstream writer holds the entire central directory in memory while adding an entry.
        guard sizeOfCentralDirectory <= 64 * 1024 * 1024 else { throw ZIPInspectionError.unsupported }

        var cursor = directoryStart
        var entries: [Entry] = []
        let encryptionMask: UInt16 = 0x2041
        for _ in 0..<totalNumberOfEntriesInCentralDirectory {
            try beforeEntry()
            guard directoryEnd - cursor >= CentralDirectoryStructure.size,
                  let central: CentralDirectoryStructure = Data.readStruct(from: archiveFile, at: cursor)
            else { throw ZIPInspectionError.damaged }
            let centralLength = UInt64(CentralDirectoryStructure.size) + UInt64(central.fileNameLength)
                + UInt64(central.extraFieldLength) + UInt64(central.fileCommentLength)
            guard centralLength <= directoryEnd - cursor else { throw ZIPInspectionError.damaged }
            cursor += centralLength
            guard central.generalPurposeBitFlag & encryptionMask == 0 else { throw ZIPInspectionError.encrypted }
            guard central.diskNumberStart == 0, CompressionMethod(rawValue: central.compressionMethod) != nil
            else { throw ZIPInspectionError.unsupported }

            let offset = central.effectiveRelativeOffsetOfLocalHeader
            guard offset <= directoryStart, directoryStart - offset >= LocalFileHeader.size,
                  let local: LocalFileHeader = Data.readStruct(from: archiveFile, at: offset)
            else { throw ZIPInspectionError.damaged }
            guard local.generalPurposeBitFlag & encryptionMask == 0 else { throw ZIPInspectionError.encrypted }
            let localLength = UInt64(LocalFileHeader.size) + UInt64(local.fileNameLength) + UInt64(local.extraFieldLength)
            let compressed = central.effectiveCompressedSize
            let uncompressed = central.effectiveUncompressedSize
            guard localLength <= directoryStart - offset, compressed <= directoryStart - offset - localLength,
                  uncompressed <= UInt64(Int64.max), central.fileNameData == local.fileNameData,
                  central.compressionMethod == local.compressionMethod,
                  central.generalPurposeBitFlag == local.generalPurposeBitFlag,
                  central.compressionMethod != CompressionMethod.none.rawValue || compressed == uncompressed
            else { throw ZIPInspectionError.damaged }

            var descriptor: DataDescriptor?
            var wideDescriptor: ZIP64DataDescriptor?
            if central.usesDataDescriptor {
                let position = offset + localLength + compressed
                if central.isZIP64 {
                    wideDescriptor = Data.readStruct(from: archiveFile, at: position)
                    guard let wideDescriptor, wideDescriptor.crc32 == central.crc32,
                          wideDescriptor.compressedSize == compressed, wideDescriptor.uncompressedSize == uncompressed
                    else { throw ZIPInspectionError.damaged }
                } else {
                    descriptor = Data.readStruct(from: archiveFile, at: position)
                    guard let descriptor, descriptor.crc32 == central.crc32,
                          descriptor.compressedSize == compressed, descriptor.uncompressedSize == uncompressed
                    else { throw ZIPInspectionError.damaged }
                }
            } else if local.crc32 != central.crc32 {
                throw ZIPInspectionError.damaged
            }
            guard let entry = Entry(centralDirectoryStructure: central, localFileHeader: local,
                                    dataDescriptor: descriptor, zip64DataDescriptor: wideDescriptor),
                  entry.type != .directory || (uncompressed == 0 && central.crc32 == 0),
                  entry.type != .symlink || uncompressed <= 4096 else {
                throw ZIPInspectionError.damaged
            }
            entries.append(entry)
        }
        guard cursor == directoryEnd else { throw ZIPInspectionError.damaged }
        return entries
    }
}
