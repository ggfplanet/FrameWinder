import SwiftUI
import FrameWinderCore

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
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer()
            Button {
                Task { await liveView.step(kind, up: false, using: store) }
            } label: {
                Image(systemName: "minus")
                    .frame(minWidth: 28, minHeight: 24)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("\(label) verringern")
            .disabled(!liveView.isStreaming || liveView.isUpdatingSetting)

            Text(value)
                .font(.subheadline.bold().monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(minWidth: 62, alignment: .center)

            Button {
                Task { await liveView.step(kind, up: true, using: store) }
            } label: {
                Image(systemName: "plus")
                    .frame(minWidth: 28, minHeight: 24)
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
