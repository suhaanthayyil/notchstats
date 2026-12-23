import SwiftUI

enum Size {
    static let cell = 80.0, pad = 12.0
    static let side = cell * 2 + pad
    static let open = CGSize(width: 780, height: 474)
    static let margin = 44.0                  // room for the shadow
}

struct NotchShape: Shape {
    var r: Double
    var animatableData: Double { get { r } set { r = newValue } }
    func path(in b: CGRect) -> Path { UnevenRoundedRectangle(bottomLeadingRadius: r, bottomTrailingRadius: r, style: .continuous).path(in: b) }
}

struct Root: View {
    @ObservedObject var m: Model
    let stripH: Double, gap: Double
    let toggle: () -> Void, monitor: () -> Void
    @Environment(\.accessibilityReduceMotion) var still

    var strip: CGSize { CGSize(width: Size.side * 2 + gap, height: stripH) }

    var body: some View {
        let open = m.expanded, size = open ? Size.open : strip
        ZStack(alignment: .top) {
            NotchShape(r: open ? 26 : 10).fill(.black)
                .overlay(alignment: .top) { if open { glow.transition(.opacity) } }
                .clipShape(NotchShape(r: open ? 26 : 10))
                .overlay { NotchShape(r: open ? 26 : 10).stroke(.white.opacity(open ? 0.12 : 0), lineWidth: 1) }
                .shadow(color: .black.opacity(open ? 0.55 : 0), radius: 24, y: 10)
            VStack(spacing: 0) {
                header.frame(height: stripH)
                if open { Dashboard(m: m).padding(.horizontal, 12).padding(.top, 8).transition(.opacity.animation(.easeOut(duration: 0.18))) }
            }
            .clipShape(NotchShape(r: open ? 26 : 10))
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    // the panel warms up with the processor
    private var glow: some View {
        let h = min(1, max(0, ((m.temps.cpu ?? 45) - 40) / 55))
        return ZStack {
            RadialGradient(colors: [Tint.heat(0.3 + h * 0.6).opacity(0.10 + 0.22 * h), .clear], center: .init(x: 0.82, y: 0.5), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Tint.cpu.opacity(0.20), .clear], center: .init(x: 0.08, y: 0.1), startRadius: 0, endRadius: 430)
            RadialGradient(colors: [Tint.gpu.opacity(0.13), .clear], center: .init(x: 0.45, y: 1.05), startRadius: 0, endRadius: 420)
        }
        .animation(.easeInOut(duration: 1.5), value: h)
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 0) {
                HStack(spacing: 0) { cell("CPU", m.cpu, Tint.cpu); cell("GPU", m.gpu, Tint.gpu) }.padding(.leading, Size.pad)
                Spacer(minLength: gap)
                HStack(spacing: 0) { cell("RAM", m.mem.used / m.mem.total, Tint.ram); cell("SSD", m.disk, Tint.ssd) }.padding(.trailing, Size.pad)
            }
            .frame(width: strip.width)
            .overlay(ClickArea(click: toggle) { h in withAnimation(.easeOut(duration: 0.15)) { m.hover = h } })
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { toggle() }
            .accessibilityHint(m.expanded ? "Closes the dashboard" : "Opens the dashboard")
            if m.expanded {
                HStack {
                    Spacer()
                    IconButton(icon: "waveform.path.ecg", text: "Activity Monitor", action: monitor)
                }
                .padding(.trailing, 12).transition(.opacity)
            }
        }
    }

    private func cell(_ name: String, _ v: Double, _ c: Color) -> some View {
        let hot = Tint.level(v)
        return HStack(spacing: 4) {
            Ring(value: m.ready ? v : 0, color: c)
            Text(name).font(.system(size: 9, weight: .bold)).foregroundStyle(Tint.ink2)
            Text(m.ready ? pct(v) + "%" : "–").font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(hot)
                .contentTransition(.numericText())
        }
        .fixedSize()
        .frame(width: Size.cell)
        .brightness(m.hover ? 0.12 : 0)
    }
}

/// Reacts to the very first click and to hovering, even while another app is active (SwiftUI's own gestures wait for a second click).
struct ClickArea: NSViewRepresentable {
    let click: () -> Void, hover: (Bool) -> Void

    final class Area: NSView {
        var click: () -> Void = {}, hover: (Bool) -> Void = { _ in }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { click() }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        }
        override func mouseEntered(with e: NSEvent) { hover(true) }
        override func mouseExited(with e: NSEvent) { hover(false) }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ v: Area, context: Context) { v.click = click; v.hover = hover }
}

