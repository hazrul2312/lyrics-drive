import SwiftUI

struct ContentView: View {
    @StateObject private var auth = SpotifyAuth.shared
    @StateObject private var engine = LyricsEngine.shared
    @StateObject private var drive = DriveSession.shared
    @StateObject private var preparation = DeparturePreparation.shared
    @State private var settings = false
    @State private var guide = false
    @State private var confirmDisconnect = false
    @State private var cachedTrackCount = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if auth.isAuthorized { listeningView }
                    else { welcomeView }
                }
                .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 32)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Lyrics").navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { settings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $settings) { settingsView }
            .sheet(isPresented: $guide) { setupView }
            .onAppear { installSimulatorPreviewIfRequested() }
            .task(id: auth.isAuthorized) {
                guard auth.isAuthorized, !isSimulatorPreview else { return }
                await preparation.prepare()
                preparation.schedule()
            }
            .onChange(of: scenePhase) { _, phase in
                guard !isSimulatorPreview else { return }
                if phase == .active, auth.isAuthorized { Task { await preparation.prepare() } }
                if phase == .background { preparation.schedule() }
            }
        }
        .tint(.green)
    }

    private var listeningView: some View {
        Group {
            HStack(spacing: 16) {
                artwork
                VStack(alignment: .leading, spacing: 5) {
                    Text(engine.snapshot.playback?.title ?? "Ready when you are")
                        .font(.title3.weight(.semibold)).lineLimit(2)
                    Text(engine.snapshot.playback?.artist ?? "Play a song in Spotify")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Label("Spotify", systemImage: "music.note")
                        .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if engine.isRunning { lyricsCard } else { preparationCard }
            VStack(spacing: 14) {
                Button {
                    Task { if engine.isRunning { await engine.stop() } else { await engine.start() } }
                } label: {
                    Label(engine.isRunning ? "Stop sync" : "Start sync", systemImage: engine.isRunning ? "stop.fill" : "waveform")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(engine.isRunning ? Color(uiColor: .secondarySystemGroupedBackground) : .green)
                .foregroundStyle(engine.isRunning ? Color.primary : Color.black)

                HStack(spacing: 6) {
                    Circle().fill(engine.isRunning ? .green : .secondary).frame(width: 5, height: 5)
                    Text(engine.isRunning ? "Following Spotify" : "Shortcuts will start lyrics when CarPlay connects")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if engine.isRunning, !engine.status.isEmpty, engine.status != "Syncing" {
                    Text(engine.status).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if engine.isRunning, !engine.snapshot.lines.isEmpty, engine.snapshot.message == nil, engine.snapshot.isEstimated != true {
                    Label("Full lyrics are ready", systemImage: "checkmark.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button { guide = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "car.side.fill").font(.title3).foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Bring it to CarPlay").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text("Add the widget and start automatically in the car").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }.padding(18)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
            }.buttonStyle(.plain)
        }
    }

    private var artwork: some View {
        AsyncImage(url: engine.snapshot.playback?.artworkURL.flatMap(URL.init(string:))) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Color(uiColor: .tertiarySystemFill)
                Image(systemName: "music.note").font(.system(size: 28, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }

    private var preparationCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Automatic car standby", systemImage: "car.side.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
            if let song = preparation.song, song.isUsable(at: Date()) {
                Text(song.playback.title).font(.title2.weight(.bold)).lineLimit(2)
                Text(song.playback.artist).font(.subheadline).foregroundStyle(.secondary)
                let seconds = Int(song.playback.progress)
                Label(String(format: song.positionEstimated == true ? "Estimated last position %d:%02d" : "Saved paused position %d:%02d",
                             seconds / 60, seconds % 60), systemImage: "pause.circle")
                    .font(.subheadline).monospacedDigit()
                Text("Prepared on \(song.preparedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(preparation.enabled ? "Waiting for a paused song" : "Automatic standby is off")
                    .font(.title2.weight(.bold))
            }
            Text(preparation.status).font(.footnote).foregroundStyle(.secondary)
            Button {
                Task { await preparation.prepare(force: true); preparation.schedule() }
            } label: {
                HStack {
                    if preparation.isPreparing { ProgressView() }
                    Text(preparation.isPreparing ? "Checking" : "Check now")
                }
            }.buttonStyle(.bordered).disabled(preparation.isPreparing || !preparation.enabled)
            Text("No need to play music first. The app prepares your paused song when it is online and gets a chance to run; iOS decides when that is.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 28))
    }

    private var lyricsCard: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let words = engine.snapshot.display(at: context.date)
            let index = engine.snapshot.index(at: context.date)
            let previous = index.flatMap { $0 > 0 ? engine.snapshot.lines[$0 - 1].text : nil } ?? ""
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 6) {
                    Image(systemName: "quote.bubble.fill")
                    Text("Live lyrics")
                    Spacer()
                    if engine.snapshot.playback?.isPlaying == false { Image(systemName: "pause.fill") }
                }.font(.caption.weight(.medium)).foregroundStyle(.tertiary)
                Spacer(minLength: 6)
                Text(previous.isEmpty ? " " : previous)
                    .font(.title3.weight(.semibold)).foregroundStyle(.tertiary).lineLimit(2)
                    .accessibilityHidden(previous.isEmpty)
                Text(words.current)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .tracking(-0.6).lineSpacing(5).lineLimit(4).minimumScaleFactor(0.8)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .accessibilityLabel("Current lyric: \(words.current)")
                Text(words.next.isEmpty ? " " : words.next)
                    .font(.title3.weight(.semibold)).foregroundStyle(.secondary).lineLimit(2)
                    .accessibilityHidden(words.next.isEmpty)
                Spacer(minLength: 6)
                HStack {
                    Text("Synced lyrics").font(.system(size: 10, weight: .medium)).tracking(1)
                    Spacer()
                    if engine.timingOffset != 0 {
                        Text("\(engine.timingOffset, specifier: "%+.1f")s").font(.caption2.monospacedDigit())
                    }
                }.foregroundStyle(.tertiary)
            }
            .padding(26).frame(maxWidth: .infinity, minHeight: 340, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 28))
            .animation(.smooth(duration: 0.28), value: index)
        }
    }

    private var welcomeView: some View {
        VStack(alignment: .leading, spacing: 28) {
            ZStack {
                RoundedRectangle(cornerRadius: 28).fill(.green.opacity(0.1)).frame(width: 104, height: 104)
                Image(systemName: "quote.bubble.fill").font(.system(size: 44, weight: .medium)).foregroundStyle(.green)
            }.padding(.top, 30)
            VStack(alignment: .leading, spacing: 12) {
                Text("Every line, right in front of you.")
                    .font(.system(size: 34, weight: .bold)).tracking(-1)
                Text("Connect Spotify to show synced lyrics\non CarPlay and your Lock Screen.")
                    .font(.title3).foregroundStyle(.secondary).lineSpacing(5)
            }
            Button { auth.login() } label: {
                HStack {
                    Spacer()
                    if auth.isConnecting { ProgressView().tint(.black) }
                    else { Image(systemName: "music.note") }
                    Text(auth.isConnecting ? "Connecting" : "Connect Spotify").font(.headline)
                    Spacer()
                }.padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).foregroundStyle(.black).disabled(auth.isConnecting)
            Text("Free lyrics · No ads · No extra subscription")
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            if !auth.errorMessage.isEmpty {
                Text(auth.errorMessage).font(.footnote).foregroundStyle(.orange)
            }
            if auth.clientID.isEmpty {
                Button("Enter Spotify Client ID") { settings = true }.font(.footnote)
            }
        }
    }

    private var settingsView: some View {
        NavigationStack {
            Form {
                preparationSettings
                Section {
                    LyricsCard(title: "CarPlay lyrics preview", current: "Every line of lyrics\nin step with the music", next: "The next melody is on its way",
                        appearance: engine.appearance, isEstimated: engine.snapshot.isEstimated == true)
                        .padding(16).frame(height: 132)
                        .foregroundStyle(.white)
                        .background(Color(red: 0.035, green: 0.08, blue: 0.065), in: RoundedRectangle(cornerRadius: 18))
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                    Picker("Font", selection: appearanceBinding(\.typeface)) {
                        ForEach(LyricsAppearance.Typeface.allCases, id: \.self) { face in
                            Text(face.label).tag(face)
                        }
                    }
                    HStack {
                        Text("Size")
                        Spacer()
                        Text("\(Int(engine.appearance.fontSize)) pt").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: appearanceBinding(\.fontSize), in: 18...40, step: 1) {
                        Text("Lyrics size")
                    } minimumValueLabel: { Text("A").font(.caption) } maximumValueLabel: { Text("A").font(.title2) }
                    Toggle("Show song title", isOn: appearanceBinding(\.showTitle))
                    Toggle("Show next line", isOn: appearanceBinding(\.showNextLine))
                    Toggle("Scroll up line by line", isOn: appearanceBinding(\.animate))
                    Button("Reset lyrics appearance") { engine.updateAppearance(.standard) }
                } header: { Text("CarPlay lyrics appearance") } footer: {
                    Text("Applies to the widget and the card beside the map. Long lines wrap and shrink if space is tight. If syncing goes wrong, stop and start it again on your phone. CarPlay decides the actual animation.")
                }
                Section("Spotify") {
                    LabeledContent("Connection status", value: auth.isAuthorized ? "Connected" : "Not connected")
                    DisclosureGroup("Advanced connection settings") {
                        TextField("Client ID", text: $auth.clientID)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().font(.footnote.monospaced())
                        Text("Public app ID; no Client Secret needed.").font(.caption).foregroundStyle(.secondary)
                    }
                    if auth.isAuthorized {
                        Button(auth.isConnecting ? "Connecting" : "Update Spotify read-only access") { auth.login() }
                            .disabled(auth.isConnecting)
                        Text("Adds permission to read playback state and Connect device info, used to find paused songs. It never plays music by itself. Results may be empty if Spotify has been inactive for a long time.")
                            .font(.caption).foregroundStyle(.secondary)
                        if !auth.errorMessage.isEmpty { Text(auth.errorMessage).font(.caption).foregroundStyle(.red) }
                        Button("Disconnect Spotify", role: .destructive) { confirmDisconnect = true }
                    }
                }
                Section {
                    HStack {
                        Text("Lyrics timing")
                        Spacer()
                        Text("\(engine.timingOffset, specifier: "%+.1f") sec").foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: Binding(get: { engine.timingOffset }, set: { engine.updateOffset($0) }), in: -5...5, step: 0.1)
                    Button("Reset") { engine.updateOffset(0) }
                } header: { Text("Sync") } footer: { Text("Positive values show lyrics earlier, negative values show them later. Use this to correct car audio delay.") }
                Section {
                    Text(drive.status).font(.subheadline)
                    Button("Request Always location access") { drive.requestAlways() }
                } header: { Text("Background sync") } footer: {
                    Text("The location session helps iOS keep updating lyrics after the screen locks. Your location is not saved or uploaded, and the session ends when you stop lyrics. Without access, song changes in the background may be missed.")
                }
                Section("Offline lyrics cache") {
                    LabeledContent("Saved lyrics", value: "\(cachedTrackCount) songs")
                    Text("Full lyrics are saved automatically, up to 30 songs for 30 days. If the internet drops briefly, lyrics continue from the last confirmed position until the song is expected to end.")
                    Text("Pausing, seeking or changing songs while offline may not be detected; lyrics realign with Spotify once you are back online. Updates are not guaranteed if iOS suspends the app.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("CarPlay") {
                    Button("Widget and auto-start setup") { settings = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { guide = true } }
                }
                Section {
                    LabeledContent("Version", value: "1.3.5")
                    Text("Lyrics are looked up on LRCLIB first. For Chinese songs not found there, song details are sent to KuGou and LiriQo. Some songs may have no synced lyrics.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                .onAppear { cachedTrackCount = SharedStore.lyricsCache.entries.count }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } } }
                .confirmationDialog("Disconnect Spotify?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                    Button("Disconnect", role: .destructive) { Task { await auth.logout() } }
                } message: { Text("This stops lyrics and removes the Spotify login token saved on this phone.") }
        }
    }

    private var setupView: some View {
        NavigationStack {
            List {
                Section("1 · Start sync") {
                    Text("Connect Spotify, play a song, then return to Lyrics Drive and tap “Start sync”. Allow Live Activities. To keep syncing in the background, allow location access.")
                }
                Section("2 · Add the CarPlay widget") {
                    Text("iPhone Settings → General → CarPlay → your car → Widgets, then add “Spotify synced lyrics” from Lyrics Drive. CarPlay decides where it appears.")
                }
                Section("3 · Start automatically in the car") {
                    Text("Shortcuts → Automation → CarPlay → Connects → Run Immediately → “Start Spotify lyrics”. Create another for Disconnects → “Stop Spotify lyrics”. Test once in this app first.")
                }
                Section("Optional · Start when Spotify opens") {
                    Text("Create the automation “App → Spotify → Is Opened → Run Immediately → Start Spotify lyrics”. Lyrics also show on the Lock Screen without a car. Do not force-quit Lyrics Drive.")
                }
                Section {
                    Text("While parked, test pausing, changing songs, seeking, locking the screen and reconnecting. Update speed depends on iOS.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("CarPlay setup").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { guide = false } } }
        }
    }

    private var preparationSettings: some View {
        Section {
            Toggle("Prepare paused songs automatically", isOn: Binding(get: { preparation.enabled }, set: { preparation.setEnabled($0) }))
            Text(preparation.backgroundAccessDescription).font(.footnote).foregroundStyle(.secondary)
            Text(preparation.status).font(.subheadline).foregroundStyle(.secondary)
            if let song = preparation.song {
                LabeledContent("Prepared", value: song.playback.title)
                LabeledContent("Prepared at", value: song.preparedAt.formatted(date: .abbreviated, time: .shortened))
            }
        } header: { Text("Automatic car standby") } footer: {
            Text("Reads the paused song and position from Spotify. iOS schedules the checks, so the interval is not fixed. When CarPlay starts lyrics, a record from the last 24 hours can be used once. In Shortcuts, put Play first, then start lyrics. When CarPlay disconnects, put Pause first, then stop lyrics, so the song and last position are saved.")
        }
    }

    private func appearanceBinding<Value>(_ keyPath: WritableKeyPath<LyricsAppearance, Value>) -> Binding<Value> {
        Binding(get: { engine.appearance[keyPath: keyPath] }, set: { value in
            var changed = engine.appearance
            changed[keyPath: keyPath] = value
            engine.updateAppearance(changed)
        })
    }

    private var isSimulatorPreview: Bool {
        #if targetEnvironment(simulator)
        CommandLine.arguments.contains("--ui-preview")
        #else
        false
        #endif
    }

    private func installSimulatorPreviewIfRequested() {
        #if targetEnvironment(simulator)
        guard CommandLine.arguments.contains("--ui-preview") else { return }
        auth.isAuthorized = true
        engine.snapshot = LyricsSnapshot(playback: .init(id: "preview", title: "A Brief Moment", artist: "Lyrics Drive · Preview", album: "Preview",
            duration: 240, progress: 60, isPlaying: true, capturedAt: Date()),
            lines: [.init(time: 0, text: "The melody draws closer"), .init(time: 30, text: "Every line of lyrics\nin step with the music"),
                    .init(time: 180, text: "The next melody is on its way")], message: nil, offset: 0, updatedAt: Date())
        engine.isRunning = true
        engine.status = "Syncing"
        if CommandLine.arguments.contains("--standby-preview"), var playback = engine.snapshot.playback {
            playback.isPlaying = false
            engine.isRunning = false
            preparation.installPreview(.init(playback: playback, lines: engine.snapshot.lines, preparedAt: Date()))
        }
        if CommandLine.arguments.contains("--offline-preview") {
            engine.snapshot.isEstimated = true
            engine.status = "Playback not confirmed · Using saved lyrics from the last position"
        }
        if CommandLine.arguments.contains("--settings-preview") { settings = true }
        #endif
    }
}
