import SwiftUI
import SwiftData
import LocalAuthentication

@main
struct ZMFNavigatorApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .onAppear { app.location.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background, app.settings.biometricLock { app.isLocked = true }
                    if phase == .active { app.llm.refresh(); app.resources.sample(); consumeIntent() }
                }
        }
        .modelContainer(app.container)
    }

    private func consumeIntent() {
        guard let pending = IntentInbox.shared.take() else { return }
        app.pendingIntent = pending
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        ZStack {
            TabView(selection: $app.tab) {
                ExploreView()
                    .tabItem { Label(AppTab.explore.title, systemImage: AppTab.explore.symbol) }
                    .tag(AppTab.explore)
                TravelView()
                    .tabItem { Label(AppTab.travel.title, systemImage: AppTab.travel.symbol) }
                    .tag(AppTab.travel)
                RadioView()
                    .tabItem { Label(AppTab.radio.title, systemImage: AppTab.radio.symbol) }
                    .tag(AppTab.radio)
                StudioView()
                    .tabItem { Label(AppTab.studio.title, systemImage: AppTab.studio.symbol) }
                    .tag(AppTab.studio)
                ProfileView()
                    .tabItem { Label(AppTab.profile.title, systemImage: AppTab.profile.symbol) }
                    .tag(AppTab.profile)
            }
            .tint(ZMFTheme.electric)
            .safeAreaInset(edge: .bottom) {
                if app.audio.current != nil && !app.navigation.isGuiding {
                    MiniPlayer().padding(.horizontal, 10).padding(.bottom, 54)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(ZMFTheme.spring, value: app.audio.current?.id)

            if !app.settings.hasCompletedOnboarding {
                OnboardingView().transition(.opacity)
            }
            if app.isLocked {
                LockView().transition(.opacity)
            }
        }
        .onChange(of: app.pendingIntent) { _, intent in handle(intent) }
    }

    private func handle(_ intent: PendingIntent?) {
        guard let intent else { return }
        app.pendingIntent = nil
        switch intent {
        case .navigateHome: Task { await app.planNavigation(to: "home") }
        case .playStation(let name): app.tab = .radio; app.radio.play(stationNamed: name)
        case .askJarvis: app.tab = .studio
        }
    }
}

struct MiniPlayer: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let audio = app.audio
        HStack(spacing: 12) {
            Image(systemName: audio.current?.artworkSymbol ?? "waveform")
                .font(.title3).frame(width: 40, height: 40)
                .background(ZMFTheme.electric.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(ZMFTheme.electric)
            VStack(alignment: .leading, spacing: 2) {
                Text(audio.current?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    if audio.current?.isAIGenerated == true { StatusPill(text: "AI-generated") }
                    Text(audio.current?.subtitle ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            WaveformView(isActive: audio.isPlaying, bars: 8).frame(width: 40)
            Button { audio.togglePlayPause() } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill").font(.title2)
            }
            .accessibilityLabel(audio.isPlaying ? "Pause" : "Play")
            Button { audio.skip() } label: { Image(systemName: "forward.fill").font(.title3) }
                .accessibilityLabel("Next")
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .bottom) {
            GeometryReader { g in
                Capsule().fill(ZMFTheme.electric).frame(width: g.size.width * audio.progress, height: 2)
            }.frame(height: 2).padding(.horizontal, 14)
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var app
    @State private var error: String?
    var body: some View {
        ZStack {
            ZMFBackground()
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill").font(.system(size: 56)).foregroundStyle(ZMFTheme.electric)
                Text("ZMF Navigator is locked").font(.title2.bold())
                if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                Button("Unlock") { unlock() }.buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 240)
            }
            .foregroundStyle(.white)
        }
        .onAppear(perform: unlock)
    }

    private func unlock() {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            app.isLocked = false
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock ZMF Navigator") { ok, e in
            Task { @MainActor in
                if ok { app.isLocked = false } else { error = e?.localizedDescription }
            }
        }
    }
}

struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        ZStack {
            ZMFBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("ZMF NAVIGATOR AI").font(.largeTitle.weight(.heavy)).foregroundStyle(ZMFTheme.electric)
                    Text("v0.1.0 — The Journey Begins").font(.headline).foregroundStyle(.white.opacity(0.7))
                    point("cpu", "Local AI only", "Writing, voice cloning and speech run on this iPhone. There is no cloud AI and no account.")
                    point("network", "Internet is used for", "Apple Maps search, routes and traffic; booking links you open; one-time model downloads. You can switch it off in Profile ▸ Privacy.")
                    point("person.badge.shield.checkmark", "Consent first", "Voices can only be cloned with the voice owner's explicit consent. Generated audio is labeled as AI-generated.")
                    point("car.fill", "Driving safety", "While driving, creation tools are locked and navigation prompts always come first.")
                    Button("Get started") {
                        app.settings.hasCompletedOnboarding = true
                        app.location.requestPermission()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 8)
                }
                .padding(24)
            }
        }
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(ZMFTheme.electric).frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(text).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            }
        }
        .glassPanel()
    }
}