struct IconButton: View {
    let icon: String, text: String, action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) { Image(systemName: icon).font(.system(size: 10, weight: .bold)); Text(text).font(.system(size: 10.5, weight: .semibold)).fixedSize() }
                .foregroundStyle(over ? Tint.ink : Tint.ink2)
                .padding(.horizontal, 8).frame(height: 22)
                .background(.white.opacity(over ? 0.16 : 0.07), in: Capsule())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}

// MARK: - Dashboard

struct Dashboard: View {
    @ObservedObject var m: Model
    @State private var shown = false
    @State private var byMemory = false
    @Environment(\.accessibilityReduceMotion) var still
    private let gap = 8.0

    var body: some View {
        VStack(spacing: gap) {
            HStack(spacing: gap) { cpu.reveal(shown, 0); gpu.reveal(shown, 1); ram.reveal(shown, 2) }.frame(height: 150)
            HStack(spacing: gap) {
                cores.reveal(shown, 3)
                temps.frame(width: 246.7).reveal(shown, 4)
            }.frame(height: 134)
            HStack(spacing: gap) { net.reveal(shown, 5); disk.reveal(shown, 6); apps.reveal(shown, 7) }.frame(height: 122)
        }
        .onAppear { withAnimation(still ? nil : .spring(response: 0.45, dampingFraction: 0.85)) { shown = true } }
    }

    private func mean(_ r: Range<Int>) -> Double {
        guard let c = m.coreH.last?.c, c.count >= r.upperBound else { return 0 }
        return c[r].reduce(0, +) / Double(r.count)
    }

    private var cpu: some View {
        Card("CPU", Tint.cpu, "cpu") {
            Big(pct(m.cpu), "%", Tint.level(m.cpu)) { ForEach(Model.groups, id: \.name) { Note($0.name, pct(mean($0.cpus)) + "%") } }
            AreaChart(series: m.cpuH, color: Tint.cpu, label: "CPU")
        }
    }
    private var gpu: some View {
        Card("GPU", Tint.gpu, "square.stack.3d.up.fill") {
            Big(pct(m.gpu), "%", Tint.level(m.gpu)) { Note("Memory", gib(m.gpuMem)); Note("Temperature", deg(m.temps.gpu)) }
            AreaChart(series: m.gpuH, color: Tint.gpu, label: "GPU")
        }
    }
    private var ram: some View {
        let u = m.mem.used / m.mem.total
        let state = m.mem.pressure >= 4 ? ("Critical", "exclamationmark.octagon.fill", Tint.high) : m.mem.pressure >= 2 ? ("High", "exclamationmark.triangle.fill", Tint.warn) : ("Normal", "checkmark.circle.fill", Tint.ink2)
        return Card("RAM", Tint.ram, "memorychip.fill") {
            Big(pct(u), "%", Tint.level(u)) {
                HStack(spacing: 4) { Text("Pressure").foregroundStyle(Tint.ink3); Image(systemName: state.1).font(.system(size: 9)).foregroundStyle(state.2); Text(state.0).foregroundStyle(Tint.ink) }.font(.system(size: 11, weight: .medium))
                Note("Swap", gib(m.mem.swap))
            }
            AreaChart(series: m.memH, color: Tint.ram, label: "RAM")
            GeometryReader { g in
                let w = g.size.width - 6
                HStack(spacing: 2) {
                    ForEach(Array([(m.mem.app, 1.0), (m.mem.wired, 0.66), (m.mem.compressed, 0.4)].enumerated()), id: \.offset) { _, p in
                        Capsule().fill(Tint.ram.opacity(p.1)).frame(width: max(2, w * p.0 / m.mem.total))
                    }
                    Capsule().fill(.white.opacity(0.1))
                }
            }.frame(height: 5)
            HStack(spacing: 9) {
                Key(Tint.ram, "Apps", gib(m.mem.app)); Key(Tint.ram.opacity(0.66), "System", gib(m.mem.wired)); Key(Tint.ram.opacity(0.4), "Compressed", gib(m.mem.compressed))
            }
        }
    }

