import Foundation
import Network
import CoreGraphics

final class PenPadServer {
    let httpPort: UInt16
    let wsPort: UInt16
    let injector: InputInjector

    var onClientCountChanged: ((Int) -> Void)?
    var onServerError: ((String) -> Void)?
    var onRequestFullScreenRegion: (() -> Void)?

    private let netQueue = DispatchQueue(label: "com.sara.penpad.net", qos: .userInteractive)
    private let recognizer = HandwritingRecognizer()
    private var httpListener: NWListener?
    private var wsListener: NWListener?
    private var wsClients: [ObjectIdentifier: NWConnection] = [:]
    private var cursorTimer: DispatchSourceTimer?
    private var lastBroadcastCursor: CursorSnapshot?

    private let webRootURL: URL
    private var currentConfigRect: CGRect

    init(
        httpPort: UInt16 = 8765,
        wsPort: UInt16 = 8766,
        injector: InputInjector,
        initialRegion: CGRect
    ) {
        self.httpPort = httpPort
        self.wsPort = wsPort
        self.injector = injector
        self.currentConfigRect = initialRegion
        self.webRootURL = Self.resolveWebRoot()
    }

    private static func resolveWebRoot() -> URL {
        // Optional developer override for live web tuning on installed /Applications/PenPad.app
        if let envDir = ProcessInfo.processInfo.environment["PENPAD_WEB_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envDir.isEmpty {
            let envURL = URL(fileURLWithPath: envDir, isDirectory: true)
            if FileManager.default.fileExists(atPath: envURL.appendingPathComponent("index.html").path) {
                return envURL
            }
        }
        // Prefer sibling Web/ folder so live edits to Web/index.html take effect on refresh
        // without rebuilding/re-signing PenPad.app (preserving macOS Accessibility trust).
        let execRelative = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("Web", isDirectory: true)
        if FileManager.default.fileExists(atPath: execRelative.appendingPathComponent("index.html").path) {
            return execRelative
        }
        if let resURL = Bundle.main.resourceURL {
            let bundled = resURL.appendingPathComponent("Web", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("index.html").path) {
                return bundled
            }
        }
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Web", isDirectory: true)
        return cwdURL
    }

    func start() {
        netQueue.async { [weak self] in
            self?.startHTTPListener()
            self?.startWSListener()
        }
    }

    func stop() {
        netQueue.async { [weak self] in
            guard let self = self else { return }
            self.httpListener?.cancel()
            self.httpListener = nil
            self.wsListener?.cancel()
            self.wsListener = nil
            for conn in self.wsClients.values {
                conn.cancel()
            }
            self.wsClients.removeAll()
            self.stopCursorTimer()
            self.notifyClientCount()
        }
    }

    func broadcastRegion(cgRect: CGRect) {
        netQueue.async { [weak self] in
            guard let self = self else { return }
            self.currentConfigRect = cgRect
            let payload = self.makeConfigJSON(for: cgRect)
            for conn in self.wsClients.values {
                self.sendText(payload, over: conn)
            }
            self.sendCursorBroadcast(force: true)
        }
    }

    func broadcastCursorNow(force: Bool = false) {
        netQueue.async { [weak self] in
            self?.sendCursorBroadcast(force: force)
        }
    }

    func broadcastFocusStatus() {
        netQueue.async { [weak self] in
            guard let self = self, !self.wsClients.isEmpty else { return }
            let status = InputInjector.focusedFieldStatus()
            let obj: [String: Any] = ["type": "focus", "editable": status.editable, "app": status.app]
            guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
                  let str = String(data: data, encoding: .utf8) else { return }
            for conn in self.wsClients.values {
                self.sendText(str, over: conn)
            }
        }
    }

    private func makeConfigJSON(for rect: CGRect) -> String {
        let w = max(Int(rect.width.rounded()), 1)
        let h = max(Int(rect.height.rounded()), 1)
        return "{\"type\":\"config\",\"w\":\(w),\"h\":\(h),\"wsPort\":\(wsPort)}"
    }

    private func makeCursorJSON(_ snap: CursorSnapshot) -> String {
        return String(
            format: "{\"type\":\"cursor\",\"nx\":%.4f,\"ny\":%.4f,\"x\":%.0f,\"y\":%.0f,\"inRegion\":%@}",
            locale: Locale(identifier: "en_US_POSIX"),
            snap.nx,
            snap.ny,
            snap.x,
            snap.y,
            snap.inRegion ? "true" : "false"
        )
    }

