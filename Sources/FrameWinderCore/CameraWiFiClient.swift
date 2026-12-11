import Foundation
import CFrameWinderBridge

/// Swift-Client fuer die Fujifilm WLAN-PTP/IP-Kommunikation auf Basis von libfuji/libpict.
/// Alle Operationen sind synchron/blockierend auf einem dedizierten Hintergrund-Queue nutzbar
/// und laufen identisch auf macOS und iOS.
public final class CameraWiFiClient {
    public typealias LogHandler = (String, String) -> Void
    public typealias ProgressHandler = (_ bytesReceived: Int, _ totalBytes: Int) -> Void

    internal var session: OpaquePointer?
    private let logBox: CameraLogBox

    public init(verbose: Bool = false, onLog: LogHandler? = nil) {
        self.logBox = CameraLogBox(handler: onLog)
        let ctx = Unmanaged.passUnretained(logBox).toOpaque()
        self.session = fw_bridge_create(verbose, fwBridgeSwiftLogCallback, ctx)
    }

    deinit {
        if let session {
            fw_bridge_destroy(session)
        }
    }

    /// Bindet ausgehende Sockets optional an ein festes Interface (z. B. "en0").
    public func setNetworkInterface(_ interfaceName: String?) {
        guard let session else { return }
        if let interfaceName, !interfaceName.isEmpty {
            interfaceName.withCString { fw_bridge_set_interface(session, $0) }
        } else {
            fw_bridge_set_interface(session, nil)
        }
    }

    /// Bricht einen laufenden Download sauber ab.
    public func cancelCurrentOperation() {
        guard let session else { return }
        fw_bridge_request_cancel(session, true)
    }

    /// Verbindet mit der Kamera (Standard: 192.168.0.1:55740) und startet den Galerie-Modus.
    public func connect(
        host: String = "192.168.0.1",
        port: Int32 = 55740,
        mode: CameraTransportMode = .wirelessComm,
        clientName: String = "FrameWinderMac"
    ) throws -> CameraSessionInfo {
        guard let session else {
            throw CameraError.notConnected
        }

        var rawInfo = FWBridgeSessionInfo()
        let bridgeMode: FWBridgeMode = (mode == .xapp)
            ? FW_BRIDGE_MODE_XAPP
            : FW_BRIDGE_MODE_WIRELESS_COMM

        let rc = host.withCString { hostPtr in
            clientName.withCString { namePtr in
                fw_bridge_connect(session, hostPtr, port, bridgeMode, namePtr, &rawInfo)
            }
        }

        guard rc == 0 else {
            throw CameraError.connectionFailed(code: rc, detail: lastErrorDetail(fallbackCode: rc))
        }

        return convertSessionInfo(rawInfo)
    }

    /// Trennt die Verbindung sauber (sendet CloseSession + Fujifilm Goodbye-Paket).
    public func disconnect() {
        guard let session else { return }
        fw_bridge_disconnect(session)
    }

    /// Gibt die Anzahl der erreichbaren Dateien auf der aktiven SD-Karte zurueck.
    public func objectCount() -> Int {
        guard let session else { return 0 }
        return Int(fw_bridge_get_object_count(session))
    }

    /// Liest Metadaten fuer bis zu `limit` Fotos ab `offset` aus.
    public func listPhotos(offset: Int = 0, limit: Int = 20) throws -> [CameraPhotoInfo] {
        guard let session else { throw CameraError.notConnected }
        let total = Int(fw_bridge_get_object_count(session))
        guard total > 0, offset < total else { return [] }

        let end = min(total, offset + max(0, limit))
        var results: [CameraPhotoInfo] = []
        results.reserveCapacity(end - offset)

        for idx in offset..<end {
            let handle = fw_bridge_get_handle_at(session, Int32(idx))
            guard handle > 0 else { continue }

            var rawObj = FWBridgeObjectInfo()
            let rc = fw_bridge_get_object_info(session, UInt32(handle), &rawObj)
            if rc != 0 {
                throw CameraError.protocolError(
                    operation: "GetObjectInfo(handle=\(handle))",
                    code: rc,
                    detail: lastErrorDetail(fallbackCode: rc)
                )
            }
            results.append(convertObjectInfo(rawObj, index: idx))
        }
        return results
    }

