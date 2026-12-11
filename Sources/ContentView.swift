import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var dongle: Dongle
    @Environment(\.scenePhase) private var phase

    @AppStorage("frames") private var frames = 10
    @AppStorage("splitMode") private var splitMode = false
    @AppStorage("autoFire") private var autoFire = true
    @AppStorage("flipped") private var flipped = true
    @AppStorage("device") private var device = 131
    @AppStorage("subdevice") private var subdevice = 85
    @AppStorage("function") private var function = 144
    @State private var showSettings = false
    @State private var codecOK = IRCodec.selfTestPassed

    private let red = Color(red: 0.88, green: 0.2, blue: 0.16)
    /// One NEC frame plus its gap lasts about 108 ms.
    private let frameMs = 108

    private func held(_ repeats: Int) -> [UInt8] {
        IRCodec.necHeld(device: device, subdevice: subdevice, function: function, repeats: repeats)
    }

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.07, blue: 0.08).ignoresSafeArea()
            VStack(spacing: 28) {
                header
                Spacer(minLength: 0)
                powerButton
                HStack(spacing: 14) {
                    smallButton("Éteindre") { powerOff() }
                    smallButton("1 appui") { dongle.play([(held(2), 2 * frameMs + 300)], label: "Envoi") }
                }
                if !codecOK {
                    Text("Erreur interne d'encodage : ne pas utiliser cette version.")
                        .font(.callout.bold())
                        .foregroundStyle(Color.red)
                        .multilineTextAlignment(.center)
                }
                Text(dongle.status)
                    .font(.callout)
                    .foregroundStyle(dongle.status.hasSuffix("✓") ? Color.green : Color.gray)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 44)
                Spacer(minLength: 0)
                Button("Réglages") { showSettings = true }
                    .foregroundStyle(.gray)
                    .frame(minHeight: 44)
            }
            .padding(24)
            .rotationEffect(.degrees(flipped ? 180 : 0))
            .animation(.easeInOut(duration: 0.3), value: flipped)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) { settings }
        .onAppear {
            dongle.onConnect = { if autoFire && codecOK { powerOn() } }
            dongle.open(autoFire: true)
        }
        .onChange(of: phase) { newPhase in
            if newPhase == .active { dongle.open(autoFire: true) }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dongle.connected ? Color.green : Color.gray)
                .frame(width: 10, height: 10)
            Text(dongle.connected ? "Dongle connecté" : "Dongle non détecté")
                .font(.subheadline)
                .foregroundStyle(.gray)
        }
    }

    private var powerButton: some View {
        Button(action: powerOn) {
            VStack(spacing: 8) {
                Image(systemName: "power").font(.system(size: 54, weight: .bold))
                Text("ALLUMER").font(.title2.bold())
            }
            .foregroundStyle(.white)
            .frame(width: 220, height: 220)
            .background(
                Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.42, blue: 0.36), red, Color(red: 0.55, green: 0.09, blue: 0.07)],
                                             center: .init(x: 0.4, y: 0.32), startRadius: 4, endRadius: 140))
            )
            .shadow(color: red.opacity(dongle.busy ? 0.8 : 0.3), radius: dongle.busy ? 30 : 12)
            .scaleEffect(dongle.busy ? 0.95 : 1)
            .animation(.easeOut(duration: 0.15), value: dongle.busy)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Allumer le projecteur")
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.2)))
        }
        .buttonStyle(.plain)
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section("Rafale") {
                    Stepper("Appui « Allumer » : \(frames) envois (\(String(format: "%.1f", Double(frames * frameMs) / 1000)) s)", value: $frames, in: 1...20)
                    Toggle("Allumer dès que le dongle est branché", isOn: $autoFire)
                    Toggle("Écran retourné (viser avec le bas du téléphone)", isOn: $flipped)
                }
                Section {
                    Toggle("Mode secours : envois séparés", isOn: $splitMode)
                } footer: {
                    Text("Par défaut, la rafale part comme un seul long appui, comme quand on garde le doigt sur la télécommande : le projecteur ne peut pas la prendre pour « allumer puis éteindre ». N'active le mode secours que si « Allumer » ne fait rien alors que « 1 appui » marche.")
                }
                Section {
                    Stepper("Device : \(device)", value: $device, in: 0...255)
                    Stepper("Subdevice : \(subdevice)", value: $subdevice, in: 0...255)
                    Stepper("Fonction : \(function)", value: $function, in: 0...255)
                    Button("Remettre Epson Power (131 / 85 / 144)") {
                        device = 131; subdevice = 85; function = 144
                    }
                } header: {
                    Text("Code infrarouge (NEC)")
                } footer: {
                    Text("Pour une télé ou un ventilo qui utilise le protocole NEC, mets son code ici.")
                }
            }
            .navigationTitle("Réglages")
            .toolbar { Button("OK") { showSettings = false } }
        }
    }

    private func powerOn() {
        let n = max(1, frames)
        if splitMode {
            let steps = Array(repeating: (message: held(1), waitMs: 150), count: n)
            dongle.play(steps, label: "Rafale")
        } else {
            dongle.play([(held(n), n * frameMs + 300)], label: "Rafale")
        }
    }

    /// Epson: 1st press asks "power off?", 2nd confirms. Two separate short presses.
    private func powerOff() {
        dongle.play([(held(2), 1500), (held(2), 2 * frameMs + 300)], label: "Extinction")
    }
}
