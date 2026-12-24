import Foundation
import FoundationModels

enum Lesson {
    static var supportsAI: Bool {
        if #available(macOS 26, *) { return SystemLanguageModel.default.availability == .available }
        return false
    }

    static var availability: String {
        guard #available(macOS 26, *) else { return "Apple Intelligence requires macOS 26 or later." }
        switch SystemLanguageModel.default.availability {
        case .available: return "Apple Intelligence is ready"
        case .unavailable(.appleIntelligenceNotEnabled): return "Enable Apple Intelligence in System Settings."
        case .unavailable(.modelNotReady): return "Apple Intelligence is getting ready. Try again later."
        default: return "Apple Intelligence isn’t available on this Mac."
        }
    }
}

struct Options: Codable, Sendable, Equatable {
    static let naturalNames = ["Heart", "Michael", "Bella", "George"]
    static let systemNames = ["Samantha", "Daniel", "Karen", "Rishi"]
    var mode = "local"
    var depth = "brief"
    var duo = false
    var natural = false
    var host = "Daniel"
    var voice = "Samantha"
    var model = "gpt-4.1-mini"

    var names: [String] { natural ? Self.naturalNames : Self.systemNames }
    var cast: String { duo ? host + " & " + voice : voice }
    var style: String { mode == "device" ? "Apple Intelligence" : mode == "ai" ? "OpenAI" : "Local highlights" }

    mutating func setNatural(_ enabled: Bool) {
        natural = enabled
        host = enabled ? "Heart" : "Daniel"
        voice = enabled ? "Michael" : "Samantha"
    }
}

struct PlanRequest: Encodable, Sendable, Equatable {
    let chapters: [Chapter]
    let depth: String
    let mode: String
}
struct Plan: Decodable, Sendable {
    let sections: Int
    let minutes: Double
}

struct Topic: Codable, Sendable, Equatable {
    let topic: String
    let lines: [String]
    var start: Double?
    let transcript: Bool?
}

struct Output: Decodable, Sendable {
    let script: String
    let dialogue: [Topic]?
    let notes: [String]?
    let fallbacks: [Int]?
}

struct Pending: Codable, Identifiable, Sendable {
    let id: UUID
    let created: Date
    let title: String
    let chapter: Chapter
    let options: Options
    var series: UUID?
    var number: Int?
    var bookTitle: String?
    var paid: Bool { options.mode == "ai" && chapter.script == nil }
}

struct Question: Codable, Sendable {
    let id: String
    let prompt: String
    let quote: String
    let options: [String]
    let answer: String
    let generated: Bool?
}
struct QuizRequest: Encodable, Sendable {
    let script: String
    let device: Bool
    let previous: [Question]
    let single: Bool
}
