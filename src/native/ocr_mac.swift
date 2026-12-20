// SPDX-License-Identifier: GPL-3.0-or-later
import CoreGraphics
import Foundation
import ImageIO
import Vision

private struct OCRPayload: Encodable {
    let text: String
    let low_confidence: Int
}

private struct RecognizedItem {
    let text: String
    let box: CGRect
    let confidence: Float
}

private struct TextRow {
    var items: [RecognizedItem]

    var meanMinY: CGFloat {
        items.reduce(0) { $0 + $1.box.minY } / CGFloat(items.count)
    }

    var meanMaxY: CGFloat {
        items.reduce(0) { $0 + $1.box.maxY } / CGFloat(items.count)
    }

    var meanMidY: CGFloat {
        items.reduce(0) { $0 + $1.box.midY } / CGFloat(items.count)
    }
}

private enum OCRError: LocalizedError {
    case usage
    case missingInput(String)
    case unreadableImage(String)

    var errorDescription: String? {
        switch self {
        case .usage:
            return "Usage: rewave-ocr <image-path>"
        case .missingInput(let path):
            return "Input image file not found: \(path)"
        case .unreadableImage(let path):
            return "Could not decode image: \(path)"
        }
    }
}

private func writeStderr(_ message: String) {
    if let data = (message + "\n").data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

private func writeJSON(_ payload: OCRPayload) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    var data = try encoder.encode(payload)
    data.append(0x0A)
    FileHandle.standardOutput.write(data)
}

private func loadImage(at path: String) throws -> (CGImage, CGImagePropertyOrientation) {
    let url = URL(fileURLWithPath: path)
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
        throw OCRError.missingInput(path)
    }
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        throw OCRError.unreadableImage(path)
    }
    var orientation: CGImagePropertyOrientation = .up
    if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
       let rawValue = properties[kCGImagePropertyOrientation] as? UInt32,
       let parsed = CGImagePropertyOrientation(rawValue: rawValue)
    {
        orientation = parsed
    }
    return (image, orientation)
}

private func orderReadingLines(_ items: [RecognizedItem]) -> String {
    guard !items.isEmpty else { return "" }

    // Vision normalized coordinates place the origin at the bottom-left, so higher midY is higher on the page.
    let topToBottom = items.sorted { a, b in
        if a.box.midY != b.box.midY {
            return a.box.midY > b.box.midY
        }
        return a.box.minX < b.box.minX
    }

    var rows: [TextRow] = []
    rows.reserveCapacity(topToBottom.count)

    for item in topToBottom {
        var bestRowIndex: Int?
        var bestOverlapRatio: CGFloat = 0

        for (index, row) in rows.enumerated() {
            let rowMinY = row.meanMinY
            let rowMaxY = row.meanMaxY
            let overlap = min(item.box.maxY, rowMaxY) - max(item.box.minY, rowMinY)
            if overlap <= 0 {
                continue
            }
            let minHeight = max(1e-6, min(item.box.height, rowMaxY - rowMinY))
            let ratio = overlap / minHeight
            if ratio >= 0.45 && ratio > bestOverlapRatio {
                bestOverlapRatio = ratio
                bestRowIndex = index
            }
        }

        if let rowIndex = bestRowIndex {
            rows[rowIndex].items.append(item)
        } else {
            rows.append(TextRow(items: [item]))
        }
    }

    rows.sort { a, b in
        if a.meanMidY != b.meanMidY {
            return a.meanMidY > b.meanMidY
        }
        let aLeft = a.items.map(\.box.minX).min() ?? 0
        let bLeft = b.items.map(\.box.minX).min() ?? 0
        return aLeft < bLeft
    }

    return rows.map { row in
        row.items
            .sorted { a, b in
                if a.box.minX != b.box.minX {
                    return a.box.minX < b.box.minX
                }
                return a.box.midY > b.box.midY
            }
            .map(\.text)
            .joined(separator: " ")
    }.joined(separator: "\n")
}

private func recognizeText(at imagePath: String) throws -> OCRPayload {
    let (image, orientation) = try loadImage(at: imagePath)

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    if #available(macOS 13.0, *) {
        request.automaticallyDetectsLanguage = true
    }

    let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
    try handler.perform([request])

    let observations = request.results ?? []
    var items: [RecognizedItem] = []
    items.reserveCapacity(observations.count)

    for observation in observations {
        guard let candidate = observation.topCandidates(1).first else { continue }
        let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { continue }
        items.append(
            RecognizedItem(
                text: trimmed,
                box: observation.boundingBox,
                confidence: candidate.confidence
            )
        )
    }

    guard !items.isEmpty else {
        return OCRPayload(text: "", low_confidence: 0)
    }

    let text = orderReadingLines(items)
    let lowConfidence = items.reduce(0) { count, item in
        count + (item.confidence < 0.70 ? 1 : 0)
    }
    return OCRPayload(text: text, low_confidence: lowConfidence)
}

@main
struct RewaveOCR {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 2, !args[1].isEmpty else {
            writeStderr(OCRError.usage.errorDescription ?? "Usage: rewave-ocr <image-path>")
            exit(2)
        }
        do {
            let payload = try recognizeText(at: args[1])
            try writeJSON(payload)
            exit(0)
        } catch {
            writeStderr(error.localizedDescription)
            exit(1)
        }
    }
}