    private func startCursorTimerIfNeeded() {
        guard cursorTimer == nil, !wsClients.isEmpty else { return }
        let timer = DispatchSource.makeTimerSource(queue: netQueue)
        timer.schedule(deadline: .now() + .milliseconds(40), repeating: .milliseconds(40), leeway: .milliseconds(10))
        timer.setEventHandler { [weak self] in
            self?.sendCursorBroadcast(force: false)
        }
        cursorTimer = timer
        timer.resume()
    }

    private func stopCursorTimer() {
        cursorTimer?.cancel()
        cursorTimer = nil
        lastBroadcastCursor = nil
    }

    private func sendCursorBroadcast(force: Bool) {
        guard !wsClients.isEmpty else { return }
        let snap = injector.cursorSnapshot()
        if !force, let prev = lastBroadcastCursor {
            let moved = hypot(snap.x - prev.x, snap.y - prev.y)
            if moved < 0.5 && snap.inRegion == prev.inRegion {
                return
            }
        }
        lastBroadcastCursor = snap
        let payload = makeCursorJSON(snap)
        for conn in wsClients.values {
            sendText(payload, over: conn)
        }
    }

    // MARK: - HTTP Server

    private func bonjourServiceName() -> String {
        if let host = NetworkUtils.localBonjourHost()?.replacingOccurrences(of: ".local", with: ""), !host.isEmpty {
            return "PenPad (\(host))"
        }
        return "PenPad"
    }

