// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation
import CoreMedia
import Foundation
import Speech

struct TimedToken {
    let text: String
    let start: Double
    let end: Double
    let joinedToPrevious: Bool
}

struct SubtitleCue {
    let start: Double
    let end: Double
    let text: String
}

enum TranscribeError: LocalizedError {
    case usage
    case unsupportedOS
    case unavailable
    case missingInput(String)
    case noLocale
    case noSpeech

    var errorDescription: String? {
        switch self {
        case .usage:
            return "Usage: rewave-transcribe <input-wav-or-audio> <output-srt> [locale]"
        case .unsupportedOS:
            return "macOS 26 or later is required for native offline transcription"
        case .unavailable:
            return "SpeechTranscriber is not available on this Mac"
        case .missingInput(let path):
            return "Input audio file not found: \(path)"
        case .noLocale:
            return "No supported speech transcription locale available"
        case .noSpeech:
            return "No speech detected"
        }
    }
}

private func writeStderr(_ message: String) {
    if let data = (message + "\n").data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

private func validRange(_ range: CMTimeRange?) -> (Double, Double)? {
    guard let range,
          range.isValid,
          !range.isIndefinite,
          !range.isEmpty,
          range.start.isNumeric,
          range.duration.isNumeric
    else {
        return nil
    }
    let start = CMTimeGetSeconds(range.start)
    let duration = CMTimeGetSeconds(range.duration)
    guard start.isFinite, duration.isFinite else { return nil }
    let clampedStart = max(0.0, start)
    let clampedEnd = max(clampedStart, clampedStart + max(0.0, duration))
    return (clampedStart, clampedEnd)
}

private func isSentenceEnd(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let last = trimmed.last else { return false }
    if ".!?。！？…".contains(last) {
        return true
    }
    // Handle closing quotes/brackets right after sentence-ending punctuation, e.g. `hello."`
    if "\"'”’)]}»」』".contains(last), trimmed.count >= 2 {
        let withoutCloser = trimmed.dropLast()
        if let beforeCloser = withoutCloser.last, ".!?。！？…".contains(beforeCloser) {
            return true
        }
    }
    return false
}

private func isLeadingPunctuation(_ text: String) -> Bool {
    guard let first = text.first else { return false }
    return ".,!?;:%)]}”’。！？、；：」』…".contains(first)
}

private func appendTokenText(_ current: String, _ token: TimedToken) -> String {
    if current.isEmpty {
        return token.text
    }
    if token.joinedToPrevious || isLeadingPunctuation(token.text) {
        return current + token.text
    }
    return current + " " + token.text
}

private func formatSRTTime(_ seconds: Double) -> String {
    let totalMs = max(0, Int((seconds * 1000.0).rounded()))
    let ms = totalMs % 1000
    let totalSec = totalMs / 1000
    let sec = totalSec % 60
    let totalMin = totalSec / 60
    let min = totalMin % 60
    let hr = totalMin / 60
    return String(format: "%02d:%02d:%02d,%03d", hr, min, sec, ms)
}

private func buildCues(from tokens: [TimedToken]) -> [SubtitleCue] {
    guard !tokens.isEmpty else { return [] }

    let maxGap = 0.55
    let maxWords = 9
    let maxChars = 48

    var rawCues: [SubtitleCue] = []
    var cueText = ""
    var cueStart = 0.0
    var cueEnd = 0.0
    var wordCount = 0

    func flush() {
        let cleaned = cueText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            rawCues.append(SubtitleCue(start: cueStart, end: max(cueEnd, cueStart + 0.05), text: cleaned))
        }
        cueText = ""
        wordCount = 0
    }

    for token in tokens {
        let gap = wordCount > 0 ? (token.start - cueEnd) : 0.0
        let candidateText = appendTokenText(cueText, token)
        let isPunctOnly = token.text.allSatisfy { $0.isPunctuation }
        let addsWord = isPunctOnly ? 0 : 1
        let mustAttach = isPunctOnly || token.joinedToPrevious

        if wordCount > 0 && !mustAttach {
            let exceedsGap = gap >= maxGap
            let exceedsWords = (wordCount + addsWord) > maxWords
            let exceedsChars = candidateText.count > maxChars
            if exceedsGap || exceedsWords || exceedsChars {
                flush()
            }
        }

        if wordCount == 0 && cueText.isEmpty {
            cueStart = token.start
            cueEnd = token.end
            cueText = token.text
            wordCount = max(1, addsWord)
        } else {
            cueText = appendTokenText(cueText, token)
            cueEnd = max(cueEnd, token.end)
            wordCount += addsWord
        }

        if isSentenceEnd(token.text) {
            flush()
        }
    }
    flush()

    // Enforce strictly monotonic, non-overlapping millisecond timestamps (end > start).
    var normalized: [SubtitleCue] = []
    var previousEndMs = 0
    for (idx, cue) in rawCues.enumerated() {
        var startMs = max(0, Int((cue.start * 1000.0).rounded()))
        var endMs = max(startMs + 50, Int((cue.end * 1000.0).rounded()))

        if startMs < previousEndMs {
            startMs = previousEndMs
        }
        if idx + 1 < rawCues.count {
            let nextStartMs = max(0, Int((rawCues[idx + 1].start * 1000.0).rounded()))
            if nextStartMs > startMs && endMs > nextStartMs {
                endMs = nextStartMs
            }
        }
        if endMs <= startMs {
            endMs = startMs + 50
        }
        previousEndMs = endMs
        normalized.append(SubtitleCue(
            start: Double(startMs) / 1000.0,
            end: Double(endMs) / 1000.0,
            text: cue.text
        ))
    }
    return normalized
}

