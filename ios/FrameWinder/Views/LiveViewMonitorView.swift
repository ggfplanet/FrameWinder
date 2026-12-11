import SwiftUI
import UIKit
import FrameWinderCore

/// Vollbild- & Querformat-Kamera-Monitor für den WLAN-Live-View.
/// Zeigt das Sucherbild maximal groß auf schwarzem Hintergrund und legt Bedienelemente
/// je nach Ausrichtung ergonomisch als Kamera-Leiste rechts (Landscape) oder unten (Portrait) darüber.
struct LiveViewMonitorView: View {
    let store: CameraSessionStore
    let liveView: WiFiLiveViewStore
    let isManualFullscreen: Bool
    let onDismiss: () -> Void

    @State private var showHUD: Bool = true
    @State private var showControlsSheet: Bool = false

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                Color.black.ignoresSafeArea()

                viewfinderLayer

                if liveView.isRecordingMovie && !showHUD {
                    VStack {
                        HStack {
                            recBadge
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }

                if showHUD {
                    Group {
                        if isLandscape {
                            landscapeHUD
                        } else {
                            portraitHUD
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showControlsSheet) {
            controlsSheet
        }
    }

    // MARK: - Sucherbild

    private var viewfinderLayer: some View {
        ZStack {
            if let img = liveView.liveImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    if liveView.isStarting || liveView.isStreaming {
                        ProgressView().tint(.white)
                        Text(liveView.isStarting ? "Starte Live-View…" : "Warte auf Sucherbild…")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.8))
                    } else {
                        Image(systemName: "video.slash")
                            .font(.largeTitle)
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                showHUD.toggle()
            }
        }
    }

    // MARK: - Landscape-Monitor HUD (Kamera-Leiste rechts)

    private var landscapeHUD: some View {
        ZStack {
            VStack {
                HStack(spacing: 10) {
                    dismissButton
                    if liveView.isRecordingMovie {
                        recBadge
                    }
                    if liveView.fps > 0.5 {
                        fpsBadge
                    }
                    Spacer()
                }
                Spacer()
                VStack(spacing: 8) {
                    statusToast
                    telemetryCapsule
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            HStack {
                Spacer()
                VStack(spacing: 14) {
                    playPauseButton
                    shutterButton(size: 64)
                    videoRecordButton
                    controlsButton
                }
                .padding(.trailing, 12)
            }
        }
    }

    // MARK: - Portrait-Vollbild HUD (Steuerung unten)

    private var portraitHUD: some View {
        VStack {
            HStack(spacing: 10) {
                dismissButton
                Spacer()
                if liveView.isRecordingMovie {
                    recBadge
                }
                if liveView.fps > 0.5 {
                    fpsBadge
                }
                playPauseButton
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            VStack(spacing: 12) {
                statusToast
                telemetryCapsule

                HStack {
                    controlsButton
                    Spacer()
                    shutterButton(size: 68)
                    Spacer()
                    videoRecordButton
                }
                .padding(.horizontal, 12)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .padding(.top, 24)
            .background(
                LinearGradient(
                    colors: [.clear, .black.opacity(0.75)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
            )
        }
    }

    // MARK: - HUD-Elemente

    private var dismissButton: some View {
        Button(action: onDismiss) {
            Image(systemName: isManualFullscreen ? "xmark" : "arrow.down.right.and.arrow.up.left")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .environment(\.colorScheme, .dark)
        }
        .accessibilityLabel(isManualFullscreen ? "Vollbild-Monitor schließen" : "Querformat-Monitor minimieren")
    }

    private var playPauseButton: some View {
        Button {
            Task {
                if liveView.isStreaming {
                    await liveView.stopLiveView(using: store)
                } else {
                    await liveView.startLiveView(using: store)
                }
            }
        } label: {
            Image(systemName: liveView.isStreaming ? "pause.fill" : "play.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .environment(\.colorScheme, .dark)
        }
        .accessibilityLabel(liveView.isStreaming ? "Live-View pausieren" : "Live-View starten")
        .disabled(liveView.isStarting)
    }

    private func shutterButton(size: CGFloat) -> some View {
        let isDisabled = !liveView.isStreaming || liveView.isCapturing || liveView.isRecordingMovie
        return Button {
            Task { await liveView.capturePhoto(using: store) }
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(.white.opacity(isDisabled ? 0.35 : 0.9), lineWidth: 3)
                    .frame(width: size, height: size)

                Circle()
                    .fill(.white.opacity(isDisabled ? 0.45 : 1.0))
                    .frame(width: size - 10, height: size - 10)

                if liveView.isCapturing {
                    ProgressView()
                        .tint(.black)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .disabled(isDisabled)
        .sensoryFeedback(.impact(flexibility: .solid), trigger: liveView.isCapturing)
        .accessibilityLabel("Foto auslösen")
    }

    private var videoRecordButton: some View {
        let isDisabled = !liveView.isStreaming || liveView.isCapturing
        return Button {
            Task { await liveView.toggleMovieRecording(using: store) }
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                    .frame(width: 48, height: 48)

                if liveView.isRecordingMovie {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(.red)
                        .frame(width: 18, height: 18)
                } else {
                    Circle()
                        .fill(.red.opacity(isDisabled ? 0.4 : 1.0))
                        .frame(width: 20, height: 20)
                }
            }
        }
        .disabled(isDisabled)
        .accessibilityLabel(liveView.isRecordingMovie ? "Videoaufnahme stoppen" : "Videoaufnahme starten")
    }

    private var controlsButton: some View {
        Button {
            showControlsSheet = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .environment(\.colorScheme, .dark)
        }
        .accessibilityLabel("Belichtung und Filmsimulation anpassen")
    }

    private var recBadge: some View {
        HStack(spacing: 5) {
            Circle().fill(.red).frame(width: 8, height: 8)
            Text("REC")
                .font(.caption2.bold().monospaced())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.black.opacity(0.65), in: Capsule())
        .accessibilityLabel("Videoaufnahme aktiv")
    }

    private var fpsBadge: some View {
        Text(String(format: "%.0f fps", liveView.fps))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.black.opacity(0.55), in: Capsule())
    }

    private var telemetryCapsule: some View {
        HStack(spacing: 12) {
            telemetryItem(title: "Blende", value: liveView.status?.formattedFNumber ?? "–")
            telemetryDivider
            telemetryItem(title: "Zeit", value: liveView.status?.formattedShutterSpeed ?? "–")
            telemetryDivider
            telemetryItem(title: "ISO", value: liveView.status?.formattedISO ?? "–")
            telemetryDivider
            telemetryItem(title: "EV", value: liveView.status?.formattedExposureBias ?? "–")

            if let shots = liveView.status?.shotsRemaining, shots > 0 {
                telemetryDivider
                Label("\(shots)", systemImage: "photo.stack")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .accessibilityLabel("\(shots) verbleibende Aufnahmen")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.black.opacity(0.62), in: Capsule())
    }

    private func telemetryItem(title: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.65))
            Text(value)
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var telemetryDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.2))
            .frame(width: 1, height: 14)
    }

    @ViewBuilder
    private var statusToast: some View {
        if let err = liveView.errorMessage {
            Label(err, systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
                .lineLimit(2)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.black.opacity(0.75), in: Capsule())
        } else if let note = liveView.statusNote {
            Text(note)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.black.opacity(0.65), in: Capsule())
        }
    }

    // MARK: - Sheet für Belichtung & Look

    private var controlsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let err = liveView.errorMessage {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .accessibilityHidden(true)
                            Text(err)
                                .font(.footnote)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding()
                        .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    LiveViewExposureCard(store: store, liveView: liveView)
                    LiveViewLookCard(store: store, liveView: liveView)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Belichtung & Look")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        showControlsSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Wiederverwendbare Belichtungs- & Look-Karten

struct LiveViewExposureCard: View {
    let store: CameraSessionStore
    let liveView: WiFiLiveViewStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Belichtung steuern", systemImage: "dial.medium")
                .font(.headline)

            stepControlRow(
                label: "Blende",
                value: liveView.status?.formattedFNumber ?? "–",
                kind: .fNumber
            )
            Divider()
            stepControlRow(
                label: "Verschlusszeit",
                value: liveView.status?.formattedShutterSpeed ?? "–",
                kind: .shutterSpeed
            )
            Divider()
            stepControlRow(
                label: "Belichtung (EV)",
                value: liveView.status?.formattedExposureBias ?? "–",
                kind: .exposureBias
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    private func stepControlRow(label: String, value: String, kind: CameraStepControlKind) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.subheadline)
            Spacer()
            Button {
                Task { await liveView.step(kind, up: false, using: store) }
            } label: {
                Image(systemName: "minus")
                    .frame(minWidth: 36, minHeight: 28)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("\(label) verringern")
            .disabled(!liveView.isStreaming || liveView.isUpdatingSetting)

            Text(value)
                .font(.subheadline.bold().monospacedDigit())
                .frame(minWidth: 68, alignment: .center)

            Button {
                Task { await liveView.step(kind, up: true, using: store) }
            } label: {
                Image(systemName: "plus")
                    .frame(minWidth: 36, minHeight: 28)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("\(label) erhöhen")
            .disabled(!liveView.isStreaming || liveView.isUpdatingSetting)
        }
    }
}

struct LiveViewLookCard: View {
    let store: CameraSessionStore
    let liveView: WiFiLiveViewStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("ISO & Filmsimulation", systemImage: "film.stack")
                .font(.headline)

            HStack {
                Text("ISO")
                    .font(.subheadline)
                Spacer()
                if liveView.isoOptions.isEmpty {
                    Text(liveView.status?.formattedISO ?? "–")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Menu {
                        ForEach(liveView.isoOptions) { opt in
                            Button(opt.label) {
                                Task { await liveView.selectISO(opt.rawValue, using: store) }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(liveView.status?.formattedISO ?? "Wählen")
                                .fontWeight(.medium)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(!liveView.isStreaming || liveView.isUpdatingSetting)
                }
            }

            Divider()

            HStack {
                Text("Filmsimulation")
                    .font(.subheadline)
                Spacer()
                if liveView.filmSimOptions.isEmpty {
                    Text(liveView.status?.formattedFilmSimulation ?? "–")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Menu {
                        ForEach(liveView.filmSimOptions) { opt in
                            Button(opt.label) {
                                Task { await liveView.selectFilmSimulation(opt.rawValue, using: store) }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(liveView.status?.formattedFilmSimulation ?? "Wählen")
                                .fontWeight(.medium)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(!liveView.isStreaming || liveView.isUpdatingSetting)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }
}