    /// Laedt das JPEG-Vorschaubild (Thumbnail) fuer ein Objekt-Handle.
    public func fetchThumbnail(handle: UInt32) throws -> Data {
        guard let session else { throw CameraError.notConnected }

        var ptr: UnsafeMutablePointer<UInt8>?
        var length: UInt32 = 0
        let rc = fw_bridge_get_thumbnail(session, handle, &ptr, &length)
        guard rc == 0, let buffer = ptr, length > 0 else {
            if let ptr { fw_bridge_free_buffer(ptr) }
            throw CameraError.protocolError(
                operation: "GetThumbnail(handle=\(handle))",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }

        let data = Data(bytes: buffer, count: Int(length))
        fw_bridge_free_buffer(buffer)
        return data
    }

    /// Laedt eine Datei (JPEG) in 1-MiB-Chunks direkt in den Zielordner und prueft die JPEG-Marker.
    public func downloadPhoto(
        handle: UInt32,
        toDirectory directoryURL: URL,
        compressForSmartphone: Bool = false,
        onProgress: ProgressHandler? = nil
    ) throws -> CameraDownloadResult {
        guard let session else { throw CameraError.notConnected }
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let tempURL = directoryURL.appendingPathComponent(".fw_tmp_\(handle)_\(UUID().uuidString)")
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        let fileHandle = try FileHandle(forWritingTo: tempURL)

        let writeState = CameraDownloadWriteState(fileHandle: fileHandle, onProgress: onProgress)
        let ctx = Unmanaged.passUnretained(writeState).toOpaque()
        var rawInfo = FWBridgeObjectInfo()

        let start = Date()
        let rc = fw_bridge_download_object(
            session,
            handle,
            compressForSmartphone,
            &rawInfo,
            fwBridgeSwiftChunkCallback,
            ctx
        )
        let duration = Date().timeIntervalSince(start)
        try? fileHandle.close()

        if let writeError = writeState.writeError {
            try? FileManager.default.removeItem(at: tempURL)
            throw writeError
        }

        guard rc == 0 else {
            try? FileManager.default.removeItem(at: tempURL)
            throw CameraError.protocolError(
                operation: "DownloadObject(handle=\(handle))",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }

        let rawFilename = cStringFromTuple(rawInfo.filename)
        let safeFilename = sanitizeFilename(rawFilename.isEmpty ? "FUJI_\(handle).JPG" : rawFilename)
        let finalURL = directoryURL.appendingPathComponent(safeFilename)
        if FileManager.default.fileExists(atPath: finalURL.path) {
            try FileManager.default.removeItem(at: finalURL)
        }
        try FileManager.default.moveItem(at: tempURL, to: finalURL)

        let validHeader = writeState.firstTwoBytes == [0xFF, 0xD8]
        let validFooter = writeState.lastTwoBytes == [0xFF, 0xD9]

        return CameraDownloadResult(
            handle: handle,
            filename: safeFilename,
            bytesWritten: writeState.bytesWritten,
            expectedSize: Int(rawInfo.compressed_size),
            durationSeconds: duration,
            validJPEGHeader: validHeader,
            validJPEGFooter: validFooter,
            outputURL: finalURL
        )
    }

    /// Wechselt auf SD-Kartenslot 1 oder 2 (XApp-Modus).
    public func switchCard(cardID: Int) throws -> CameraSessionInfo {
        guard let session else { throw CameraError.notConnected }
        var rawInfo = FWBridgeSessionInfo()
        let rc = fw_bridge_switch_card(session, Int32(cardID), &rawInfo)
        guard rc == 0 else {
            throw CameraError.protocolError(
                operation: "SwitchCard(\(cardID))",
                code: rc,
                detail: lastErrorDetail(fallbackCode: rc)
            )
        }
        return convertSessionInfo(rawInfo)
    }

    // MARK: - Internal helpers

    internal func lastErrorDetail(fallbackCode: Int32) -> String {
        if let session {
            var buf = [CChar](repeating: 0, count: 256)
            fw_bridge_get_last_error(session, &buf, buf.count)
            let msg = String(cString: buf)
            if !msg.isEmpty {
                return msg
            }
        }
        if let errPtr = fw_bridge_error_string(fallbackCode) {
            return String(cString: errPtr)
        }
        return "Code \(fallbackCode)"
    }

    internal func convertSessionInfo(_ raw: FWBridgeSessionInfo) -> CameraSessionInfo {
        let rawCards = [raw.cards.0, raw.cards.1]
        let cards: [CameraCardInfo] = rawCards.prefix(Int(raw.card_count)).map { c in
            CameraCardInfo(
                id: Int(c.card_id),
                name: cStringFromTuple(c.name),
                objectCount: Int(c.object_count)
            )
        }
        return CameraSessionInfo(
            cameraName: cStringFromTuple(raw.camera_name),
            cameraState: Int(raw.camera_state),
            remoteVersion: Int(raw.remote_version),
            remoteImageViewVersion: Int(raw.remote_image_view_version),
            remoteImageViewExVersion: Int(raw.remote_image_view_ex_version),
            activeCardID: Int(raw.active_card_id),
            totalObjectCount: Int(raw.total_object_count),
            hasExplicitHandleList: raw.has_explicit_handle_list,
            effectiveMode: raw.effective_mode == FW_BRIDGE_MODE_XAPP ? .xapp : .wirelessComm,
            cards: cards
        )
    }

    private func convertObjectInfo(_ raw: FWBridgeObjectInfo, index: Int) -> CameraPhotoInfo {
        CameraPhotoInfo(
            index: index,
            handle: raw.handle,
            storageID: raw.storage_id,
            objectFormat: raw.object_format,
            compressedSize: raw.compressed_size,
            width: raw.image_width,
            height: raw.image_height,
            filename: cStringFromTuple(raw.filename),
            dateCreated: cStringFromTuple(raw.date_created)
        )
    }

    private func sanitizeFilename(_ name: String) -> String {
        let base = URL(fileURLWithPath: name).lastPathComponent
        return base.isEmpty ? "photo.jpg" : base
    }
}

// MARK: - C callback trampolines & boxes

private final class CameraLogBox {
    let handler: CameraWiFiClient.LogHandler?
    init(handler: CameraWiFiClient.LogHandler?) {
        self.handler = handler
    }
}

private final class CameraDownloadWriteState {
    let fileHandle: FileHandle
    let onProgress: CameraWiFiClient.ProgressHandler?
    var bytesWritten: Int = 0
    var firstTwoBytes: [UInt8] = []
    var lastTwoBytes: [UInt8] = []
    var writeError: Error?

    init(fileHandle: FileHandle, onProgress: CameraWiFiClient.ProgressHandler?) {
        self.fileHandle = fileHandle
        self.onProgress = onProgress
    }

    func append(_ bytes: UnsafePointer<UInt8>, length: Int, totalSize: Int) -> Int32 {
        let chunk = Data(bytes: bytes, count: length)
        if firstTwoBytes.count < 2 {
            let needed = 2 - firstTwoBytes.count
            firstTwoBytes.append(contentsOf: chunk.prefix(needed))
        }
        if length >= 2 {
            lastTwoBytes = [bytes[length - 2], bytes[length - 1]]
        } else if length == 1 {
            if let prev = lastTwoBytes.last {
                lastTwoBytes = [prev, bytes[0]]
            } else {
                lastTwoBytes = [bytes[0]]
            }
        }

        do {
            try fileHandle.write(contentsOf: chunk)
            bytesWritten += length
            onProgress?(bytesWritten, totalSize)
            return 0
        } catch {
            writeError = error
            return -1
        }
    }
}

private func fwBridgeSwiftLogCallback(
    userCtx: UnsafeMutableRawPointer?,
    level: FWBridgeLogLevel,
    message: UnsafePointer<CChar>?
) {
    guard let userCtx, let message else { return }
    let box = Unmanaged<CameraLogBox>.fromOpaque(userCtx).takeUnretainedValue()
    let levelText: String
    switch level {
    case FW_LOG_VERBOSE: levelText = "DBG"
    case FW_LOG_INFO: levelText = "INFO"
    case FW_LOG_ERROR: levelText = "ERR"
    default: levelText = "LOG"
    }
    box.handler?(levelText, String(cString: message))
}

private func fwBridgeSwiftChunkCallback(
    userCtx: UnsafeMutableRawPointer?,
    bytes: UnsafePointer<UInt8>?,
    length: UInt32,
    offset: UInt32,
    totalSize: UInt32
) -> Int32 {
    guard let userCtx, let bytes else { return -1 }
    _ = offset
    let state = Unmanaged<CameraDownloadWriteState>.fromOpaque(userCtx).takeUnretainedValue()
    return state.append(bytes, length: Int(length), totalSize: Int(totalSize))
}

private func cStringFromTuple<T>(_ tuple: T) -> String {
    var copy = tuple
    return withUnsafeBytes(of: &copy) { raw -> String in
        let bytes = raw.prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }
}
