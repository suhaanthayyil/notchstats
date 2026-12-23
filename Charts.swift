import SwiftUI

let span = 60.0     // seconds shown in every chart

private struct Clock<C: View>: View {     // scrolls smoothly while the dashboard is open
    @Environment(\.accessibilityReduceMotion) var still
    let fps: Double
    @ViewBuilder let content: (Date) -> C
    var body: some View {
        TimelineView(.animation(minimumInterval: still ? 1 : 1 / fps)) { t in content(t.date.addingTimeInterval(-1.15)) }
    }
}

struct Tip: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Color(white: 0.2), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.14)))
            .fixedSize()
    }
}

/// One filled line, 0–100%.
struct AreaChart: View {
    let series: Series, color: Color, label: String
    @State private var at: CGPoint?

    var body: some View {
        GeometryReader { g in
            Clock(fps: 24) { end in
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in draw(ctx, size, end) }
                    if let at, let p = series.nearest(end.addingTimeInterval(-span * (1 - at.x / g.size.width))) {
                        Tip(text: "\(pct(p.v))%  ·  \(max(0, Int(Date().timeIntervalSince(p.t))))s ago")
                            .offset(x: min(max(0, at.x - 45), g.size.width - 96), y: -8)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { if case .active(let p) = $0 { at = p } else { at = nil } }
        }
        .accessibilityElement().accessibilityLabel("\(label), last minute, now \(pct(series.last)) percent")
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ end: Date) {
        let pad = 4.0, h = size.height - pad * 2
        let y = { (v: Double) in pad + h * (1 - v) }
        for v in [0.0, 0.5, 1.0] {
            ctx.fill(Path(CGRect(x: 0, y: y(v), width: size.width, height: 0.5)), with: .color(.white.opacity(v == 0 ? 0.2 : 0.09)))
        }
        let pts = series.s.map { CGPoint(x: size.width * (1 + $0.t.timeIntervalSince(end) / span), y: y($0.v)) }.filter { $0.x > -30 }
        guard pts.count > 1 else { return }
        let line = smooth(pts)
        var area = line
        area.addLine(to: CGPoint(x: pts.last!.x, y: y(0))); area.addLine(to: CGPoint(x: pts[0].x, y: y(0))); area.closeSubpath()
        ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.5), color.opacity(0.04)]),
                                             startPoint: CGPoint(x: 0, y: pad), endPoint: CGPoint(x: 0, y: size.height)))
        var glow = ctx; glow.addFilter(.blur(radius: 5)); glow.stroke(line, with: .color(color.opacity(0.7)), lineWidth: 3)
        ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        if let at, let p = series.nearest(end.addingTimeInterval(-span * (1 - at.x / size.width))) {
            let x = size.width * (1 + p.t.timeIntervalSince(end) / span)
            ctx.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .color(.white.opacity(0.35)))
            let dot = CGRect(x: x - 4, y: y(p.v) - 4, width: 8, height: 8)
            ctx.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(Tint.card)); ctx.fill(Path(ellipseIn: dot), with: .color(color))
        }
    }
}

func smooth(_ p: [CGPoint]) -> Path {
    Path { path in
        path.move(to: p[0])
        for i in 1..<p.count {
            let mid = (p[i - 1].x + p[i].x) / 2
            path.addCurve(to: p[i], control1: CGPoint(x: mid, y: p[i - 1].y), control2: CGPoint(x: mid, y: p[i].y))
        }
    }
}

/// Two flows on one shared scale: first above the line, second below it.
struct FlowChart: View {
    let series: Series, color: Color, up: String, down: String
    @State private var at: CGPoint?

