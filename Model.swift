import SwiftUI

struct Sample { let t: Date; let v: Double; var w = 0.0 }

struct Series {
    var s: [Sample] = []
    mutating func add(_ v: Double, _ w: Double = 0, at t: Date) {
        s.append(Sample(t: t, v: v, w: w))
        if s.count > 135 { s.removeFirst(s.count - 135) }
    }
    var last: Double { s.last?.v ?? 0 }
    func nearest(_ t: Date) -> Sample? { s.min { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) } }
}

struct Temps { var cpu: Double?, cpuHot: Double?, gpu: Double?, mem: Double?, ssd: Double?, batt: Double? }

final class Model: ObservableObject {
    // shown in the closed notch
    @Published var ready = false
    @Published var cpu = 0.0
    @Published var gpu = 0.0
    @Published var disk = 0.0
    @Published var mem = Memory()
    // shown in the dashboard
    var cpuH = Series(), gpuH = Series(), memH = Series(), netH = Series(), ioH = Series()
    var coreH: [(t: Date, c: [Double])] = []
    var gpuMem = 0.0, watts: Double?, fans: [Double] = [], temps = Temps()
    var free = 0.0, size = 1.0, load = 0.0
    var batt: (percent: Int, charging: Bool, plugged: Bool)?
    @Published var apps: [AppUse] = []
    @Published var expanded = false
    @Published var hover = false

    static let groups = CoreGroup.all()

    private let q = DispatchQueue(label: "notchstats.sample", qos: .utility)
    private let appQ = DispatchQueue(label: "notchstats.apps", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var smc: SMC!
    private let cpuR = CPUReader()
    private var net0: (down: Double, up: Double)?, io0: (read: Double, write: Double)?, t0: Date?
    private var n = 0, open = false

    func start() {
        q.async { self.smc = SMC(); _ = self.cpuR.cores() }
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(60))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume(); timer = t
    }

    func setOpen(_ o: Bool) {
        q.async { self.open = o; if o { self.n = 0 } }
        if o { refreshApps() }
    }

    private func refreshApps() { appQ.async { let a = appUsage(); DispatchQueue.main.async { self.apps = a } } }

    private func tick() {
        let now = Date(), cores = cpuR.cores(), g = Registry.gpu(), m = Memory.read()
        let net = networkBytes(), io = Registry.diskBytes()
        let dt = max(0.2, t0.map { now.timeIntervalSince($0) } ?? 1)
        let rate = { (a: Double, b: Double?) in b.map { max(0, a - $0) / dt } ?? 0 }
        let d = rate(net.down, net0?.down), u = rate(net.up, net0?.up)
        let r = rate(io.read, io0?.read), w = rate(io.write, io0?.write)
        net0 = net; io0 = io; t0 = now

        var temps: Temps?, watts: Double?, fans: [Double]?, space: (Double, Double)?
        if n % (open ? 2 : 10) == 0 {
            temps = Temps(cpu: smc.average(smc.cpu), cpuHot: smc.hottest(smc.cpu), gpu: smc.average(smc.gpu),
                          mem: smc.average(smc.mem), ssd: smc.read("TH0x"), batt: smc.average(smc.batt))
            watts = smc.read("PSTR")
            fans = ["F0Ac", "F1Ac"].compactMap { smc.read($0) }
        }
        if n % 30 == 0, let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey]) {
            space = (Double(v.volumeAvailableCapacity ?? 0), Double(v.volumeTotalCapacity ?? 1))
        }
        let b = open ? battery() : nil
        var la = [0.0]; getloadavg(&la, 1)
        if open, n % 3 == 2 { refreshApps() }
        n += 1

        DispatchQueue.main.async {
            if !cores.isEmpty {
                let c = cores.reduce(0, +) / Double(cores.count)
                self.cpuH.add(c, at: now)
                self.coreH.append((now, cores))
                if self.coreH.count > 75 { self.coreH.removeFirst() }
                self.cpu = c
            }
            self.gpuH.add(g?.load ?? 0, at: now); self.gpuMem = g?.memory ?? 0
            self.memH.add(m.used / m.total, at: now)
            self.netH.add(d, u, at: now); self.ioH.add(r, w, at: now)
            self.load = la[0]
            if let temps { self.temps = temps }
            if let watts { self.watts = watts }
            if let fans { self.fans = fans }
            if let space { self.free = space.0; self.size = space.1; self.disk = 1 - space.0 / space.1 }
            if let b { self.batt = b }
            self.gpu = g?.load ?? 0; self.mem = m; self.ready = true
        }
    }
}

// MARK: - Look

enum Tint {
    static func hex(_ h: UInt32) -> Color {
        Color(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255)
    }
    static let cpu = hex(0x338ced), gpu = hex(0xe24d8b), ram = hex(0x0aac23), ssd = hex(0x9887ef), net = hex(0xd28e05)
    static let warn = hex(0xfbb315), high = hex(0xff6b5e)
    static let ink = Color.white, ink2 = Color.white.opacity(0.66), ink3 = Color.white.opacity(0.5)
    static let card = hex(0x131317)

    // cool → hot, getting steadily lighter
    private static let ramp: [(Double, SIMD3<Double>)] = [
        (0.00, [0.105, 0.105, 0.140]), (0.22, [0.260, 0.110, 0.330]), (0.45, [0.610, 0.150, 0.360]),
        (0.70, [0.930, 0.390, 0.200]), (1.00, [1.000, 0.840, 0.420])]
    static func heat(_ x: Double) -> Color {
        let x = min(1, max(0, x))
        var i = 0; while i < ramp.count - 2, x > ramp[i + 1].0 { i += 1 }
        let (a, b) = (ramp[i], ramp[i + 1]), k = (x - a.0) / (b.0 - a.0), c = a.1 + (b.1 - a.1) * k
        return Color(.sRGB, red: c.x, green: c.y, blue: c.z)
    }
    static let heatStops = stride(from: 0.0, through: 1, by: 0.1).map { Gradient.Stop(color: heat($0), location: $0) }
    static func level(_ p: Double) -> Color { p >= 0.945 ? high : p >= 0.795 ? warn : ink }
}

func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))" }
func gb(_ b: Double) -> String { b >= 1e12 ? String(format: "%.1f TB", b / 1e12) : b >= 99.5e9 ? "\(Int((b / 1e9).rounded())) GB" : String(format: "%.1f GB", b / 1e9) }
func gib(_ b: Double) -> String { let g = b / 1_073_741_824; return g >= 1 ? String(format: "%.1f GB", g) : "\(Int((b / 1_048_576).rounded())) MB" }
func speed(_ b: Double) -> String {
    b >= 1e9 ? String(format: "%.1f GB/s", b / 1e9) : b >= 1e6 ? String(format: "%.1f MB/s", b / 1e6) : "\(Int((b / 1e3).rounded())) KB/s"
}