    private func startHTTPListener() {
        guard let port = NWEndpoint.Port(rawValue: httpPort) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.includePeerToPeer = true

        do {
            let listener = try NWListener(using: params, on: port)
            listener.service = NWListener.Service(name: bonjourServiceName(), type: "_http._tcp")
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    self?.reportError("HTTP server error: \(error.localizedDescription)")
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleHTTPConnection(conn)
            }
            listener.start(queue: netQueue)
            self.httpListener = listener
        } catch {
            reportError("Failed to start HTTP listener on \(httpPort): \(error.localizedDescription)")
        }
    }

    private func handleHTTPConnection(_ conn: NWConnection) {
        conn.start(queue: netQueue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, error in
            guard let self = self else {
                conn.cancel()
                return
            }
            guard error == nil, let data = data, let request = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let firstLine = request.split(separator: "\r\n", maxSplits: 1).first
                ?? request.split(separator: "\n", maxSplits: 1).first
                ?? ""
            let parts = firstLine.split(separator: " ")
            let method = parts.count > 0 ? String(parts[0]).uppercased() : "GET"
            let rawPath = parts.count > 1 ? String(parts[1]) : "/"
            let pathAndQuery = rawPath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            let path = pathAndQuery.first.map(String.init) ?? "/"
            let query = pathAndQuery.count > 1 ? String(pathAndQuery[1]) : ""

            let responseData = self.buildHTTPResponse(method: method, path: path, query: query)
            conn.send(content: responseData, completion: .contentProcessed { _ in
                conn.cancel()
            })
        }
    }

    private func buildHTTPResponse(method: String, path: String, query: String) -> Data {
        let isHead = (method == "HEAD")

        switch path {
        case "/", "/index.html":
            let fileURL = webRootURL.appendingPathComponent("index.html")
            if let body = try? Data(contentsOf: fileURL) {
                return httpResponse(
                    status: "200 OK",
                    contentType: "text/html; charset=utf-8",
                    cacheControl: "no-store",
                    body: body,
                    headOnly: isHead
                )
            }
            let missing = Data("PenPad Web/index.html not found at \(fileURL.path)".utf8)
            return httpResponse(status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: missing, headOnly: isHead)

        case "/manifest.json":
            let fileURL = webRootURL.appendingPathComponent("manifest.json")
            if let body = try? Data(contentsOf: fileURL) {
                return httpResponse(
                    status: "200 OK",
                    contentType: "application/manifest+json; charset=utf-8",
                    cacheControl: "no-cache",
                    body: body,
                    headOnly: isHead
                )
            }
            let fallback = Data("{\"name\":\"PenPad\",\"short_name\":\"PenPad\",\"display\":\"standalone\"}".utf8)
            return httpResponse(status: "200 OK", contentType: "application/manifest+json; charset=utf-8", body: fallback, headOnly: isHead)

        case "/health":
            let trusted = InputInjector.isAccessibilityTrusted(prompt: false)
            let clients = wsClients.count
            let events = injector.receivedEventCount
            let body = Data("{\"status\":\"ok\",\"wsPort\":\(wsPort),\"clients\":\(clients),\"events\":\(events),\"trusted\":\(trusted)}".utf8)
            return httpResponse(
                status: "200 OK",
                contentType: "application/json; charset=utf-8",
                cacheControl: "no-store",
                body: body,
                headOnly: isHead
            )

        case "/telemetry":
            var clearRequested = false
            var limit = 80
            if !query.isEmpty {
                for pair in query.split(separator: "&") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    if kv.count == 2 {
                        let key = kv[0]
                        let val = kv[1]
                        if key == "clear" && val == "1" {
                            clearRequested = true
                        } else if key == "limit", let parsed = Int(val) {
                            limit = min(max(parsed, 0), 500)
                        }
                    }
                }
            }
            if clearRequested {
                injector.clearTelemetry()
            }
            let json = injector.telemetryJSON(sampleLimit: limit)
            let body = Data(json.utf8)
            return httpResponse(
                status: "200 OK",
                contentType: "application/json; charset=utf-8",
                cacheControl: "no-store",
                body: body,
                headOnly: isHead
            )

        case "/apple-touch-icon.png":
            let fileURL = webRootURL.appendingPathComponent("apple-touch-icon.png")
            if let body = try? Data(contentsOf: fileURL) {
                return httpResponse(
                    status: "200 OK",
                    contentType: "image/png",
                    cacheControl: "public, max-age=86400",
                    body: body,
                    headOnly: isHead
                )
            }
            return httpResponse(status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8), headOnly: isHead)

        case "/icon-512.png", "/icon.png":
            let fileURL = webRootURL.appendingPathComponent("icon-512.png")
            if let body = try? Data(contentsOf: fileURL) {
                return httpResponse(
                    status: "200 OK",
                    contentType: "image/png",
                    cacheControl: "public, max-age=86400",
                    body: body,
                    headOnly: isHead
                )
            }
            return httpResponse(status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8), headOnly: isHead)

        case "/favicon.ico":
            let fileURL = webRootURL.appendingPathComponent("apple-touch-icon.png")
            if let body = try? Data(contentsOf: fileURL) {
                return httpResponse(
                    status: "200 OK",
                    contentType: "image/png",
                    cacheControl: "public, max-age=86400",
                    body: body,
                    headOnly: isHead
                )
            }
            return httpResponse(status: "204 No Content", contentType: "image/x-icon", body: Data(), headOnly: true)

        default:
            let body = Data("Not Found".utf8)
            return httpResponse(status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: body, headOnly: isHead)
        }
    }

    private func httpResponse(
        status: String,
        contentType: String,
        cacheControl: String = "no-store",
        body: Data,
        headOnly: Bool
    ) -> Data {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Cache-Control: \(cacheControl)\r\n"
        header += "Connection: close\r\n"
        header += "\r\n"

        var out = Data(header.utf8)
        if !headOnly {
            out.append(body)
        }
        return out
    }

    // MARK: - WebSocket Server

    private func startWSListener() {
        guard let port = NWEndpoint.Port(rawValue: wsPort) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.includePeerToPeer = true

        let tcpOptions = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options
        tcpOptions?.noDelay = true

        let wsOptions = NWProtocolWebSocket.Options()
        wsOptions.autoReplyPing = true
        params.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

        do {
            let listener = try NWListener(using: params, on: port)
            listener.service = NWListener.Service(name: bonjourServiceName(), type: "_penpad._tcp")
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    self?.reportError("WebSocket server error: \(error.localizedDescription)")
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleWSConnection(conn)
            }
            listener.start(queue: netQueue)
            self.wsListener = listener
        } catch {
            reportError("Failed to start WebSocket listener on \(wsPort): \(error.localizedDescription)")
        }
    }

    private func handleWSConnection(_ conn: NWConnection) {
        let id = ObjectIdentifier(conn)
        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.wsClients[id] = conn
                self.notifyClientCount()
                let cfg = self.makeConfigJSON(for: self.currentConfigRect)
                self.sendText(cfg, over: conn)
                let snap = self.injector.cursorSnapshot()
                self.lastBroadcastCursor = snap
                self.sendText(self.makeCursorJSON(snap), over: conn)
                self.startCursorTimerIfNeeded()
                self.receiveNext(on: conn)
            case .failed, .cancelled:
                self.removeClient(conn)
            default:
                break
            }
        }
        conn.start(queue: netQueue)
    }

    private func receiveNext(on conn: NWConnection) {
        conn.receiveMessage { [weak self] content, context, _, error in
            guard let self = self else { return }

            if let error = error {
                _ = error
                self.removeClient(conn)
                conn.cancel()
                return
            }

            if let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata {
                switch meta.opcode {
                case .close:
                    self.removeClient(conn)
                    conn.cancel()
                    return
                case .text:
                    if let data = content, let text = String(data: data, encoding: .utf8) {
                        self.handleWebSocketText(text, from: conn)
                    }
                case .binary:
                    if let data = content, let text = String(data: data, encoding: .utf8) {
                        self.handleWebSocketText(text, from: conn)
                    }
                default:
                    break
                }
            } else if let data = content, !data.isEmpty, let text = String(data: data, encoding: .utf8) {
                self.handleWebSocketText(text, from: conn)
            }

            if context?.isFinal == true && (content == nil || content?.isEmpty == true) {
                self.removeClient(conn)
                conn.cancel()
                return
            }

            self.receiveNext(on: conn)
        }
    }

    private func handleWebSocketText(_ text: String, from conn: NWConnection) {
        // Support batched newline-separated commands as well as single commands
        if text.contains("\n") {
            for line in text.split(separator: "\n") {
                handleSingleCommand(String(line), from: conn)
            }
            return
        }
        handleSingleCommand(text, from: conn)
    }

    private func handleSingleCommand(_ raw: String, from conn: NWConnection) {
        guard let cmd = PenPadCommand.parse(raw) else { return }
        switch cmd {
        case .ping:
            sendText("pong", over: conn)
            injector.dispatch(cmd)

        case .scribbleWarmup:
            recognizer.warmUp { [weak self] state in
                self?.sendJSON([
                    "type": "scribble_status",
                    "state": state
                ], over: conn)
            }
            sendFocusStatus(to: conn)
            injector.dispatch(cmd)

        case .checkFocus:
            sendFocusStatus(to: conn)
            injector.dispatch(cmd)

        case .fullScreenRegion:
            injector.dispatch(cmd)
            DispatchQueue.main.async { [weak self] in
                self?.onRequestFullScreenRegion?()
            }

        case .centerCursor:
            injector.dispatch(cmd)
            sendCursorBroadcast(force: true)

        case let .scribbleCommit(json):
            injector.dispatch(cmd)
            guard let data = json.data(using: .utf8),
                  let payload = try? JSONDecoder().decode(ScribblePayload.self, from: data) else {
                sendJSON([
                    "type": "scribble_result",
                    "text": "",
                    "raw": "",
                    "ms": 0,
                    "engine": "invalid_payload"
                ], over: conn)
                return
            }
            recognizer.recognize(payload) { [weak self] result in
                guard let self = self else { return }
                let appendSpace = (payload.autoSpace == true) && !result.text.isEmpty
                let typedText = appendSpace ? (result.text + " ") : result.text
                if !typedText.isEmpty {
                    self.injector.handleTypeText(typedText)
                }
                self.sendJSON([
                    "type": "scribble_result",
                    "text": typedText,
                    "raw": result.raw,
                    "ms": result.elapsedMs,
                    "engine": result.engine
                ], over: conn)
            }

        default:
            injector.dispatch(cmd)
        }
    }

    private func sendFocusStatus(to conn: NWConnection) {
        let status = InputInjector.focusedFieldStatus()
        sendJSON([
            "type": "focus",
            "editable": status.editable,
            "app": status.app
        ], over: conn)
    }

    private func sendJSON(_ obj: [String: Any], over conn: NWConnection) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
              let str = String(data: data, encoding: .utf8) else { return }
        netQueue.async { [weak self] in
            self?.sendText(str, over: conn)
        }
    }

    private func sendText(_ text: String, over conn: NWConnection) {
        let data = Data(text.utf8)
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "text", metadata: [metadata])
        conn.send(content: data, contentContext: context, isComplete: true, completion: .idempotent)
    }

    private func removeClient(_ conn: NWConnection) {
        let id = ObjectIdentifier(conn)
        if wsClients.removeValue(forKey: id) != nil {
            if wsClients.isEmpty {
                stopCursorTimer()
            }
            notifyClientCount()
        }
    }

    private func notifyClientCount() {
        let count = wsClients.count
        DispatchQueue.main.async { [weak self] in
            self?.onClientCountChanged?(count)
        }
    }

    private func reportError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onServerError?(message)
        }
    }
}
