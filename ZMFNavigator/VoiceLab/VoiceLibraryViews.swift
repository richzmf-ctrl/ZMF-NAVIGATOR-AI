import SwiftUI
import PhotosUI
import UIKit
import ZMFCore

/// Decrypted avatar photo, or the profile's symbol.
struct VoiceAvatar: View {
    @Environment(AppModel.self) private var app
    let profile: VoiceProfile
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let f = profile.avatarImageFile, let data = try? app.voices.readFile(f, profile: profile.id), let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: profile.avatarSymbol).resizable().scaledToFit().padding(size * 0.2)
                    .foregroundStyle(ZMFTheme.electric)
            }
        }
        .frame(width: size, height: size)
        .background(Color.white.opacity(0.06))
        .clipShape(Circle())
    }
}

struct VoiceRow: View {
    let profile: VoiceProfile
    var body: some View {
        HStack {
            VoiceAvatar(profile: profile)
            VStack(alignment: .leading) {
                HStack(spacing: 4) {
                    Text(profile.displayName).font(.headline)
                    if profile.isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                }
                Text("\(profile.engine.displayName) · \(profile.approved ? "approved" : "not approved")\(profile.consent.isActive ? "" : " · consent revoked")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct VoiceProfileDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let profileID: UUID
    @State private var newName = ""
    @State private var renaming = false
    @State private var photo: PhotosPickerItem?
    @State private var testText = "Here is something I never said in my recording: the stars look brighter tonight."
    @State private var testStyle: PerformanceStyle = .conversation
    @State private var testLabel: String?
    @State private var testing = false
    @State private var editingUses = false
    @State private var importingWhisper = false
    @State private var recorder = VoiceRecorder()
    @State private var confirmDelete = false

    var body: some View {
        if let p = app.voices.profile(profileID) {
            content(p)
        } else {
            Text("Voice deleted.")
        }
    }

    @ViewBuilder private func content(_ p: VoiceProfile) -> some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    VoiceAvatar(profile: p, size: 64)
                    VStack(alignment: .leading) {
                        Text(p.displayName).font(.title3.weight(.semibold))
                        Text("Voice ID " + String(p.id.uuidString.prefix(8))).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
                PhotosPicker(selection: $photo, matching: .images) { Label("Choose avatar photo", systemImage: "photo") }
                Button("Rename") { newName = p.displayName; renaming = true }
                Button(p.isFavorite ? "Remove from favorites" : "Add to favorites") { app.voices.toggleFavorite(p.id) }
                Button("Duplicate") { app.voices.duplicate(p.id) }
                Button(p.isArchived ? "Unarchive" : "Archive") { app.voices.setArchived(p.id, !p.isArchived) }
            }
            Section("Profile") {
                LabeledContent("Engine", value: p.engine.displayName)
                LabeledContent("Model and version", value: p.engineVersion)
                LabeledContent("Mode", value: p.cloneMode.displayName)
                LabeledContent("Created", value: p.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Languages", value: p.languages.joined(separator: ", "))
                LabeledContent("Storage", value: AppFiles.format(app.voices.storageBytes(p.id)))
                if !p.conditioningFiles.isEmpty {
                    LabeledContent("Reference styles", value: p.conditioningFiles.keys.sorted().joined(separator: ", "))
                }
            }
            Section {
                ForEach(PerformanceResolver.capabilitySummary(p.capabilities, availableKeys: p.availableStyleKeys,
                                                               hasWhisperRecordings: !p.whisperRecordingFiles.isEmpty)) { item in
                    LabeledContent(item.style.displayName, value: item.status.rawValue)
                }
            } header: { Text("Vocal styles (what this engine really supports)") } footer: {
                Text("Pocket TTS follows the delivery of the reference recording. It has no verified whisper or singing mode, so those are labeled substitutes or unavailable.")
            }
            Section("Whisper") {
                LabeledContent("Whisper capability", value: p.whisperStatus.rawValue)
                LabeledContent("Singing capability", value: p.singingStatus.rawValue)
                LabeledContent("Recorded whisper clips", value: "\(p.whisperRecordingFiles.count)")
                HStack {
                    Button(recorder.isRecording ? "Stop (\(Int(recorder.elapsed)) s)" : "Record a whisper") {
                        if recorder.isRecording {
                            if let url = recorder.stop() { Task { await app.voiceLab.addWhisperRecording(profileID: p.id, from: url) } }
                        } else {
                            Task { _ = try? await recorder.start() }
                        }
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    Button("Import") { importingWhisper = true }.buttonStyle(.borderless)
                }
                if !p.whisperRecordingFiles.isEmpty {
                    Button("Remove whisper recordings", role: .destructive) { app.voiceLab.removeWhisperRecordings(profileID: p.id) }
                }
                Text("Your own whispered recordings are played back as recordings in ASMR productions and labeled that way. They are not converted into a synthetic whisper.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let q = p.quality {
                Section("Audio quality assessment (measured)") {
                    LabeledContent("Speech", value: String(format: "%.1f s", q.speechSeconds))
                    LabeledContent("SNR estimate", value: String(format: "%.0f dB", q.estimatedSNRdB))
                    LabeledContent("Peak", value: String(format: "%.1f dBFS", q.peakDBFS))
                    LabeledContent("Clipping", value: String(format: "%.2f%%", q.clippedFraction * 100))
                    LabeledContent("Grade", value: q.grade)
                }
            }
            Section("Try it with new words") {
                TextField("Text", text: $testText, axis: .vertical)
                Picker("Style", selection: $testStyle) {
                    ForEach(PerformanceStyle.allCases) { Text($0.displayName).tag($0) }
                }
                Button(testing ? "Generating on device…" : "Speak") {
                    Task {
                        testing = true
                        testLabel = await app.voiceLab.testSpeak(p, text: testText, style: testStyle)
                        testing = false
                    }
                }
                .disabled(!p.approved || testing || testText.isEmpty)
                if let l = testLabel { Text("You heard: " + l).font(.caption) }
                if let e = app.voiceLab.error { Text(e).font(.caption).foregroundStyle(ZMFTheme.warning) }
            }
            Section("Consent") {
                LabeledContent("Voice owner", value: p.consent.voiceOwnerName)
                Text(p.consent.statement).font(.footnote)
                LabeledContent("Granted", value: p.consent.grantedAt.formatted(date: .abbreviated, time: .shortened))
                if let r = p.consent.revokedAt { LabeledContent("Revoked", value: r.formatted(date: .abbreviated, time: .shortened)) }
                Text("Authorized uses: " + p.consent.grantedUsages.map(\.displayName).sorted().joined(separator: ", ")).font(.caption)
                if p.consent.isActive && p.engine != .system {
                    Button("Change authorized uses") { editingUses = true }
                }
            }
            Section {
                Button("Preview") { Task { await app.voiceLab.previewProfile(p) } }.disabled(!p.approved)
                if !p.approved && p.consent.isActive && p.conditioningFiles.isEmpty == false {
                    Button("Approve this voice") { app.voices.update(p.id) { $0.approved = true } }
                }
                if p.allows(.navigation) {
                    Button(app.settings.navigationVoiceID == "clone:\(p.id.uuidString)" ? "✓ Navigation voice" : "Use for navigation") {
                        app.settings.navigationVoiceID = "clone:\(p.id.uuidString)"
                    }
                }
                if p.consent.isActive {
                    Button("Revoke authorization", role: .destructive) { app.voices.revokeConsent(p.id) }
                }
                Button("Delete voice and all its data", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(p.displayName)
        .zmfScreen()
        .alert("Rename voice", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { app.voices.rename(p.id, to: newName) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(p.displayName)? Reference recordings, conditioning, previews and cached speech are removed from this iPhone.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if app.settings.navigationVoiceID.contains(p.id.uuidString) { app.settings.navigationVoiceID = VoiceSelection.systemDefaultID }
                app.voices.delete(p.id)
                dismiss()
            }
        }
        .sheet(isPresented: $editingUses) { UsageEditor(profile: p) }
        .fileImporter(isPresented: $importingWhisper, allowedContentTypes: [.audio, .movie]) { result in
            if case .success(let url) = result { Task { await app.voiceLab.addWhisperRecording(profileID: p.id, from: url) } }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data),
                   let jpeg = img.preparingThumbnail(of: CGSize(width: 256, height: 256))?.jpegData(compressionQuality: 0.8) {
                    app.voiceLab.setAvatar(profileID: p.id, imageData: jpeg)
                }
            }
        }
    }
}

/// Changing authorized uses requires the owner to confirm the consent statement again.
struct UsageEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let profile: VoiceProfile
    @State private var usages: Set<VoiceUsage> = []
    @State private var confirmed = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Authorized uses") {
                    ForEach(VoiceUsage.allCases) { u in
                        Toggle(u.displayName, isOn: Binding(get: { usages.contains(u) },
                                                             set: { if $0 { usages.insert(u) } else { usages.remove(u) } }))
                    }
                }
                Section {
                    Text(profile.consent.statement).font(.footnote)
                    Toggle("\(profile.consent.voiceOwnerName) confirms this statement for the uses above", isOn: $confirmed)
                }
            }
            .navigationTitle("Authorized uses")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { app.voices.updateUsages(profile.id, usages); dismiss() }.disabled(!confirmed || usages.isEmpty)
                }
            }
            .onAppear { usages = profile.consent.grantedUsages }
        }
    }
}
