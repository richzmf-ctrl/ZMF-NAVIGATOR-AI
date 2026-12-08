import Foundation
import Observation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum LLMAvailability: Equatable {
    case available
    case unavailable(String)

    var isAvailable: Bool { self == .available }
    var message: String {
        switch self {
        case .available: return "On-device model ready"
        case .unavailable(let why): return why
        }
    }
}

enum LLMError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        switch self {
        case .unavailable(let m): return "Local language model unavailable: \(m)"
        }
    }
}

/// Local text generation. The only backend in v0.1 is Apple's on-device Foundation
/// Model (no Private Cloud Compute, no third-party servers). There is deliberately no
/// cloud fallback: when the model is unavailable, AI writing features say so.
@MainActor
@Observable
final class LocalLanguageModel {
    private(set) var availability: LLMAvailability = .unavailable("Checking…")
    private(set) var isGenerating = false

    init() { refresh() }

    /// Called by the AI resource manager before other heavy work. Each generation
    /// uses a short-lived session and iOS manages the system model's memory, so
    /// ZMF holds nothing to release between jobs.
    func releaseSession() {}

    func refresh() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                availability = .available
            case .unavailable(let reason):
                availability = .unavailable(Self.describe(reason))
            }
            return
        }
        #endif
        availability = .unavailable("Requires iOS 26 with Apple Intelligence. A downloadable MLX model is planned.")
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible: return "This device doesn't support Apple Intelligence."
        case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in Settings to enable local AI writing."
        case .modelNotReady: return "The on-device model is still downloading (managed by iOS)."
        @unknown default: return "On-device model unavailable."
        }
    }
    #endif

    /// One-shot generation with fresh context (keeps within the model's context window).
    func generate(instructions: String, prompt: String, temperature: Double = 0.8) async throws -> String {
        refresh()
        guard availability.isAvailable else { throw LLMError.unavailable(availability.message) }
        isGenerating = true
        defer { isGenerating = false }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: temperature))
            return response.content
        }
        #endif
        throw LLMError.unavailable(availability.message)
    }
}

/// Multi-turn chat for J.A.R.V.I.S., keeping one session (and its transcript) alive.
@MainActor
final class ChatSession {
    #if canImport(FoundationModels)
    private var storage: Any?
    #endif
    let instructions: String

    init(instructions: String) { self.instructions = instructions }

    func reset() {
        #if canImport(FoundationModels)
        storage = nil
        #endif
    }

    func send(_ message: String, model: LocalLanguageModel) async throws -> String {
        model.refresh()
        guard model.availability.isAvailable else { throw LLMError.unavailable(model.availability.message) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session: LanguageModelSession
            if let s = storage as? LanguageModelSession { session = s } else {
                session = LanguageModelSession(instructions: instructions)
                storage = session
            }
            do {
                return try await session.respond(to: message).content
            } catch {
                // Most likely the context window filled up: start fresh and retry once.
                let fresh = LanguageModelSession(instructions: instructions)
                storage = fresh
                return try await fresh.respond(to: message).content
            }
        }
        #endif
        throw LLMError.unavailable(model.availability.message)
    }
}