    private var cores: some View {
        Card("Core heat map", Tint.heat(0.75), "flame.fill", trailing: {
            HStack(spacing: 5) {
                Text("Last minute").padding(.trailing, 8); Text("Idle"); Capsule().fill(LinearGradient(stops: Tint.heatStops, startPoint: .leading, endPoint: .trailing)).frame(width: 74, height: 5); Text("Maxed out")
            }.font(.system(size: 10, weight: .medium)).foregroundStyle(Tint.ink3)
        }) {
            HStack(spacing: 8) {
                GeometryReader { g in
                    let rh = CoreHeat.rowH(g.size.height)
                    ZStack(alignment: .topTrailing) {
                        ForEach(Model.groups, id: \.name) { c in
                            let i = Model.groups.prefix { $0.name != c.name }.reduce(0) { $0 + $1.cpus.count }
                            Text("\(c.cpus.count) \(c.name)").frame(height: rh * Double(c.cpus.count)).offset(y: CoreHeat.rowY(i, g.size.height))
                        }
                    }.frame(maxWidth: .infinity, alignment: .topTrailing)
                }
                .font(.system(size: 10, weight: .medium)).foregroundStyle(Tint.ink3).frame(width: 80)
                CoreHeat(rows: m.coreH)
            }
        }
    }

    private func deg(_ t: Double?) -> String { t.map { "\(Int($0.rounded()))°C" } ?? "–" }
    private var temps: some View {
        Card("Heat", Tint.heat(0.75), "thermometer.medium", trailing: {
            HStack(spacing: 10) {
                Label { Text(m.watts.map { "\(Int($0.rounded())) W" } ?? "–") } icon: { Image(systemName: "bolt.fill") }
                Label { Text(m.fans.isEmpty ? "–" : "\(Int(m.fans.max()!.rounded())) rpm") } icon: { Image(systemName: "fan.fill") }
            }.labelStyle(Tight()).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(Tint.ink2)
        }) {
            VStack(spacing: 0) {
                heatRow("CPU", m.temps.cpu); Spacer(minLength: 0)
                heatRow("Hottest", m.temps.cpuHot); Spacer(minLength: 0)
                heatRow("GPU", m.temps.gpu); Spacer(minLength: 0)
                heatRow("RAM", m.temps.mem); Spacer(minLength: 0)
                heatRow("SSD", m.temps.ssd); Spacer(minLength: 0)
                heatRow("Battery", m.temps.batt)
            }
        }
    }
    private func heatRow(_ n: String, _ t: Double?) -> some View {
        let f = min(1, max(0.03, ((t ?? 20) - 20) / 90))      // 20–110°C
        return HStack(spacing: 8) {
            Text(n).foregroundStyle(Tint.ink2).frame(width: 46, alignment: .leading)
            HeatBar(f: f).animation(.easeOut(duration: 0.8), value: f).frame(height: 6)
            Text(deg(t)).foregroundStyle(Tint.ink).monospacedDigit().frame(width: 40, alignment: .trailing)
        }.font(.system(size: 11, weight: .medium))
    }

    private var net: some View {
        Card("Network", Tint.net, "network") {
            HStack(spacing: 14) { Flow("arrow.down", "Down", m.netH.last, Tint.net); Flow("arrow.up", "Up", m.netH.s.last?.w ?? 0, Tint.net.opacity(0.5)) }
            FlowChart(series: m.netH, color: Tint.net, up: "Down", down: "Up")
        }
    }
    private var disk: some View {
        Card("SSD", Tint.ssd, "internaldrive.fill", trailing: {
            Text("\(gb(m.free)) free").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Tint.level(m.disk))
        }) {
            HStack(spacing: 14) { Flow("arrow.up.forward", "Read", m.ioH.last, Tint.ssd); Flow("arrow.down.forward", "Write", m.ioH.s.last?.w ?? 0, Tint.ssd.opacity(0.5)) }
            FlowChart(series: m.ioH, color: Tint.ssd, up: "Read", down: "Write")
        }
    }

    private var apps: some View {
        let top = m.apps.sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }.prefix(4)
        return Card("Top apps", Tint.ink2, "square.grid.2x2.fill", trailing: {
            HStack(spacing: 2) { tab("CPU", !byMemory) { byMemory = false }; tab("RAM", byMemory) { byMemory = true } }
                .padding(2).background(.white.opacity(0.07), in: Capsule())
        }) {
            VStack(spacing: 0) {
                ForEach(Array(top.enumerated()), id: \.element.id) { i, a in
                    if i > 0 { Spacer(minLength: 0) }
                    HStack(spacing: 7) {
                        AppIcon(path: a.path)
                        Text(a.name).lineLimit(1).truncationMode(.tail).foregroundStyle(Tint.ink)
                        Spacer(minLength: 6)
                        Text(byMemory ? gib(a.memory) : String(format: "%.1f%%", a.cpu * 100)).monospacedDigit().foregroundStyle(Tint.ink2)
                    }.font(.system(size: 11.5, weight: .medium))
                }
                if top.isEmpty { Text("Reading apps…").font(.system(size: 11)).foregroundStyle(Tint.ink3).frame(maxHeight: .infinity) }
            }.frame(maxHeight: .infinity)
        }
    }
    private func tab(_ t: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(t).font(.system(size: 10, weight: .bold)).foregroundStyle(on ? Color.black : Tint.ink2)
                .padding(.horizontal, 9).frame(height: 18).background(on ? Color.white.opacity(0.9) : .clear, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Pieces

struct HeatBar: View, Animatable {
    var f: Double
    var animatableData: Double { get { f } set { f = newValue } }
    var body: some View {
        Canvas { ctx, s in
            let all = CGRect(origin: .zero, size: s)
            ctx.fill(Capsule().path(in: all), with: .color(.white.opacity(0.09)))
            let stops = stride(from: 0.0, through: 1, by: 0.1).map { Gradient.Stop(color: Tint.heat(0.28 + $0 * 0.72), location: $0) }
            ctx.fill(Capsule().path(in: CGRect(x: 0, y: 0, width: max(s.height, s.width * f), height: s.height)),
                     with: .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: s.width, y: 0)))
        }
    }
}

