import CoreGraphics
import Foundation
import ImageIO
import ScanCore
import UniformTypeIdentifiers

actor MacScannerFiles {
    private static let maximumPDFBytes = 1_000_000_000
    private static let maximumImageBytes = 100_000_000
    private static let imageTypes: Set<String> = [
        UTType.jpeg.identifier, UTType.png.identifier, UTType.tiff.identifier, UTType.heic.identifier,
    ]

    nonisolated let directory: URL
    private let directoryIdentity: String
    private var converted: [URL: (version: String, intake: Intake)] = [:]

    init(root: URL, inbox: URL) throws {
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        let base = root.appending(path: "MacScans", directoryHint: .isDirectory)
        let watched = inbox.resolvingSymlinksInPath().standardizedFileURL.pathComponents.map { $0.lowercased() }
        let target = base.pathComponents.map { $0.lowercased() }
        guard !target.starts(with: watched), !watched.starts(with: target), !InboxBoundary.overlapsDirect(base) else {
            throw Problem(L("Für Scans ist ein privater Ordner außerhalb des Eingangs erforderlich."))
        }
        if mkdir(base.path, 0o700) != 0, errno != EEXIST {
            throw Problem(L("Der private Scanordner konnte nicht angelegt werden."))
        }
        _ = try Self.privateDirectoryIdentity(base)
        directory = base.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        guard mkdir(directory.path, 0o700) == 0 else {
            throw Problem(L("Der private Scanordner konnte nicht angelegt werden."))
        }
        directoryIdentity = try Self.privateDirectoryIdentity(directory)
    }

    func prepare(_ scannedURL: URL) throws -> Intake {
        let host = scannedURL.host() ?? ""
        guard scannedURL.isFileURL, host.isEmpty || host == "localhost" else {
            throw Problem(L("Der Scanner hat keine lokale Datei geliefert."))
        }
        let file = scannedURL.standardizedFileURL
        guard file.deletingLastPathComponent().path == directory.path,
            try Self.privateDirectoryIdentity(directory) == directoryIdentity
        else { throw Problem(L("Die Datei stammt nicht aus diesem Scanvorgang.")) }

        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw Problem(L("Die Scandatei konnte nicht geöffnet werden.")) }
        let source = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { source.closeFile() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            info.st_nlink == 1, info.st_flags & UInt32(SF_DATALESS) == 0
        else { throw Problem(L("Die Scandatei muss lokal sein und darf keine Verknüpfung sein.")) }
        guard info.st_size > 0, info.st_size < Self.maximumPDFBytes else {
            throw Problem(L("Die Scandatei ist leer oder zu groß (max. 1 GB)."))
        }
        if file.pathExtension.lowercased() == "pdf" {
            return try checkedPDF(file, source: source, info: info)
        }
        return try preparedImage(file: file, source: source, info: info)
    }

    private func preparedImage(file: URL, source: FileHandle, info: stat) throws -> Intake {
        let version = "\(info.st_dev)-\(info.st_ino)-\(info.st_size)-\(info.st_mtimespec.tv_sec)-\(info.st_mtimespec.tv_nsec)"
        if let prior = converted[file], prior.version == version,
            let stored = try? Intake(prior.intake.source), stored.stamp == prior.intake.stamp
        {
            return stored
        }
        guard info.st_size <= Self.maximumImageBytes,
            let data = try source.read(upToCount: Self.maximumImageBytes + 1), data.count == info.st_size
        else { throw Problem(L("Die Bilddatei ist zu groß oder unvollständig (max. 100 MB).")) }
        let input = try convertImage(data, named: file.deletingPathExtension().lastPathComponent)
        converted[file] = (version, input)
        return input
    }

    private static func privateDirectoryIdentity(_ url: URL) throws -> String {
        var info = stat()
        guard url.resolvingSymlinksInPath().path == url.path, lstat(url.path, &info) == 0,
            info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o777 == 0o700, info.st_uid == geteuid()
        else { throw Problem(L("Der Scanordner muss privat und lokal sein.")) }
        return "\(info.st_dev)-\(info.st_ino)"
    }

    private func checkedPDF(_ file: URL, source: FileHandle, info: stat) throws -> Intake {
        let marker = Data("%PDF-".utf8)
        guard let header = try source.read(upToCount: 1_024), header.range(of: marker) != nil else {
            throw Problem(L("Der Scanner hat kein lesbares PDF geliefert."))
        }
        let intake = try Intake(file)
        guard intake.bytes == info.st_size, intake.stamp.hasPrefix("\(info.st_ino)-\(info.st_dev)-") else {
            throw Problem(L("Die Scandatei wurde während der Übernahme verändert."))
        }
        return intake
    }

    private func convertImage(_ data: Data, named name: String) throws -> Intake {
        let options: CFDictionary = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source), Self.imageTypes.contains(type as String),
            (1...20).contains(CGImageSourceGetCount(source))
        else { throw Problem(L("Unterstützt werden PDF, JPEG, PNG, TIFF und HEIC mit bis zu 20 Bildseiten.")) }
        let target = directory.appending(path: "\(String(name.prefix(100)))-\(UUID().uuidString.prefix(8)).pdf")
        guard let pdf = CGContext(target as CFURL, mediaBox: nil, nil) else {
            throw Problem(L("Das Bild konnte nicht als PDF gespeichert werden."))
        }
        do {
            try Self.writePages(from: source, to: pdf)
            let input = try Intake(target)
            guard input.bytes > 0, input.bytes < Self.maximumPDFBytes,
                let written = CGPDFDocument(target as CFURL), written.numberOfPages == CGImageSourceGetCount(source)
            else { throw Problem(L("Das erzeugte PDF war unvollständig oder zu groß.")) }
            return input
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    private static func writePages(from source: CGImageSource, to pdf: CGContext) throws {
        defer { pdf.closePDF() }
        let thumbnailOptions: CFDictionary =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 8_000,
            ] as CFDictionary
        var remainingPixels: UInt64 = 48_000_000
        for index in 0..<CGImageSourceGetCount(source) {
            try autoreleasepool {
                guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
                    let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
                    let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber,
                    (1...8_000).contains(width.uint64Value), (1...8_000).contains(height.uint64Value)
                else { throw Problem(L("Eine Bildseite hat keine unterstützte Größe.")) }
                let pixels = width.uint64Value * height.uint64Value
                guard pixels <= 24_000_000, pixels <= remainingPixels,
                    let image = CGImageSourceCreateThumbnailAtIndex(source, index, thumbnailOptions)
                else { throw Problem(L("Die Bildseiten sind zu groß oder nicht lesbar.")) }
                remainingPixels -= pixels
                let reportedDPI = (properties[kCGImagePropertyDPIWidth as String] as? NSNumber)?.doubleValue ?? 150
                let dpi = (50...1_200).contains(reportedDPI) ? reportedDPI : 150
                var page = CGRect(x: 0, y: 0, width: Double(image.width) * 72 / dpi, height: Double(image.height) * 72 / dpi)
                pdf.beginPage(mediaBox: &page)
                pdf.draw(image, in: page)
                pdf.endPage()
            }
        }
    }
}
