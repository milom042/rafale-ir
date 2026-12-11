import ExternalAccessory
import Foundation

/// Talks to the ElkSmart / Ocrustar dongle through Apple's accessory framework.
/// iOS handles the low-level packets: each message is written whole, in order.
final class Dongle: NSObject, ObservableObject, StreamDelegate {
    static let protocolString = "com.OCRUSTAR.protocol"

    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published var status = "Branche le dongle"

    /// Called once each time a fresh connection opens on its own (plug-in or app opened).
    var onConnect: (() -> Void)?

    private var session: EASession?
    private var pending: [UInt8] = []
    private var generation = 0
    private var pollTimer: Timer?

    override init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(accessoryConnected), name: .EAAccessoryDidConnect, object: nil)
        nc.addObserver(self, selector: #selector(accessoryDisconnected), name: .EAAccessoryDidDisconnect, object: nil)
        EAAccessoryManager.shared().registerForLocalNotifications()
    }

    @objc private func accessoryConnected(_ note: Notification) {
        DispatchQueue.main.async { self.open(autoFire: true) }
    }

    @objc private func accessoryDisconnected(_ note: Notification) {
        DispatchQueue.main.async {
            guard let accessory = note.userInfo?[EAAccessoryKey] as? EAAccessory,
                  accessory.protocolStrings.contains(Self.protocolString) else { return }
            self.close()
            self.status = "Dongle débranché"
        }
    }

    /// Opens the session if the dongle is plugged in. `autoFire` lets the plug-in
    /// burst run; a button press that opens the session passes false.
    func open(autoFire: Bool) {
        guard session == nil else { return }
        guard let accessory = EAAccessoryManager.shared().connectedAccessories
            .first(where: { $0.protocolStrings.contains(Self.protocolString) }) else {
            status = "Branche le dongle"
            return
        }
        guard let s = EASession(accessory: accessory, forProtocol: Self.protocolString) else {
            status = "Dongle occupé : ferme complètement Ocrustar"
            return
        }
        session = s
        for stream in [s.inputStream as Stream?, s.outputStream as Stream?].compactMap({ $0 }) {
            stream.delegate = self
            // .common keeps events flowing while a finger is on the screen.
            stream.schedule(in: .main, forMode: .common)
            stream.open()
        }
        // Replies are not always announced by an event: drain them regularly.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.drainInput() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer

        connected = true
        status = "Dongle connecté"
        guard autoFire else { return }
        let gen = generation
        // Give the accessory a moment before the first message.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.connected, self.generation == gen else { return }
            self.onConnect?()
        }
    }

    func close() {
        stop()
        pollTimer?.invalidate()
        pollTimer = nil
        if let s = session {
            for stream in [s.inputStream as Stream?, s.outputStream as Stream?].compactMap({ $0 }) {
                stream.close()
                stream.remove(from: .main, forMode: .common)
                stream.delegate = nil
            }
        }
        session = nil
        pending.removeAll()
        connected = false
    }

    // MARK: - sending

    /// Sends a list of messages, waiting `waitMs` after each. A new call cancels the
    /// previous one (and any pending plug-in burst).
    func play(_ steps: [(message: [UInt8], waitMs: Int)], label: String) {
        if !connected { open(autoFire: false) }
        guard connected else { return }
        stop()
        let gen = generation
        busy = true
        run(steps, index: 0, label: label, gen: gen)
    }

    func stop() {
        generation += 1
        busy = false
    }

    private func run(_ steps: [(message: [UInt8], waitMs: Int)], index: Int, label: String, gen: Int) {
        guard gen == generation, connected else { return }
        guard index < steps.count else {
            busy = false
            status = "Envoyé ✓"
            return
        }
        status = steps.count > 1 ? "\(label) \(index + 1)/\(steps.count)" : "\(label)…"
        write(steps[index].message)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(steps[index].waitMs)) { [weak self] in
            self?.run(steps, index: index + 1, label: label, gen: gen)
        }
    }

    private func write(_ bytes: [UInt8]) {
        pending += bytes
        flush()
    }

    private func flush() {
        guard let out = session?.outputStream else { return }
        while !pending.isEmpty && out.hasSpaceAvailable {
            let n = pending.withUnsafeBufferPointer { out.write($0.baseAddress!, maxLength: $0.count) }
            if n < 0 {
                close()
                status = "Erreur d'envoi : rebranche le dongle"
                return
            }
            if n == 0 { break }
            pending.removeFirst(n)
        }
    }

    private func drainInput() {
        guard let input = session?.inputStream else { return }
        // Replies (FF FF FF FF = ok) are read and dropped so the channel never fills up.
        var buf = [UInt8](repeating: 0, count: 512)
        while input.hasBytesAvailable {
            if input.read(&buf, maxLength: buf.count) <= 0 { break }
        }
    }

    // MARK: - StreamDelegate

    func stream(_ aStream: Stream, handle event: Stream.Event) {
        // Stream.Event is a set: iOS can report several flags in one call.
        if event.contains(.hasBytesAvailable) { drainInput() }
        if event.contains(.hasSpaceAvailable) { flush() }
        if event.contains(.errorOccurred) || event.contains(.endEncountered) {
            close()
            status = "Connexion perdue : rebranche le dongle"
        }
    }
}
