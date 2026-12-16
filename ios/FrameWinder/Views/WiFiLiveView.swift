import SwiftUI
import UIKit
import FrameWinderCore

/// Tab 2: WLAN-Live-View, Foto/Video-Aufnahme & Belichtungssteuerung.
/// Bewusst komplett getrennt vom Remote-Tab (Bluetooth), damit immer klar ist,
/// wann Kamera-WLAN nötig ist und wann schnelles Bluetooth reicht.
struct WiFiLiveView: View {
    let store: CameraSessionStore
    let liveView: WiFiLiveViewStore
    let remote: BLERemoteStore
    let isTabActive: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 46
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var isManualFullscreen: Bool = false
    @State private var landscapeMonitorDismissed: Bool = false

    private var isAutoLandscapeMonitor: Bool {
        store.isConnected && verticalSizeClass == .compact && !landscapeMonitorDismissed && !isManualFullscreen
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.isConnected {
                    if isAutoLandscapeMonitor {
                        LiveViewMonitorView(
                            store: store,
                            liveView: liveView,
                            isManualFullscreen: false,
                            onDismiss: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    landscapeMonitorDismissed = true
                                }
                            }
                        )
                    } else {
                        connectedLiveViewBody
                    }
                } else {
                    disconnectedPromptView
                }
            }
            .navigationTitle("Live-View")
            .navigationBarTitleDisplayMode(store.isConnected ? .inline : .large)
            .toolbar(isAutoLandscapeMonitor ? .hidden : .visible, for: .navigationBar)
            .toolbar(isAutoLandscapeMonitor ? .hidden : .visible, for: .tabBar)
            .statusBarHidden(isAutoLandscapeMonitor)
            .toolbar {
                if store.isConnected && !isAutoLandscapeMonitor {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Trennen", role: .destructive) {
                            Task {
                                await liveView.stopLiveView(using: store)
                                store.disconnect()
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Task {
                                if liveView.isStreaming {
                                    await liveView.stopLiveView(using: store)
                                } else {
                                    await liveView.startLiveView(using: store)
                                }
                            }
                        } label: {
                            Image(systemName: liveView.isStreaming ? "pause.circle" : "play.circle")
                        }
                        .accessibilityLabel(liveView.isStreaming ? "Live-View pausieren" : "Live-View starten")
                        .disabled(liveView.isStarting)
                    }
                }
            }
            .task(id: "\(isTabActive)-\(store.isConnected)") {
                if isTabActive && store.isConnected {
                    await liveView.startLiveView(using: store)
                }
            }
            .fullScreenCover(isPresented: $isManualFullscreen) {
                LiveViewMonitorView(
                    store: store,
                    liveView: liveView,
                    isManualFullscreen: true,
                    onDismiss: { isManualFullscreen = false }
                )
            }
            .onChange(of: verticalSizeClass) { _, newClass in
                if newClass != .compact {
                    landscapeMonitorDismissed = false
                }
            }
            .onChange(of: store.isConnected) { _, connected in
                if !connected {
                    isManualFullscreen = false
                    landscapeMonitorDismissed = false
                }
            }
        }
    }

    private func openMonitor() {
        if verticalSizeClass == .compact && landscapeMonitorDismissed {
            withAnimation(.easeInOut(duration: 0.2)) {
                landscapeMonitorDismissed = false
            }
        } else {
            isManualFullscreen = true
        }
    }

    // MARK: - Nicht verbunden (WLAN erforderlich)

    private var disconnectedPromptView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: heroIconSize, weight: .regular))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.primary)
                        .accessibilityHidden(true)

                    Text("Live-View & Belichtung über WLAN")
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)

                    Text("Für das Live-Sucherbild, Video-Aufnahme sowie ISO, Blende, Verschlusszeit und Filmsimulation wird eine aktive WLAN-Verbindung zur Kamera benötigt.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    ConnectionModeBadge(style: .wifiRequired)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)

                // Kontrast-Hinweis zu Bluetooth
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Nur schnell auslösen oder GPS senden?")
                            .font(.subheadline.weight(.semibold))
                        Text("Dafür brauchst du kein WLAN – nutze einfach den Tab „Remote“ rechts. Das spart Akku und klappt sofort.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(
                    Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )

                if store.savedTokenHex.isEmpty {
                    CameraPairingGuideCard(store: store, remote: remote)
                }

                // Direkte WLAN-Verbindungsaktionen
                VStack(alignment: .leading, spacing: 12) {
                    Label(
                        store.savedTokenHex.isEmpty ? "Optional: Direkt per Kamera-WLAN verbinden" : "Kamera-WLAN starten & verbinden",
                        systemImage: "wifi"
                    )
                    .font(.headline)

                    if !store.savedTokenHex.isEmpty {
                        if let status = store.bleStatusMessage {
                            Text(status)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.tint)
                        }

                        let ssidSuffix = store.savedSSID.isEmpty ? "" : " (\(store.savedSSID))"
                        Button {
                            Task { await store.wakeWiFiOverBLE(activeBLERemote: remote) }
                        } label: {
                            HStack(spacing: 8) {
                                if store.isBusyBLE { ProgressView().tint(.white) }
                                Text(remote.isConnected
                                     ? "1. WLAN direkt per BLE starten\(ssidSuffix)"
                                     : "1. WLAN per BLE wecken\(ssidSuffix)")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(store.isBusyBLE)
                    }

                    Button {
                        Task { await store.connectWiFi(activeBLERemote: remote) }
                    } label: {
                        HStack(spacing: 8) {
                            if store.isConnectingWiFi { ProgressView() }
                            Text(store.isConnectingWiFi
                                 ? "Verbinde mit Kamera…"
                                 : (store.savedTokenHex.isEmpty ? "Mit Kamera-WLAN verbinden" : "2. Mit Kamera-WLAN verbinden"))
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(store.isConnectingWiFi)

                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("iOS-WLAN-Einstellungen öffnen", systemImage: "gear")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(
                    Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )

                if let err = store.errorMessage {
                    errorBanner(err)
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    // MARK: - Verbunden (Live-View & Steuerung)

    private var connectedLiveViewBody: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    ConnectionModeBadge(
                        style: .wifiActive(label: liveView.isStreaming ? "WLAN · Live-View aktiv" : "WLAN · Verbunden")
                    )
                    Spacer()
                    if let shots = liveView.status?.shotsRemaining, shots > 0 {
                        Label("\(shots)", systemImage: "photo.stack")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(shots) verbleibende Aufnahmen")
                    }
                }

                viewfinderCanvas
                telemetryHUD
                captureButtonsRow

                if let note = liveView.statusNote {
                    Text(note)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let err = liveView.errorMessage {
                    errorBanner(err)
                }

                LiveViewExposureCard(store: store, liveView: liveView)
                LiveViewLookCard(store: store, liveView: liveView)
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var viewfinderCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black)

            if let img = liveView.liveImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        GeometryReader { geo in
                            ZStack {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .gesture(
                                        SpatialTapGesture()
                                            .onEnded { value in
                                                let w = max(geo.size.width, 1)
                                                let h = max(geo.size.height, 1)
                                                let norm = CGPoint(
                                                    x: min(max(value.location.x / w, 0), 1),
                                                    y: min(max(value.location.y / h, 0), 1)
                                                )
                                                Task { await liveView.triggerAutofocus(normalizedPoint: norm, using: store) }
                                            }
                                    )

                                if let pt = liveView.focusReticlePoint {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(liveView.isFocusLocked ? Color.green : Color.white, lineWidth: 2)
                                        .frame(width: 44, height: 44)
                                        .position(x: pt.x * geo.size.width, y: pt.y * geo.size.height)
                                        .allowsHitTesting(false)
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 10) {
                    if liveView.isStarting || liveView.isStreaming {
                        ProgressView().tint(.white)
                        Text(liveView.isStarting ? "Starte Live-View…" : "Warte auf Sucherbild…")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.8))
                    } else {
                        Image(systemName: "video.slash")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.7))
                            .accessibilityHidden(true)
                        Button("Live-View starten") {
                            Task { await liveView.startLiveView(using: store) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(24)
            }

            // Overlay oben links/rechts & Vollbild-Button unten rechts
            VStack {
                HStack(spacing: 6) {
                    if liveView.isRecordingMovie {
                        HStack(spacing: 5) {
                            Circle().fill(.red).frame(width: 8, height: 8)
                            Text("REC")
                                .font(.caption2.bold().monospaced())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.65), in: Capsule())
                        .accessibilityLabel("Videoaufnahme aktiv")
                    }
                    if liveView.isFocusLocked {
                        Text("AF")
                            .font(.caption2.bold().monospaced())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.green.opacity(0.85), in: Capsule())
                            .accessibilityLabel("Autofokus scharfgestellt")
                    }
                    Spacer()
                    if liveView.fps > 0.5 {
                        Text(String(format: "%.0f fps", liveView.fps))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.55), in: Capsule())
                    }
                }
                Spacer()
                HStack {
                    Spacer()
                    Button(action: openMonitor) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.6), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Vollbild-Monitor öffnen")
                }
            }
            .padding(6)
        }
        .frame(maxWidth: .infinity, maxHeight: verticalSizeClass == .compact ? 220 : nil)
        .aspectRatio(3.0 / 2.0, contentMode: .fit)
    }

    private var telemetryHUD: some View {
        HStack(spacing: 8) {
            hudPill(title: "Blende", value: liveView.status?.formattedFNumber ?? "–")
            hudPill(title: "Zeit", value: liveView.status?.formattedShutterSpeed ?? "–")
            hudPill(title: "ISO", value: liveView.status?.formattedISO ?? "–")
            hudPill(title: "EV", value: liveView.status?.formattedExposureBias ?? "–")
        }
    }

    private func hudPill(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.bold().monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }

    private var captureButtonsRow: some View {
        VStack(spacing: 10) {
            if liveView.isVideoButtonVisible {
                Picker(
                    "Aufnahmemodus",
                    selection: Binding(
                        get: { liveView.captureMode },
                        set: { liveView.captureMode = $0 }
                    )
                ) {
                    ForEach(LiveViewCaptureMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(liveView.isRecordingMovie || liveView.isCapturing)
            }

            HStack(spacing: 12) {
                if liveView.isFocusLocked {
                    afControlButton
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    afControlButton
                        .buttonStyle(.bordered)
                        .fixedSize(horizontal: true, vertical: false)
                }

                if liveView.captureMode == .movie && liveView.isVideoButtonVisible {
                    if liveView.isRecordingMovie {
                        Button(role: .destructive) {
                            Task { await liveView.toggleMovieRecording(using: store) }
                        } label: {
                            Label("Aufnahme stoppen", systemImage: "stop.circle.fill")
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.large)
                        .disabled(!liveView.isStreaming || liveView.isCapturing)
                    } else {
                        Button {
                            Task { await liveView.toggleMovieRecording(using: store) }
                        } label: {
                            Label("Video starten", systemImage: "record.circle")
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.large)
                        .disabled(!liveView.isStreaming || liveView.isCapturing)
                    }
                } else {
                    Button {
                        Task { await liveView.capturePhoto(using: store) }
                    } label: {
                        HStack(spacing: 8) {
                            if liveView.isCapturing {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "camera.circle.fill").font(.title3)
                            }
                            Text("Foto auslösen")
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!liveView.isStreaming || liveView.isCapturing || liveView.isRecordingMovie)
                    .sensoryFeedback(.impact(flexibility: .solid), trigger: liveView.isCapturing)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: liveView.isVideoButtonVisible)
    }

    private var afControlButton: some View {
        Button {
            Task { await liveView.toggleAutofocus(using: store) }
        } label: {
            HStack(spacing: 4) {
                if liveView.isFocusing {
                    ProgressView()
                        .tint(liveView.isFocusLocked ? .white : .primary)
                } else {
                    Text("AF")
                        .fontWeight(.bold)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 44)
        }
        .controlSize(.large)
        .disabled(!liveView.isStreaming || liveView.isFocusing || liveView.isCapturing)
        .sensoryFeedback(.selection, trigger: liveView.isFocusLocked)
        .accessibilityLabel(liveView.isFocusLocked ? "Autofokus entsperren" : "Autofokus scharfstellen")
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding()
        .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
