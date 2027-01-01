// xcrun xcresulttool export attachments --path Run.xcresult --output-path exported
// swift tools/native-tests/import-review.swift --artifacts artifacts exported [another-export ...]
import Foundation
import ImageIO

struct TestAttachments: Decodable {
    let attachments: [Attachment]
}

struct Attachment: Decodable {
    let timestamp: Double?
    let exportedFileName: String
    let suggestedHumanReadableName: String

    // XCTest appends a counter and UUID to the name supplied by the recorder.
    var name: String {
        let stem = (suggestedHumanReadableName as NSString).deletingPathExtension
        let parts = stem.split(separator: "_", omittingEmptySubsequences: false)
        if parts.count >= 3, let suffix = parts.last, UUID(uuidString: String(suffix)) != nil,
            Int(parts[parts.count - 2]) != nil
        {
            return parts.dropLast(2).joined(separator: "_")
        }
        return stem
    }

    func file(in directory: URL) throws -> URL {
        let file = directory.appendingPathComponent(exportedFileName)
        guard file.lastPathComponent == exportedFileName, !exportedFileName.contains("\0"),
            try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else {
            throw ImportError("Invalid exported file for \(suggestedHumanReadableName)")
        }
        return file
    }
}

struct Review: Codable {
    let version: Int
    var journeys: [Journey] = []
}

struct Journey: Codable {
    let journey: String
    let scenario: String
    var capturedAt: Double?
    var frames: [Frame]
}

struct ControlBounds: Codable {
    let x, y, width, height: Double

    var isVisible: Bool {
        x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= 1.000001 && y + height <= 1.000001
    }
}

struct Frame: Codable {
    let id: String
    let title: String
    let action: String
    let from: String?
    let control: ControlBounds?
    var image: String?
    var thumbnail: String?
    var pixelWidth: Int?
    var pixelHeight: Int?

    mutating func importPNG(from attachments: [Attachment], in directory: URL, to images: URL) throws {
        guard let shot = attachments.first else { throw ImportError("Missing PNG attachment: \(id)") }
        guard attachments.count == 1 else { throw ImportError("Duplicate PNG attachment: \(id)") }
        let file = try shot.file(in: directory)
        guard let png = CGImageSourceCreateWithURL(file as CFURL, nil),
            CGImageSourceGetType(png) as String? == "public.png",
            CGImageSourceGetStatus(png) == .statusComplete
        else {
            throw ImportError("Invalid PNG attachment: \(id)")
        }
        let filename = "\(id).png"
        try FileManager.default.copyItem(at: file, to: images.appendingPathComponent(filename))
        image = "review/\(filename)"
        let metadata = CGImageSourceCopyPropertiesAtIndex(png, 0, nil) as? [CFString: Any]
        pixelWidth = metadata?[kCGImagePropertyPixelWidth] as? Int
        pixelHeight = metadata?[kCGImagePropertyPixelHeight] as? Int
        // The grid loads small previews. Zoom and inspection always use the original.
        let small = "\(id).thumb.jpg"
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        let target = images.appendingPathComponent(small)
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(png, 0, options as CFDictionary),
            let destination = CGImageDestinationCreateWithURL(target as CFURL, "public.jpeg" as CFString, 1, nil)
        else { throw ImportError("Cannot create thumbnail for \(id)") }
        CGImageDestinationAddImage(
            destination, thumb, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImportError("Cannot write thumbnail for \(id)") }
        thumbnail = "review/\(small)"
    }
}

struct ImportError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func decode<T: Decodable>(_ type: T.Type, at file: URL) throws -> T {
    do {
        return try JSONDecoder().decode(type, from: Data(contentsOf: file))
    } catch {
        throw ImportError("\(file.path): \(error)")
    }
}

// Resolve a recording only against its own test. Ignore automatic screenshots,
// other tests' attachments and even named PNGs omitted from the recording.
func importTest(_ test: TestAttachments, in directory: URL, images: URL, review: inout Review) throws {
    let named = test.attachments.filter { $0.suggestedHumanReadableName.hasPrefix("review-") }
    let screenshots = Dictionary(grouping: named.filter { $0.exportedFileName.hasSuffix(".png") }, by: \.name)
    for record in named where record.exportedFileName.hasSuffix(".json") {
        var trace = try decode(Journey.self, at: record.file(in: directory))
        guard !trace.journey.isEmpty,
            trace.journey.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }),
            record.name == "review-\(trace.journey)", !trace.frames.isEmpty
        else {
            throw ImportError("Invalid or empty journey in \(record.suggestedHumanReadableName)")
        }
        guard !review.journeys.contains(where: { $0.journey.lowercased() == trace.journey.lowercased() }) else {
            throw ImportError("Duplicate journey: \(trace.journey)")
        }
        trace.capturedAt = record.timestamp
        let prefix = record.name + "-"
        var seen = Set<String>()
        for index in trace.frames.indices {
            let frame = trace.frames[index]
            if let control = frame.control, !control.isVisible || frame.from == nil {
                throw ImportError("Invalid source control for \(frame.id)")
            }
            if let from = frame.from, !seen.contains(from) {
                throw ImportError("\(frame.id) refers to an unknown previous frame: \(from)")
            }
            guard seen.insert(frame.id).inserted else { throw ImportError("Duplicate frame: \(frame.id)") }
            let number = frame.id.dropFirst(prefix.count)
            guard frame.id.hasPrefix(prefix), number.count >= 3, number.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                throw ImportError("Invalid frame ID for \(record.name): \(frame.id)")
            }
            try trace.frames[index].importPNG(
                from: screenshots[frame.id] ?? [], in: directory, to: images)
        }
        review.journeys.append(trace)
    }
}

func run() throws {
    let args = CommandLine.arguments
    guard args.count >= 4, args[1] == "--artifacts" else {
        throw ImportError("Usage: swift tools/native-tests/import-review.swift --artifacts DIR EXPORT [EXPORT ...]")
    }
    let files = FileManager.default
    let artifacts = URL(fileURLWithPath: args[2], isDirectory: true)
    try files.createDirectory(at: artifacts, withIntermediateDirectories: true)
    let images = try files.url(
        for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: artifacts, create: true)
    defer { try? files.removeItem(at: images) }
    var review = Review(version: 1)
    for path in args.dropFirst(3) {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let tests = try decode([TestAttachments].self, at: directory.appendingPathComponent("manifest.json"))
        let before = review.journeys.count
        for test in tests {
            try importTest(test, in: directory, images: images, review: &review)
        }
        guard before < review.journeys.count else { throw ImportError("No review recordings in \(path)") }
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let manifest = try encoder.encode(review)
    let index = artifacts.appendingPathComponent("review.json")
    let destination = artifacts.appendingPathComponent("review")
    if files.fileExists(atPath: destination.path) {
        let previous = try files.contentsOfDirectory(atPath: destination.path)
        if !previous.isEmpty {
            let old = try decode(Review.self, at: index)
            let known = Set(old.journeys.flatMap(\.frames).flatMap { [$0.image, $0.thumbnail].compactMap { $0 } })
            guard previous.allSatisfy({ known.contains("review/\($0)") }) else {
                throw ImportError("Refusing to replace unrelated files in \(destination.path)")
            }
        }
        _ = try files.replaceItemAt(destination, withItemAt: images)
    } else {
        try files.moveItem(at: images, to: destination)
    }
    try manifest.write(to: index, options: .atomic)
    print("Imported \(review.journeys.count) journeys with \(review.journeys.flatMap(\.frames).count) frames.")
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("import-review: \(error)\n".utf8))
    exit(1)
}
