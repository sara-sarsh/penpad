import Foundation
import Network
import CoreGraphics

struct DiscoveredMac: Identifiable, Equatable {
    let id: String
    let name: String
    let endpoint: NWEndpoint
}

final class PeerClient: ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var statusText = "Searching..."
    @Published private(set) var transportBadge = "AWDL / P2P"
    @Published private(set) var discoveredMacs: [DiscoveredMac] = []
    @Published private(set) var activeMacName: String = ""
    @Published private(set) var macRegionW: CGFloat = 1920
    @Published private(set) var macRegionH: CGFloat = 1080
    @Published private(set) var macCursor = MacCursorState()
    @Published private(set) var focusState = FocusState()
    @Published private(set) var scribbleStatusText = ""
    @Published private(set) var lastScribbleText = ""
    @Published private(set) var lastTypedLength = 0
    @Published private(set) var txCount = 0

    var onCursorUpdated: ((MacCursorState) -> Void)?
    var onRegionUpdated: ((CGFloat, CGFloat) -> Void)?

    private let queue = DispatchQueue(label: "com.sara.penpadios.net", qos: .userInteractive)
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var reconnectWorkItem: DispatchWorkItem?
    private var activeEndpoint: NWEndpoint?
    private var lastMeta: (w: Int, h: Int, dpr: Double, type: String) = (1024, 768, 2.0, "unknown")
    private var isStarted = false
    private var manualMode = false
    private var preferredServiceID: String?

    func start() {
        queue.async { [weak self] in
            guard let self = self, !self.isStarted else { return }
            self.isStarted = true
            self.startBrowser()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.isStarted = false
            self.reconnectWorkItem?.cancel()
            self.reconnectWorkItem = nil
            self.browser?.cancel()
            self.browser = nil
            self.connection?.cancel()
            self.connection = nil
            DispatchQueue.main.async {
                self.isConnected = false
                self.statusText = "Paused"
            }
        }
    }

    func refreshDiscovery() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.manualMode = false
            self.browser?.cancel()
            self.browser = nil
            self.startBrowser()
        }
    }

    func selectMac(_ mac: DiscoveredMac) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.manualMode = false
            self.preferredServiceID = mac.id
            self.connect(to: mac.endpoint, label: mac.name)
        }
    }

    func connectManual(host: String, port: Int) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return }
        queue.async { [weak self] in
            guard let self = self else { return }
            self.manualMode = true
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(trimmed), port: nwPort)
            self.connect(to: endpoint, label: "\(trimmed):\(port)")
        }
    }

    func send(_ message: String) {
        let count = message.split(separator: "\n", omittingEmptySubsequences: true).count
        queue.async { [weak self] in
            guard let self = self, let conn = self.connection, conn.state == .ready else { return }
            let data = Data(message.utf8)
            let meta = NWProtocolWebSocket.Metadata(opcode: .text)
            let ctx = NWConnection.ContentContext(identifier: "text", metadata: [meta])
            conn.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
            DispatchQueue.main.async {
                self.txCount += max(1, count)
            }
        }
    }

    func updateMeta(padW: Int, padH: Int, dpr: Double, pointerType: String) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.lastMeta = (padW, padH, dpr, pointerType)
            if self.connection?.state == .ready {
                self.sendRaw("meta|\(padW)|\(padH)|\(String(format: "%.2f", dpr))|\(pointerType)")
            }
        }
    }

    func clearScribbleResult() {
        DispatchQueue.main.async {
            self.scribbleStatusText = ""
        }
    }

    func setScribbleStatus(_ text: String) {
        DispatchQueue.main.async {
            self.scribbleStatusText = text
        }
    }

    func clearLastTypedLength() {
        DispatchQueue.main.async {
            self.lastTypedLength = 0
            self.lastScribbleText = ""
        }
    }

    // MARK: - Private Network Logic

    private func startBrowser() {
        let params = NWParameters()
        // CRITICAL: enables direct Apple Peer-to-Peer Wi-Fi (AWDL) discovery with NO router/cable!
        params.includePeerToPeer = true

        let descriptor = NWBrowser.Descriptor.bonjour(type: "_penpad._tcp", domain: nil)
        let browser = NWBrowser(for: descriptor, using: params)

        browser.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                if self.connection == nil {
                    DispatchQueue.main.async {
                        self.statusText = "Searching via AWDL / LAN..."
                    }
                }
            case .failed(let err):
                DispatchQueue.main.async {
                    self.statusText = "Browser error: \(err.localizedDescription)"
                }
            default:
                break
            }
        }

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self = self else { return }
            var found: [DiscoveredMac] = []
            for res in results {
                if case let .service(name, type, domain, _) = res.endpoint {
                    let id = "\(name).\(type).\(domain)"
                    found.append(DiscoveredMac(id: id, name: name, endpoint: res.endpoint))
                }
            }
            found.sort { $0.name < $1.name }

            DispatchQueue.main.async {
                self.discoveredMacs = found
            }

            if !self.manualMode, self.connection == nil || self.connection?.state != .ready {
                if let pref = self.preferredServiceID, let match = found.first(where: { $0.id == pref }) {
                    self.connect(to: match.endpoint, label: match.name)
                } else if let first = found.first {
                    self.connect(to: first.endpoint, label: first.name)
                }
            }
        }

        browser.start(queue: queue)
        self.browser = browser
    }

    private func connect(to endpoint: NWEndpoint, label: String) {
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        connection?.cancel()
        connection = nil
        activeEndpoint = endpoint

        let params = NWParameters.tcp
        // CRITICAL: connects directly over AWDL peer-to-peer Wi-Fi when not sharing a router!
        params.includePeerToPeer = true
        params.allowLocalEndpointReuse = true

        if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
        }
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)

        let conn = NWConnection(to: endpoint, using: params)
        connection = conn

        DispatchQueue.main.async {
            self.activeMacName = label
            self.statusText = "Connecting to \(label)..."
        }

        conn.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let badge = Self.describeTransport(path: path)
            DispatchQueue.main.async {
                self.transportBadge = badge
            }
        }

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self, self.connection === conn else { return }
            switch state {
            case .ready:
                let badge = conn.currentPath.map(Self.describeTransport) ?? "AWDL / P2P"
                DispatchQueue.main.async {
                    self.isConnected = true
                    self.transportBadge = badge
                    self.statusText = label
                }
                self.sendRaw("meta|\(self.lastMeta.w)|\(self.lastMeta.h)|\(String(format: "%.2f", self.lastMeta.dpr))|\(self.lastMeta.type)")
                self.sendRaw("ping")
                self.receiveNext(on: conn)

            case .failed, .cancelled:
                DispatchQueue.main.async {
                    self.isConnected = false
                    if self.isStarted {
                        self.statusText = "Reconnecting..."
                    }
                }
                if self.isStarted && self.connection === conn {
                    self.connection = nil
                    self.scheduleReconnect()
                }
            default:
                break
            }
        }

        conn.start(queue: queue)
    }

    private func scheduleReconnect() {
        reconnectWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.isStarted, self.connection == nil else { return }
            if self.manualMode, let ep = self.activeEndpoint {
                self.connect(to: ep, label: self.activeMacName)
            } else if let first = self.discoveredMacs.first {
                self.connect(to: first.endpoint, label: first.name)
            } else {
                self.startBrowser()
            }
        }
        reconnectWorkItem = item
        queue.asyncAfter(deadline: .now() + 1.4, execute: item)
    }

    private func receiveNext(on conn: NWConnection) {
        conn.receiveMessage { [weak self] content, context, _, error in
            guard let self = self else { return }
            if error != nil {
                conn.cancel()
                return
            }
            if let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata {
                if meta.opcode == .close {
                    conn.cancel()
                    return
                }
                if (meta.opcode == .text || meta.opcode == .binary),
                   let data = content, let text = String(data: data, encoding: .utf8) {
                    self.handleIncoming(text)
                }
            } else if let data = content, !data.isEmpty, let text = String(data: data, encoding: .utf8) {
                self.handleIncoming(text)
            }

            self.receiveNext(on: conn)
        }
    }

    private func handleIncoming(_ text: String) {
        guard let msg = ServerMessage.parse(text) else { return }
        DispatchQueue.main.async {
            switch msg {
            case .pong:
                break
            case let .config(w, h, _):
                self.macRegionW = w
                self.macRegionH = h
                self.onRegionUpdated?(w, h)
            case let .cursor(cursor):
                self.macCursor = cursor
                self.onCursorUpdated?(cursor)
            case let .focus(focus):
                self.focusState = focus
            case let .scribbleStatus(state):
                if state == "warming" {
                    self.scribbleStatusText = "⏳"
                } else if state == "ready" {
                    self.scribbleStatusText = "✓"
                }
            case let .scribbleResult(text, _, ms, _):
                self.lastScribbleText = text
                self.lastTypedLength = text.count
                self.scribbleStatusText = text.isEmpty ? "—" : "\(ms)ms"
            }
        }
    }

    private func sendRaw(_ text: String) {
        guard let conn = connection, conn.state == .ready else { return }
        let data = Data(text.utf8)
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "text", metadata: [meta])
        conn.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    private static func describeTransport(path: NWPath) -> String {
        for iface in path.availableInterfaces {
            if iface.name.hasPrefix("awdl") {
                return "AWDL P2P"
            }
        }
        if path.usesInterfaceType(.wiredEthernet) {
            return "USB-C / Eth"
        }
        if path.usesInterfaceType(.wifi) {
            return "Wi-Fi / P2P"
        }
        return "Direct"
    }
}
