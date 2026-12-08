import SwiftUI
import ZMFCore

/// Lists saved productions, optionally for one division.
struct ProductionListView: View {
    @Environment(AppModel.self) private var app
    var division: ProductionDivision?
    var title = "Productions"

    private var items: [ProductionDocument] {
        app.productions.productions.filter { division == nil || $0.division == division }
    }

    var body: some View {
        List {
            if items.isEmpty {
                EmptyStateView(symbol: "film.stack", title: "No productions yet",
                               message: "Create one from a show or studio. Every production keeps its script, segments and export here.")
                    .listRowBackground(Color.clear)
            }
            ForEach(items) { d in
                NavigationLink { ProductionDetailView(id: d.id) } label: { ProductionRow(doc: d) }
            }
            .onDelete { idx in
                for i in idx { app.productions.delete(items[i].id) }
            }
        }
        .navigationTitle(title)
        .zmfScreen()
    }
}

struct ProductionRow: View {
    let doc: ProductionDocument
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: doc.artworkSymbol).font(.title2).frame(width: 44, height: 44)
                .background(ZMFTheme.electric.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(ZMFTheme.electric)
            VStack(alignment: .leading, spacing: 3) {
                Text(doc.title).font(.headline)
                Text("\(doc.division.displayName) · \(doc.stage.department)").font(.caption).foregroundStyle(.secondary)
                ProgressView(value: doc.voiceProgress).tint(ZMFTheme.electric)
            }
            if doc.exportedFile != nil { Image(systemName: "checkmark.seal.fill").foregroundStyle(ZMFTheme.success) }
        }
    }
}

/// Final Cut dashboard for one production: departments, segments, generation, export.
struct ProductionDetailView: View {
    @Environment(AppModel.self) private var app
    let id: UUID
    @State private var editing: ProductionSegment?
    @State private var editText = ""
    @State private var confirmDelete = false
    @State private var useModel = true
    @Environment(\.dismiss) private var dismiss

    private var doc: ProductionDocument? { app.productions.doc(id) }
    private var engine: FinalCutEngine { app.finalCut }
    private var runningHere: Bool { engine.activeID == id }

