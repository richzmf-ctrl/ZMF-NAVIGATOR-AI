import SwiftUI
import Observation
import ZMFCore

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var fromUser: Bool
    var text: String
    var isToolResult = false
}

/// J.A.R.V.I.S. travel co-pilot. Commands are parsed into structured tool calls that
/// run real app functions (routing, travel comparison, radio, audiobooks). Only open
/// conversation goes to the on-device language model, and its answers never replace
/// tool results for routes, maneuvers or prices.
@MainActor
@Observable
final class JarvisModel {
    private(set) var messages: [ChatMessage] = []
    private(set) var isThinking = false
    var speakReplies = true

    @ObservationIgnored private let chat = ChatSession(instructions: """
        You are J.A.R.V.I.S., the on-device travel companion inside ZMF Navigator. Be concise and friendly. \
        You cannot see live prices, traffic, opening hours or routes: never state them as facts. When asked for those, \
        tell the user to use the app's Travel or Explore tools. Keep driving-time answers under 3 sentences.
        """)
    let llm: LocalLanguageModel
    let settings: AppSettings

    init(llm: LocalLanguageModel, settings: AppSettings) {
        self.llm = llm
        self.settings = settings
        if settings.assistantMemory, let data = try? SecureStore.readEncrypted(Self.memoryURL),
           let saved = try? JSONDecoder().decode([ChatMessage].self, from: data) {
            messages = saved
        }
    }

    static var memoryURL: URL { AppFiles.root.appendingPathComponent("jarvis-memory.enc") }

    private func remember() {
        guard settings.assistantMemory, let data = try? JSONEncoder().encode(Array(messages.suffix(100))) else { return }
        try? SecureStore.writeEncrypted(data, to: Self.memoryURL)
    }

    func clearMemory() {
        messages = []
        chat.reset()
        try? FileManager.default.removeItem(at: Self.memoryURL)
    }

    func send(_ text: String, app: AppModel) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        messages.append(ChatMessage(fromUser: true, text: trimmed))
        isThinking = true
        defer { isThinking = false; remember() }
        let reply = await execute(CommandParser.parse(trimmed), app: app)
        messages.append(ChatMessage(fromUser: false, text: reply.text, isToolResult: reply.tool))
        if speakReplies { speak(reply.text, app: app) }
    }

    private func execute(_ command: AssistantCommand, app: AppModel) async -> (text: String, tool: Bool) {
        switch command {
        case .navigate(let destination):
            return (await app.planNavigation(to: destination), true)
        case .travelSearch(let destination, let mode, let budget):
            app.travel.destination = destination
            app.travel.mode = mode
            if let budget { app.travel.budgetText = String(Int(budget)) }
            app.tab = .travel
            await app.travel.search()
            let top = app.travel.ranked.first
            let summary = top.map { o in
                o.totalPrice.map { "Top result: \(o.provider) — \(String(format: "$%.2f", $0)) (\(o.fareStatus.label.lowercased()))." }
                    ?? "Top result: \(o.provider) — price unavailable; open the provider to check."
            } ?? (app.travel.message ?? "No options found.")
            return ("Compared options to \(destination) using \(mode.title). \(summary)", true)
        case .adventure(let budget):
            app.travel.mode = .zeroBudget
            if let budget {
                app.travel.mode = budget <= 0 ? .zeroBudget : .mysteryDestination
                app.travel.budgetText = String(Int(budget))
            }
            app.tab = .explore
            return ("Opening Explore. Tap Parks, Beaches or Museums to see real nearby places\(budget.map { " — I'll keep it within $\(Int($0))" } ?? ""). I only suggest places MapKit returns; check opening hours before you go.", true)
        case .playStation(let query):
            app.radio.play(stationNamed: query)
            if let s = app.radio.onAir { app.tab = .radio; return ("Tuning in to \(s.callsign), \(s.name).", true) }
            return ("I couldn't find a station called \(query).", true)
        case .createPodcast(let topic):
            if app.isDrivingLockActive { return ("Podcast creation is paused while you drive. I'll be here when you stop.", true) }
            app.podcasts.topic = topic
            app.tab = .studio
            app.podcasts.generate()
            return ("Started a podcast about \(topic) in Podcast Studio.", true)
        case .readNextChapter:
            return (app.audiobooks.playNextChapter(), true)
        case .switchNavigationVoice(let profile):
            let wanted: VoiceProfile?
            if profile == "self" {
                wanted = app.voices.profiles.first(where: { $0.consent.ownerIsAppUser && $0.allows(.navigation) })
            } else {
                wanted = app.voices.profiles.first(where: { $0.displayName.localizedCaseInsensitiveContains(profile) && $0.allows(.navigation) })
            }
            guard let p = wanted else { return ("No approved voice profile matching “\(profile)” is authorized for navigation. Create one in Voice Lab.", true) }
            app.settings.navigationVoiceID = "clone:\(p.id.uuidString)"
            return ("Navigation now uses \(p.displayName).", true)
        case .findAlongRoute(let category):
            app.tab = .explore
            return ("Showing \(category) options near you in Explore — pick one to add it as your destination.", true)
        case .stopAudio:
            app.audio.stop()
            app.radio.stopBroadcast()
            return ("Stopped.", true)
        case .endNavigation:
            app.navigation.end()
            return ("Navigation ended.", true)
        case .conversation(let text):
            do {
                return (try await chat.send(text, model: llm), false)
            } catch {
                return ("\(error.localizedDescription) I can still run commands like “Navigate to…”, “Find the cheapest way to…” or “Start Road Trip FM”.", true)
            }
        }
    }

    private func speak(_ text: String, app: AppModel) {
        let voice = app.renderer.selection(for: app.settings.navigationVoiceID)
        Task {
            if let url = try? await app.renderer.renderCached(String(text.prefix(400)), voice: voice, usage: .assistant, rate: app.settings.speechRate) {
                app.audio.playPrompt(url: url, volume: 1)
            }
        }
    }
}

