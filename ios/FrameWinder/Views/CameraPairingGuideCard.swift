import SwiftUI

/// Nummerierte Schritt-für-Schritt-Anleitung für die erstmalige Bluetooth-Kopplung
/// an kompatiblen Fujifilm-Kameras. Kann eigenständig oder in einem DisclosureGroup genutzt werden.
struct CameraPairingStepsList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            stepRow(
                number: 1,
                title: "Kamera-Menü öffnen",
                detail: "Drücke an deiner Fujifilm-Kamera MENU/OK und wähle das Schraubenschlüssel-Symbol (Einrichtung / Set Up)."
            )
            stepRow(
                number: 2,
                title: "Bluetooth einschalten",
                detail: "Gehe zu Verbindungseinstellung → Bluetooth/Smartphone und aktiviere Bluetooth EIN (ON)."
            )
            stepRow(
                number: 3,
                title: "Kopplungsmodus starten",
                detail: "Wähle Kopplungsregistrierung (Pairing Registration), sodass die Kamera auf das Koppeln wartet."
            )
            stepRow(
                number: 4,
                title: "Koppeln & bestätigen",
                detail: "Tippe unten auf „Jetzt mit Kamera koppeln“ und bestätige die Meldung auf der Kamera. Verlasse danach das Kamera-Menü in die normale Aufnahmeansicht."
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stepRow(number: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Schritt \(number): \(title). \(detail)")
    }
}

/// Prominente Einstiegskarte für noch nicht gekoppelte Kameras:
/// Zeigt die Schritt-für-Schritt-Anleitung sowie den direkt sichtbaren Haupt-Button zum Koppeln.
struct CameraPairingGuideCard: View {
    let store: CameraSessionStore
    let remote: BLERemoteStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Label("Kamera erstmalig koppeln", systemImage: "dot.radiowaves.left.and.right")
                    .font(.headline)

                Spacer()

                Text("Einmalig")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.tint.opacity(0.14), in: Capsule())
            }

            CameraPairingStepsList()

            if let status = store.bleStatusMessage {
                Text(status)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.tint)
            }

            Button {
                Task { await store.pairOverBLE(activeBLERemote: remote) }
            } label: {
                HStack(spacing: 8) {
                    if store.isBusyBLE {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "link.badge.plus")
                    }
                    Text(store.isBusyBLE ? "Suche Kamera im Kopplungsmodus…" : "Jetzt mit Kamera koppeln")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(store.isBusyBLE)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.tint.opacity(0.28), lineWidth: 1)
        )
    }
}