private func renderSRT(_ cues: [SubtitleCue]) -> String {
    var lines: [String] = []
    lines.reserveCapacity(cues.count * 4)
    for (index, cue) in cues.enumerated() {
        lines.append("\(index + 1)")
        lines.append("\(formatSRTTime(cue.start)) --> \(formatSRTTime(cue.end))")
        lines.append(cue.text)
        lines.append("")
    }
    return lines.joined(separator: "\n")
}

@available(macOS 26.0, *)
private func resolveLocale(requestedIdentifier: String?) async throws -> Locale {
    let requested = requestedIdentifier.flatMap { $0.isEmpty ? nil : Locale(identifier: $0) } ?? Locale.current
    if let match = await SpeechTranscriber.supportedLocale(equivalentTo: requested) {
        return match
    }
    if let english = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US")) {
        return english
    }
    if let installed = await SpeechTranscriber.installedLocales.first {
        return installed
    }
    if let supported = await SpeechTranscriber.supportedLocales.first {
        return supported
    }
    throw TranscribeError.noLocale
}

@available(macOS 26.0, *)
private func extractTokens(from attributed: AttributedString, fallbackRange: CMTimeRange) -> [TimedToken] {
    var tokens: [TimedToken] = []
    let fallback = validRange(fallbackRange)
    var lastEnd = fallback?.0 ?? 0.0
    var sawLeadingSpace = true

    for run in attributed.runs {
        let raw = String(attributed[run.range].characters)
        if raw.isEmpty { continue }

        let startsWithSpace = raw.first?.isWhitespace ?? false
        let endsWithSpace = raw.last?.isWhitespace ?? false
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            sawLeadingSpace = true
            continue
        }

        let joined = !sawLeadingSpace && !startsWithSpace
        sawLeadingSpace = endsWithSpace

        let timing: (Double, Double)
        if let runTiming = validRange(run.audioTimeRange) {
            timing = runTiming
        } else if !tokens.isEmpty && (joined || isLeadingPunctuation(trimmed)) {
            timing = (lastEnd, lastEnd)
        } else if let fallback {
            timing = fallback
        } else {
            timing = (lastEnd, lastEnd + 0.1)
        }
        let start = timing.0
        let end = max(timing.1, start)
        lastEnd = max(lastEnd, end)

        // If a single timed run contains multiple whitespace-separated words, split evenly across its span.
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if parts.count <= 1 {
            tokens.append(TimedToken(text: trimmed, start: start, end: end, joinedToPrevious: joined))
        } else {
            let totalChars = max(1, parts.reduce(0) { $0 + $1.count })
            let span = max(0.0, end - start)
            var cursor = start
            for (i, part) in parts.enumerated() {
                let frac = Double(part.count) / Double(totalChars)
                let nextCursor = (i + 1 == parts.count) ? end : (cursor + span * frac)
                tokens.append(TimedToken(
                    text: part,
                    start: cursor,
                    end: max(cursor, nextCursor),
                    joinedToPrevious: i == 0 ? joined : false
                ))
                cursor = nextCursor
            }
        }
    }
    return tokens
}

@available(macOS 26.0, *)
private func transcribe(inputPath: String, outputPath: String, localeIdentifier: String?) async throws {
    guard SpeechTranscriber.isAvailable else {
        throw TranscribeError.unavailable
    }
    let inputURL = URL(fileURLWithPath: inputPath)
    guard FileManager.default.fileExists(atPath: inputURL.path) else {
        throw TranscribeError.missingInput(inputPath)
    }

    let locale = try await resolveLocale(requestedIdentifier: localeIdentifier)
    let transcriber = SpeechTranscriber(
        locale: locale,
        transcriptionOptions: [],
        reportingOptions: [],
        attributeOptions: [.audioTimeRange]
    )

    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        try await request.downloadAndInstall()
    }

    let audioFile = try AVAudioFile(forReading: inputURL)
    guard audioFile.length > 0 else {
        throw TranscribeError.noSpeech
    }
    let analyzer = SpeechAnalyzer(modules: [transcriber])

    let collector = Task<[TimedToken], Error> {
        var collected: [TimedToken] = []
        for try await result in transcriber.results {
            guard result.isFinal else { continue }
            let resultTokens = extractTokens(from: result.text, fallbackRange: result.range)
            collected.append(contentsOf: resultTokens)
        }
        return collected
    }

    let lastSampleTime: CMTime?
    do {
        lastSampleTime = try await analyzer.analyzeSequence(from: audioFile)
        if let lastSampleTime {
            try await analyzer.finalizeAndFinish(through: lastSampleTime)
        } else {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        }
    } catch {
        collector.cancel()
        await analyzer.cancelAndFinishNow()
        throw error
    }

    let tokens = try await collector.value
    let cues = buildCues(from: tokens)
    guard !cues.isEmpty else {
        throw TranscribeError.noSpeech
    }

    let srt = renderSRT(cues)
    let outputURL = URL(fileURLWithPath: outputPath)
    try srt.write(to: outputURL, atomically: true, encoding: .utf8)
}

@main
struct RewaveTranscribe {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count == 3 || args.count == 4 else {
            writeStderr(TranscribeError.usage.errorDescription ?? "Invalid arguments")
            exit(2)
        }
        let inputPath = args[1]
        let outputPath = args[2]
        let localeArg = args.count == 4 ? args[3] : nil

        if #available(macOS 26.0, *) {
            do {
                try await transcribe(inputPath: inputPath, outputPath: outputPath, localeIdentifier: localeArg)
                exit(0)
            } catch {
                writeStderr(error.localizedDescription)
                exit(1)
            }
        } else {
            writeStderr(TranscribeError.unsupportedOS.errorDescription ?? "macOS 26+ required")
            exit(1)
        }
    }
}