struct AppIcon: View {
    let path: String
    var body: some View {
        if path.hasSuffix(".app") { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18) }
        else {
            Image(systemName: path.hasPrefix("/System") || path.hasPrefix("/usr") ? "gearshape.fill" : "terminal.fill").font(.system(size: 9)).foregroundStyle(Tint.ink2)
                .frame(width: 16, height: 16).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4)).frame(width: 18, height: 18)
        }
    }
}

struct Card<C: View, T: View>: View {
    let title: String, color: Color, icon: String, trailing: T, content: C
    init(_ t: String, _ c: Color, _ i: String, @ViewBuilder trailing: () -> T, @ViewBuilder _ content: () -> C) {
        title = t; color = c; icon = i; self.trailing = trailing(); self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .bold)).foregroundStyle(color).frame(width: 14)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Tint.ink)
                Spacer(minLength: 4); trailing
            }.frame(height: 18)
            content
        }
        .padding(.horizontal, 11).padding(.top, 7).padding(.bottom, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Tint.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
    }
}
extension Card where T == EmptyView {
    init(_ t: String, _ c: Color, _ i: String, @ViewBuilder _ content: () -> C) { self.init(t, c, i, trailing: { EmptyView() }, content) }
}

struct Big<N: View>: View {
    let v: String, unit: String, color: Color, notes: N
    init(_ v: String, _ u: String, _ c: Color, @ViewBuilder _ n: () -> N) { self.v = v; unit = u; color = c; notes = n() }
    var body: some View {
        HStack(alignment: .center) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(v).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text(unit).font(.system(size: 14, weight: .semibold, design: .rounded)).opacity(0.6)
            }.foregroundStyle(color).animation(.easeOut(duration: 0.3), value: v)
            Spacer()
            VStack(alignment: .trailing, spacing: 3) { notes }
        }.frame(height: 30)
    }
}
struct Note: View {
    let k: String, v: String
    init(_ k: String, _ v: String) { self.k = k; self.v = v }
    var body: some View { HStack(spacing: 4) { Text(k).foregroundStyle(Tint.ink3); Text(v).foregroundStyle(Tint.ink).monospacedDigit() }.font(.system(size: 11, weight: .medium)) }
}
struct Key: View {
    let c: Color, k: String, v: String
    init(_ c: Color, _ k: String, _ v: String) { self.c = c; self.k = k; self.v = v }
    var body: some View {
        HStack(spacing: 3) { Circle().fill(c).frame(width: 6, height: 6); Text(k).foregroundStyle(Tint.ink3); Text(v.replacingOccurrences(of: " GB", with: "")).foregroundStyle(Tint.ink2).monospacedDigit() }
            .font(.system(size: 10, weight: .medium)).fixedSize()
    }
}
struct Flow: View {
    let icon: String, k: String, v: Double, c: Color
    init(_ i: String, _ k: String, _ v: Double, _ c: Color) { icon = i; self.k = k; self.v = v; self.c = c }
    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 7, height: 7)
            Text(k).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Tint.ink3)
            Text(speed(v)).font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(Tint.ink)
        }.fixedSize().frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct Tight: LabelStyle { func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 3) { c.icon.font(.system(size: 9)); c.title } } }
extension View {
    func reveal(_ on: Bool, _ i: Int) -> some View {
        opacity(on ? 1 : 0).offset(y: on ? 0 : 14).animation(.spring(response: 0.42, dampingFraction: 0.84).delay(Double(i) * 0.028), value: on)
    }
}
