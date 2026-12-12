import Foundation
import CFrameWinderBridge

/// WLAN-Live-View, Kamera-Steuerung und XApp-Galeriefilter als Erweiterung von `CameraWiFiClient`.
public extension CameraWiFiClient {
    /// Wechselt die laufende WLAN-Session in den Live-View-Modus (oeffnet Event- & Video-Port 55741/55742).
    func enterLiveView() throws {
        guard let session else { throw CameraError.notConnected }
        let rc = fw_bridge_enter_liveview(session)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "EnterLiveView",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Beendet Live-View und kehrt sauber in den Galerie-Modus zurueck, ohne das Kamera-WLAN zu trennen.
    func exitLiveView() throws -> CameraSessionInfo {
        guard let session else { throw CameraError.notConnected }
        var rawInfo = FWBridgeSessionInfo()
        let rc = fw_bridge_exit_liveview(session, &rawInfo)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "ExitLiveView",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
        return convertSessionInfo(rawInfo)
    }

    /// Liest den naechsten MJPEG-Live-View-Frame von Port 55742.
    /// Gibt `nil` zurueck, wenn aktuell noch kein neuer Frame bereitliegt.
    func readLiveViewFrame() throws -> Data? {
        guard let session else { throw CameraError.notConnected }
        var ptr: UnsafeMutablePointer<UInt8>?
        var length: UInt32 = 0
        let rc = fw_bridge_read_liveview_frame(session, &ptr, &length)
        guard rc == 0 else {
            if let ptr { fw_bridge_free_buffer(ptr) }
            throw CameraError.protocolError(
                operation: "ReadLiveViewFrame",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
        guard let buffer = ptr, length > 0 else {
            return nil
        }
        let data = Data(bytes: buffer, count: Int(length))
        fw_bridge_free_buffer(buffer)
        return data
    }

    /// Fragt aktuelle Belichtungs- und Statuswerte (ISO, Blende, Zeit, Filmsimulation, Restfotos) ab.
    func fetchLiveViewStatus() throws -> CameraLiveViewStatus {
        guard let session else { throw CameraError.notConnected }
        var raw = FWBridgeLiveViewStatus()
        let rc = fw_bridge_get_liveview_status(session, &raw)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "GetLiveViewStatus",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
        return CameraLiveViewStatus(
            isoRaw: raw.iso,
            fNumberRaw: raw.fnumber,
            shutterSpeedRaw: raw.shutter_speed,
            filmSimulationRaw: raw.film_simulation,
            exposureBiasMillistops: raw.has_exposure_bias ? raw.exposure_bias : nil,
            whiteBalanceRaw: raw.white_balance,
            batteryLevel: raw.battery_level,
            shotsRemaining: raw.shots_remaining,
            movieRemainingSeconds: raw.movie_remaining_sec,
            isLiveViewActive: raw.liveview_active,
            isFocusLocked: raw.focus_locked,
            focusPointRaw: raw.focus_point_raw,
            isMovieAvailable: raw.has_movie_available ? raw.movie_available : nil
        )
    }

    /// Loest ein Foto ueber WLAN aus (`PTP_OC_InitiateCapture`).
    func capturePhoto() throws {
        guard let session else { throw CameraError.notConnected }
        let rc = fw_bridge_capture_photo(session)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "CapturePhoto",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Loest Autofokus / S1-Sperre (`0x9026`) am aktuellen Messfeld (`0, 0`) oder per Touch-AF aus.
    func triggerAutofocus(gridX: UInt8 = 0, gridY: UInt8 = 0) throws {
        guard let session else { throw CameraError.notConnected }
        let rc = fw_bridge_autofocus(session, gridX, gridY)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "Autofocus",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Hebt die S1-Fokus- und Belichtungssperre (`0x9027`) wieder auf.
    func unlockAutofocus() throws {
        guard let session else { throw CameraError.notConnected }
        let rc = fw_bridge_unlock_focus(session)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "UnlockAutofocus",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Startet oder stoppt eine Video-Aufnahme ueber WLAN (`0x9020` / `0x9021`).
    func setMovieRecording(_ start: Bool) throws {
        guard let session else { throw CameraError.notConnected }
        let rc = fw_bridge_set_movie_recording(session, start)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: start ? "StartMovie" : "StopMovie",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Verstellt Verschlusszeit, Blende oder Belichtungskorrektur um einen Schritt nach oben/unten.
    func stepControl(_ kind: CameraStepControlKind, up: Bool) throws {
        guard let session else { throw CameraError.notConnected }
        let rawKind: FWBridgeStepKind
        switch kind {
        case .shutterSpeed: rawKind = FW_BRIDGE_STEP_SHUTTER
        case .fNumber: rawKind = FW_BRIDGE_STEP_FNUMBER
        case .exposureBias: rawKind = FW_BRIDGE_STEP_EXPOSURE_BIAS
        }
        let rc = fw_bridge_step_control(session, rawKind, up)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "StepControl(\(kind))",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Liest die von der Kamera gemeldeten ISO-Optionen aus `GetPropertyDescriptors` (`0xD02A`).
    func supportedISOOptions() -> [CameraPropOption] {
        readPropOptions(propCode: 0xD02A).map { raw in
            CameraPropOption(rawValue: raw, label: CameraLiveViewStatus.formatISO(raw))
        }
    }

    /// Liest die von der Kamera gemeldeten Filmsimulationen aus `GetPropertyDescriptors` (`0xD001`).
    func supportedFilmSimulationOptions() -> [CameraPropOption] {
        readPropOptions(propCode: 0xD001).map { raw in
            CameraPropOption(rawValue: raw, label: CameraLiveViewStatus.formatFilmSimulation(raw))
        }
    }

    /// Setzt den ISO-Wert ueber PTP Property `0xD02A`.
    func setISO(_ rawValue: UInt32) throws {
        guard let session else { throw CameraError.notConnected }
        let rc = fw_bridge_set_prop_u32(session, 0xD02A, rawValue)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "SetISO",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Setzt die Filmsimulation ueber PTP Property `0xD001`.
    func setFilmSimulation(_ rawValue: UInt16) throws {
        guard let session else { throw CameraError.notConnected }
        let rc = fw_bridge_set_prop_u16(session, 0xD001, rawValue)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "SetFilmSimulation",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
    }

    /// Wendet einen kameraseitigen Sternbewertungs-Filter (XApp `0xD603` -> `0xD621`) an.
    func applyCameraStarFilter(_ filter: CameraStarRatingFilter) throws -> CameraSessionInfo {
        guard let session else { throw CameraError.notConnected }
        var rawInfo = FWBridgeSessionInfo()
        let rc = fw_bridge_apply_star_filter(session, filter.rawValue, &rawInfo)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "ApplyStarFilter(\(filter.label))",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
        return convertSessionInfo(rawInfo)
    }

    private func readPropOptions(propCode: UInt16) -> [UInt32] {
        guard let session else { return [] }
        var buffer = [UInt32](repeating: 0, count: 128)
        var count: UInt32 = 0
        let rc = fw_bridge_get_prop_options(session, propCode, &buffer, UInt32(buffer.count), &count)
        guard rc == 0, count > 0 else { return [] }
        return Array(buffer.prefix(Int(count)))
    }
}
