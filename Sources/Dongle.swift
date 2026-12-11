import ExternalAccessory
import Foundation

/// Talks to the ElkSmart / Ocrustar dongle through Apple's accessory framework.
/// iOS handles the low-level packets: we write each frame whole, in order.
final class Dongle: NSObject, ObservableObject, StreamDelegate {
    static let protocolString = "com.OCRUSTAR.protocol"

    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published var status = "Branche le dongle"

    /// Called each time a fresh connection to the dongle opens.
    var onConnect: (() -> Void)?

    private var session: EASession?
    private var pending: [UInt8] = []
    private var job: DispatchWorkItem?
    private var generation = 0

    override init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(accessoryConnected), name: .EAAccessoryDidConnect, object: nil)
        nc.addObserver(self, selector: #selector(accessoryDisconnected), name: .EAAccessoryDidDisconnect, object: nil)
        EAAccessoryManager.shared().registerForLocalNotifications()
    }

    @objc private func accessoryConnected(_ note: Notification) {
        DispatchQueue.main.async { self.open() }
    }

    @objc private func accessoryDisconnected(_ note: Notification) {
        DispatchQueue.main.async {
            self.close()
            self.status = "Dongle débranché"
        }
    }

    func open() {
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
            stream.schedule(in: .main, forMode: .default)
            stream.open()
        }
        connected = true
        status = "Dongle connecté"
        // Give the accessory a moment before the first frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.connected else { return }
            self.onConnect?()
        }
    }

    func close() {
        stop()
        if let s = session {
            for stream in [s.inputStream as Stream?, s.outputStream as Stream?].compactMap({ $0 }) {
                stream.close()
                stream.remove(from: .main, forMode: .default)
                stream.delegate = nil
            }
        }
        session = nil
        pending.removeAll()
        connected = false
    }

    // MARK: - sending

    /// Plays a list of (frame, wait after it in ms). Starting a new one cancels the old one.
    func play(_ steps: [(frame: [UInt8], waitMs: Int)], label: String) {
        if !connected { open() }
        guard connected else { return }
        stop()
        generation += 1
        let gen = generation
        busy = true
        run(steps, index: 0, label: label, gen: gen)
    }

    func stop() {
        generation += 1
        busy = false
    }

    private func run(_ steps: [(frame: [UInt8], waitMs: Int)], index: Int, label: String, gen: Int) {
        guard gen == generation, connected else { return }
        guard index < steps.count else {
            busy = false
            status = "Envoyé ✓"
            return
        }
        status = steps.count > 1 ? "\(label) \(index + 1)/\(steps.count)" : label
        write(steps[index].frame)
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
            if n <= 0 { break }
            pending.removeFirst(n)
        }
    }

    // MARK: - StreamDelegate

    func stream(_ aStream: Stream, handle event: Stream.Event) {
        switch event {
        case .hasSpaceAvailable:
            flush()
        case .hasBytesAvailable:
            // Replies (FF FF FF FF = ok) are read and dropped so the channel never fills up.
            guard let input = aStream as? InputStream else { return }
            var buf = [UInt8](repeating: 0, count: 256)
            while input.hasBytesAvailable {
                if input.read(&buf, maxLength: buf.count) <= 0 { break }
            }
        case .errorOccurred, .endEncountered:
            close()
            status = "Connexion perdue : rebranche le dongle"
        default:
            break
        }
    }
}