    var body: some View {
        Group {
            if let d = doc { content(d) } else {
                EmptyStateView(symbol: "questionmark.folder", title: "Production not found", message: "It may have been deleted.")
            }
        }
        .navigationTitle(doc?.title ?? "Production")
        .navigationBarTitleDisplayMode(.inline)
        .zmfScreen()
        .sheet(item: $editing) { seg in
            NavigationStack {
                Form {
                    Section("Line") { TextEditor(text: $editText).frame(minHeight: 140) }
                    Section { Text("Saving marks only this segment for regeneration. Everything else is kept.").font(.footnote) }
                }
                .navigationTitle("Edit segment")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let t = editText.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !t.isEmpty { app.productions.update(id) { $0.edit(seg.id, text: t); $0.author = $0.author == .template ? .user : $0.author } }
                            editing = nil
                        }
                    }
                }
            }
        }
        .confirmationDialog("Delete this production and its audio?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if runningHere { engine.cancel() }
                app.productions.delete(id)
                dismiss()
            }
        }
    }

    @ViewBuilder
    private func content(_ d: ProductionDocument) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        StatusPill(text: d.division.displayName)
                        if let s = d.showID { StatusPill(text: "\(s) · S\(d.season)E\(d.episode)", color: ZMFTheme.electricSoft) }
                        if d.isSimulation { StatusPill(text: "Simulation", color: ZMFTheme.warning) }
                    }
                    Text(d.topic).font(.subheadline)
                    if !d.summary.isEmpty { Text(d.summary).font(.footnote).foregroundStyle(.secondary) }
                    Text(d.author.rawValue).font(.caption).foregroundStyle(.secondary)
                    if let disc = d.disclosure { NoticeBanner(symbol: "theatermasks", text: disc) }
                }
            }

            Section("Departments") {
                ForEach(PipelineStage.allCases, id: \.self) { stage in
                    HStack {
                        stageIcon(stage, d)
                        VStack(alignment: .leading) {
                            Text(stage.department).font(.subheadline)
                            Text(stage.task).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Production") {
                stats(d)
                if runningHere || (!engine.status.isEmpty && engine.activeID == nil) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(engine.status).font(.footnote)
                        if runningHere { ProgressView(value: engine.progress).tint(ZMFTheme.electric) }
                    }
                }
                if let e = engine.error, !runningHere {
                    NoticeBanner(symbol: "exclamationmark.triangle", text: e, color: ZMFTheme.danger)
                    NavigationLink("Open Voice Diagnostics") { VoiceDiagnosticsView() }
                }
                if let r = app.resources.pausedReason, runningHere { NoticeBanner(symbol: "pause.circle", text: r) }
                if app.isDrivingLockActive {
                    NoticeBanner(symbol: "car.fill", text: "Generation is paused while driving. Playback still works.")
                } else if runningHere {
                    Button("Stop (finished segments are kept)", role: .destructive) { engine.cancel() }
                } else {
                    if d.author == .template && d.segments.allSatisfy({ $0.audioFile == nil }) {
                        Toggle("Rewrite script with the on-device model", isOn: $useModel)
                        if !app.llm.availability.isAvailable {
                            Text("On-device model: \(app.llm.availability.message). Template lines will be used.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button(d.voiceProgress >= 1 ? "Mix and export" : d.voiceProgress > 0 ? "Continue production" : "Produce") {
                        engine.produce(id, rewriteWithModel: useModel)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(engine.isWorking)
                    HStack {
                        Button("Write script") { engine.rewrite(id) }.disabled(engine.isWorking || !app.llm.availability.isAvailable)
                        Spacer()
                        Button("Voices only") { engine.renderOnly(id) }.disabled(engine.isWorking || d.pendingVoiceSegments.isEmpty)
                        Spacer()
                        Button("Export") { engine.exportOnly(id) }.disabled(engine.isWorking)
                    }
                    .buttonStyle(.bordered)
                    if engine.isWorking && !runningHere {
                        Text("Another production is generating. Jobs run one at a time.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if let item = app.productions.playbackItem(d), let url = app.productions.exportURL(d) {
                Section("Final cut") {
                    Button { app.audio.play([item]) } label: { Label("Play", systemImage: "play.fill") }
                    ShareLink(item: url) { Label("Share or save the audio file", systemImage: "square.and.arrow.up") }
                    if d.division == .asmr {
                        NavigationLink { SleepModeView(item: item) } label: { Label("Play in Sleep Mode", systemImage: "moon.zzz.fill") }
                    }
                    if let qa = d.qaReport { qaView(qa) }
                }
            }

            Section("Cast") {
                ForEach(d.cast, id: \.id) { m in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(m.name).font(.subheadline.weight(.semibold))
                            Text("\(m.role.displayName) · \(m.style.displayName)\(m.character.map { " · \($0)" } ?? "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("Voice", selection: Binding(get: { m.voiceID }, set: { v in
                            app.productions.update(id) { doc in
                                guard let i = doc.cast.firstIndex(where: { $0.id == m.id }) else { return }
                                doc.cast[i].voiceID = v
                                for s in doc.segments where s.speakerID == m.id && s.kind == .dialogue { doc.regenerate(s.id) }
                            }
                        })) {
                            ForEach(app.renderer.availableVoices(for: FinalCutEngine.usage(for: d.division))) { v in Text(v.name).tag(v.id) }
                        }
                        .labelsHidden()
                        .disabled(runningHere)
                    }
                }
                Text("Changing a voice marks that performer's lines for regeneration. Only voices authorized for \(FinalCutEngine.usage(for: d.division).displayName) are listed.")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            Section("Segments (\(d.activeSegments.count))") {
                ForEach(d.segments) { s in segmentRow(d, s) }
            }

            Section {
                Button("Delete production", role: .destructive) { confirmDelete = true }
            }
        }
    }

    private func stageIcon(_ stage: PipelineStage, _ d: ProductionDocument) -> some View {
        let done: Bool = stage.rawValue < d.stage.rawValue || (d.stage == .finalCut && d.exportedFile != nil)
        let current: Bool = stage == d.stage && !done
        let name: String = done ? "checkmark.circle.fill" : (current ? "circle.dotted" : "circle")
        let color: Color = done ? ZMFTheme.success : (current ? ZMFTheme.electric : Color.secondary)
        return Image(systemName: name).foregroundStyle(color)
    }

    private func stats(_ d: ProductionDocument) -> some View {
        let dialogue = d.activeSegments.filter { $0.kind == .dialogue }
        let done = dialogue.filter { $0.status == .generated || $0.status == .approved }.count
        let failed = dialogue.filter { $0.status == .failed }.count
        return VStack(alignment: .leading, spacing: 4) {
            Text("Voice segments: \(done) of \(dialogue.count) generated\(failed > 0 ? " · \(failed) failed" : "")").font(.footnote)
            ProgressView(value: d.voiceProgress).tint(ZMFTheme.electric)
            Text(String(format: "Target length %@ · generated speech %@", Self.time(d.targetMinutes * 60), Self.time(d.generatedVoiceSeconds)))
                .font(.caption).foregroundStyle(.secondary)
            if let s = d.exportedSeconds, d.exportedFile != nil {
                Text("Exported: \(Self.time(s))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func qaView(_ qa: QAReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(qa.passed ? "Quality checks passed" : "Quality notes", systemImage: qa.passed ? "checkmark.seal" : "exclamationmark.triangle")
                .foregroundStyle(qa.passed ? ZMFTheme.success : ZMFTheme.warning)
            Text(String(format: "Peak %.1f dBFS · %.0f%% quiet · speech %@ of %@", qa.peakDBFS, qa.silentFraction * 100,
                        Self.time(qa.voiceSeconds), Self.time(qa.durationSeconds))).font(.caption)
            ForEach(qa.issues, id: \.self) { Text("• " + $0).font(.caption) }
        }
    }

    static func time(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    @ViewBuilder
    private func segmentRow(_ d: ProductionDocument, _ s: ProductionSegment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: Self.symbol(s.kind)).foregroundStyle(ZMFTheme.electric)
                Text(Self.heading(d, s)).font(.caption.weight(.semibold))
                Spacer()
                statusPill(s.status)
            }
            if s.kind == .dialogue {
                Text(s.text).font(.subheadline).foregroundStyle(s.status == .removed ? .secondary : .primary)
                    .strikethrough(s.status == .removed)
                if let l = s.renderLabel, l != "Supported" { Text(l).font(.caption2).foregroundStyle(ZMFTheme.warning) }
                if s.status == .failed, !s.note.isEmpty { Text(s.note).font(.caption2).foregroundStyle(ZMFTheme.danger) }
            } else if !s.triggers.isEmpty {
                Text(s.triggers.map(\.displayName).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .swipeActions(edge: .trailing) {
            if s.status == .removed {
                Button("Restore") { app.productions.update(id) { $0.setStatus(s.id, s.audioFile == nil && s.kind == .dialogue ? .pending : .generated) } }
                    .tint(ZMFTheme.success)
            } else {
                Button("Remove", role: .destructive) { app.productions.update(id) { $0.setStatus(s.id, .removed) } }
            }
        }
        .contextMenu {
            if s.kind == .dialogue && s.status != .removed {
                if s.audioFile != nil {
                    Button { engine.previewSegment(id, segment: s.id) } label: { Label("Play segment", systemImage: "play") }
                    Button { app.productions.update(id) { $0.setStatus(s.id, .approved) } } label: { Label("Approve", systemImage: "checkmark") }
                }
                Button { editText = s.text; editing = s } label: { Label("Edit text", systemImage: "pencil") }
                Button { engine.regenerate(id, segment: s.id) } label: { Label("Regenerate this segment", systemImage: "arrow.clockwise") }
                    .disabled(engine.isWorking || app.isDrivingLockActive)
                Menu("Reassign to") {
                    ForEach(d.cast, id: \.id) { m in
                        Button(m.name) { app.productions.update(id) { $0.reassign(s.id, to: m.id) } }
                    }
                }
                Menu("Style") {
                    ForEach(PerformanceStyle.allCases, id: \.self) { st in
                        Button(st.displayName) {
                            app.productions.update(id) { doc in
                                if let i = doc.segments.firstIndex(where: { $0.id == s.id }) { doc.segments[i].style = st; doc.regenerate(s.id) }
                            }
                        }
                    }
                }
            }
            Button(role: .destructive) { app.productions.update(id) { $0.setStatus(s.id, .removed) } } label: { Label("Remove", systemImage: "trash") }
        }
    }

    private func statusPill(_ s: SegmentStatus) -> some View {
        switch s {
        case .pending: return StatusPill(text: "Pending", color: .secondary)
        case .generated: return StatusPill(text: "Generated", color: ZMFTheme.electric)
        case .approved: return StatusPill(text: "Approved", color: ZMFTheme.success)
        case .failed: return StatusPill(text: "Failed", color: ZMFTheme.danger)
        case .removed: return StatusPill(text: "Removed", color: .secondary)
        }
    }

    static func symbol(_ k: SegmentKind) -> String {
        switch k {
        case .dialogue: return "quote.bubble"
        case .triggers: return "hand.tap"
        case .music: return "music.note"
        case .effect: return "sparkles"
        case .pause: return "pause"
        }
    }

    static func heading(_ d: ProductionDocument, _ s: ProductionSegment) -> String {
        switch s.kind {
        case .dialogue: return "\(d.member(s.speakerID)?.name ?? "Unassigned") · \(s.style.displayName)"
        case .triggers: return String(format: "Triggers · %.0f s", s.plannedSeconds)
        case .music: return "Music · \(s.musicCue.map { "\($0)" } ?? "")"
        case .effect: return "Effect · \(s.effect?.displayName ?? "")"
        case .pause: return String(format: "Pause · %.0f s", s.plannedSeconds)
        }
    }
}