struct JarvisView: View {
    @Environment(AppModel.self) private var app
    @State private var input = ""

    var body: some View {
        let j = app.jarvis
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if j.messages.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Try:").font(.headline)
                                ForEach(["Find the cheapest way to New York City.", "Take me somewhere interesting within a $50 budget.",
                                         "Start my favorite radio station.", "Create a podcast about Marvel movies.",
                                         "Read the next chapter of my audiobook.", "Switch navigation to my own voice.",
                                         "Find a rest stop along my route."], id: \.self) { s in
                                    Button(s) { send(s) }.font(.subheadline)
                                }
                            }
                            .glassPanel()
                        }
                        ForEach(j.messages) { msg in
                            HStack {
                                if msg.fromUser { Spacer(minLength: 40) }
                                VStack(alignment: .leading, spacing: 4) {
                                    if msg.isToolResult { Text("TOOL RESULT").font(.caption2.weight(.bold)).foregroundStyle(ZMFTheme.electric) }
                                    Text(msg.text).textSelection(.enabled)
                                }
                                .padding(12)
                                .background(msg.fromUser ? ZMFTheme.electric.opacity(0.3) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                                if !msg.fromUser { Spacer(minLength: 40) }
                            }
                            .id(msg.id)
                        }
                        if j.isThinking { ProgressView().tint(ZMFTheme.electric) }
                    }
                    .padding()
                }
                .onChange(of: j.messages.count) { _, _ in
                    if let last = j.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            HStack(spacing: 10) {
                TextField("Ask J.A.R.V.I.S.", text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(12)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                DictationButton(text: $input).font(.title2)
                Button { send(input) } label: { Image(systemName: "arrow.up.circle.fill").font(.largeTitle) }
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
        .foregroundStyle(.white)
        .navigationTitle("J.A.R.V.I.S.")
        .toolbar {
            Menu {
                Toggle("Speak replies", isOn: Bindable(j).speakReplies)
                Button("Clear conversation", role: .destructive) { j.clearMemory() }
            } label: { Image(systemName: "ellipsis.circle") }
        }
        .zmfScreen()
    }

    private func send(_ text: String) {
        input = ""
        Task { await app.jarvis.send(text, app: app) }
    }
}