    var body: some View {
        GeometryReader { g in
            Clock(fps: 20) { end in
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in draw(ctx, size, end) }
                    if let at, let p = series.nearest(end.addingTimeInterval(-span * (1 - at.x / g.size.width))) {
                        Tip(text: "\(up) \(speed(p.v))  ·  \(down) \(speed(p.w))")
                            .offset(x: min(max(0, at.x - 90), max(0, g.size.width - 205)), y: -8)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { if case .active(let p) = $0 { at = p } else { at = nil } }
        }
        .accessibilityElement()
        .accessibilityLabel("\(up) \(speed(series.last)), \(down) \(speed(series.s.last?.w ?? 0))")
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ end: Date) {
        let live = series.s.filter { end.timeIntervalSince($0.t) < span + 2 }
        let top = max(100_000, live.map { max($0.v, $0.w) }.max() ?? 0), mid = size.height / 2
        let step = size.width / span, bar = max(1.5, step - 1.5)
        for s in live {
            let x = size.width * (1 + s.t.timeIntervalSince(end) / span) - bar
            // square root keeps small traffic visible next to big bursts
            let a = (s.v / top).squareRoot() * (mid - 2), b = (s.w / top).squareRoot() * (mid - 2)
            if a > 0.4 { ctx.fill(Path(roundedRect: CGRect(x: x, y: mid - 1 - a, width: bar, height: a), cornerRadius: 1.5), with: .color(color)) }
            if b > 0.4 { ctx.fill(Path(roundedRect: CGRect(x: x, y: mid + 1, width: bar, height: b), cornerRadius: 1.5), with: .color(color.opacity(0.5))) }
        }
        ctx.fill(Path(CGRect(x: 0, y: mid - 0.25, width: size.width, height: 0.5)), with: .color(.white.opacity(0.25)))
        if let at { ctx.fill(Path(CGRect(x: at.x - 0.5, y: 0, width: 1, height: size.height)), with: .color(.white.opacity(0.35))) }
    }
}

/// Every core, every second, colored from cool to hot.
struct CoreHeat: View {
    let rows: [(t: Date, c: [Double])]
    @State private var at: CGPoint?
    private static let groups = Model.groups
    private static let order = groups.flatMap { Array($0.cpus) }          // fastest cores on top
    private static let starts = groups.indices.map { g in groups[..<g].reduce(0) { $0 + $1.cpus.count } }
    static let split = 6.0

    static func rowH(_ h: Double) -> Double { (h - split * Double(groups.count - 1)) / Double(order.count) }
    static func group(of i: Int) -> Int { starts.lastIndex { $0 <= i } ?? 0 }
    static func rowY(_ i: Int, _ h: Double) -> Double { Double(i) * rowH(h) + Double(group(of: i)) * split }
    private var order: [Int] { Self.order }
    private func rowH(_ h: Double) -> Double { Self.rowH(h) }
    private func rowY(_ i: Int, _ h: Double) -> Double { Self.rowY(i, h) }

    var body: some View {
        GeometryReader { g in
            Clock(fps: 15) { end in
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        let cw = size.width / span, rh = rowH(size.height)
                        for col in rows {
                            let x = size.width * (1 + col.t.timeIntervalSince(end) / span) - cw
                            guard x > -cw, x < size.width, col.c.count == order.count else { continue }
                            for (i, c) in order.enumerated() {
                                ctx.fill(Path(CGRect(x: x, y: rowY(i, size.height), width: cw - 1, height: rh - 1)), with: .color(Tint.heat(col.c[c])))
                            }
                        }
                    }
                    if let at, let tip = tip(at, g.size, end) {
                        Tip(text: tip).offset(x: min(max(0, at.x - 80), g.size.width - 185), y: at.y > 34 ? at.y - 30 : at.y + 14)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { if case .active(let p) = $0 { at = p } else { at = nil } }
        }
        .clipped()
        .accessibilityElement().accessibilityLabel("Activity of each processor core over the last minute")
    }

    private func tip(_ p: CGPoint, _ s: CGSize, _ end: Date) -> String? {
        let t = end.addingTimeInterval(-span * (1 - p.x / s.width) + 0.5)
        guard let col = rows.min(by: { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) }),
              let i = order.indices.last(where: { rowY($0, s.height) <= p.y }), col.c.count == order.count else { return nil }
        let g = Self.group(of: i), name = "\(Self.groups[g].name) core \(i - Self.starts[g] + 1)"
        return "\(name)  ·  \(pct(col.c[order[i]]))%  ·  \(max(0, Int(Date().timeIntervalSince(col.t))))s ago"
    }
}

struct Ring: View {
    let value: Double, color: Color
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.28), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(0.02, value)).stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: 11, height: 11)
        .animation(.easeOut(duration: 0.5), value: value)
    }
}
