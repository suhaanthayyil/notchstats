import Foundation
import IOKit
import IOKit.ps
import Darwin

// MARK: - SMC (temperatures, fans, power)

final class SMC {
    private var conn: io_connect_t = 0
    private var info: [UInt32: (size: UInt32, type: UInt32)] = [:]
    private(set) var cpu: [UInt32] = [], gpu: [UInt32] = [], mem: [UInt32] = [], batt: [UInt32] = []

    init() {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard s != 0 else { return }
        IOServiceOpen(s, mach_task_self_, 0, &conn)
        IOObjectRelease(s)
        guard conn != 0 else { return }
        for i in 0..<count() {
            guard let k = key(at: i) else { continue }
            let n = SMC.name(k)
            if n.hasPrefix("Tp") { cpu.append(k) }
            else if n.hasPrefix("Tg") { gpu.append(k) }
            else if n.hasPrefix("Tm") { mem.append(k) }
            else if n.hasPrefix("TB"), n.hasSuffix("T") { batt.append(k) }
        }
    }

    static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    static func name(_ k: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8(k >> $0 & 0xff) }, encoding: .ascii) ?? ""
    }

    // AppleSMC's 80-byte parameter block, addressed by byte offset.
    private func call(_ cmd: UInt8, key: UInt32 = 0, size: UInt32 = 0, index: UInt32 = 0) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: 80), out = input
        input.withUnsafeMutableBytes {
            $0.storeBytes(of: key, toByteOffset: 0, as: UInt32.self)
            $0.storeBytes(of: size, toByteOffset: 28, as: UInt32.self)
            $0[42] = cmd
            $0.storeBytes(of: index, toByteOffset: 44, as: UInt32.self)
        }
        var n = 80
        guard IOConnectCallStructMethod(conn, 2, input, 80, &out, &n) == kIOReturnSuccess, out[40] == 0 else { return nil }
        return out
    }
    private func u32(_ b: [UInt8], _ o: Int) -> UInt32 { b.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) } }

    private func count() -> UInt32 {
        let k = SMC.code("#KEY")
        guard let b = call(5, key: k, size: 4) else { return 0 }
        return UInt32(bigEndian: u32(b, 48))
    }
    private func key(at i: UInt32) -> UInt32? { call(8, index: i).map { u32($0, 0) } }

    func read(_ k: UInt32) -> Double? {
        guard conn != 0 else { return nil }
        if info[k] == nil, let b = call(9, key: k) { info[k] = (u32(b, 28), u32(b, 32)) }
        guard let i = info[k], i.type == SMC.code("flt "), let b = call(5, key: k, size: i.size) else { return nil }
        return Double(b.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 48, as: Float.self) })
    }
    func read(_ s: String) -> Double? { read(SMC.code(s)) }

    private func temps(_ ks: [UInt32]) -> [Double] { ks.compactMap(read).filter { $0 > 10 && $0 < 130 } }
    func hottest(_ ks: [UInt32]) -> Double? { temps(ks).max() }
    func average(_ ks: [UInt32]) -> Double? { let t = temps(ks); return t.isEmpty ? nil : t.reduce(0, +) / Double(t.count) }
}

// MARK: - CPU

final class CPUReader {
    private var last: [(busy: UInt32, all: UInt32)] = []
    func cores() -> [Double] {
        var n: natural_t = 0, info: processor_info_array_t?, cnt: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &n, &info, &cnt) == KERN_SUCCESS, let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(cnt) * 4) }
        let now = (0..<Int(n)).map { c -> (busy: UInt32, all: UInt32) in
            let t = (0..<4).map { UInt32(bitPattern: info[c * 4 + $0]) }        // user, system, idle, nice
            let busy = t[0] &+ t[1] &+ t[3]
            return (busy, busy &+ t[2])
        }
        defer { last = now }
        guard last.count == now.count else { return [] }
        return zip(now, last).map { a, b in
            let all = a.all &- b.all
            return all == 0 ? 0 : min(1, Double(a.busy &- b.busy) / Double(all))
        }
    }
}

/// The kinds of core this Mac has, fastest first. macOS numbers the slowest kind from 0.
struct CoreGroup {
    let name: String, cpus: Range<Int>

    static func all() -> [CoreGroup] {
        func int(_ k: String) -> Int? { var v: Int32 = 0, n = 4; return sysctlbyname(k, &v, &n, nil, 0) == 0 ? Int(v) : nil }
        func text(_ k: String) -> String? {
            var n = 0
            guard sysctlbyname(k, nil, &n, nil, 0) == 0, n > 0 else { return nil }
            var b = [CChar](repeating: 0, count: n)
            return sysctlbyname(k, &b, &n, nil, 0) == 0 ? String(cString: b) : nil
        }
        var out: [CoreGroup] = [], first = 0
        for i in (0..<(int("hw.nperflevels") ?? 0)).reversed() {
            guard let n = int("hw.perflevel\(i).logicalcpu"), n > 0 else { continue }
            out.insert(CoreGroup(name: text("hw.perflevel\(i).name") ?? "Level \(i)", cpus: first..<first + n), at: 0)
            first += n
        }
        return out.isEmpty ? [CoreGroup(name: "Cores", cpus: 0..<ProcessInfo.processInfo.processorCount)] : out
    }
}

// MARK: - Memory

struct Memory {
    var app = 0.0, wired = 0.0, compressed = 0.0, total = 1.0, swap = 0.0, pressure = 1
    var used: Double { app + wired + compressed }

    static func read() -> Memory {
        var m = Memory()
        m.total = Double(ProcessInfo.processInfo.physicalMemory)
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
        let ok = withUnsafeMutablePointer(to: &v) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) }
        }
        if ok == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            m.app = Double(v.internal_page_count &- v.purgeable_count) * page
            m.wired = Double(v.wire_count) * page
            m.compressed = Double(v.compressor_page_count) * page
        }
        var s = xsw_usage(), sz = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &s, &sz, nil, 0) == 0 { m.swap = Double(s.xsu_used) }
        var p: Int32 = 1; sz = 4
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &p, &sz, nil, 0) == 0 { m.pressure = Int(p) }
        return m
    }
}

// MARK: - IORegistry (GPU, disk)

enum Registry {
    static func each(_ cls: String, _ body: (io_registry_entry_t) -> Void) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        while case let e = IOIteratorNext(it), e != 0 { body(e); IOObjectRelease(e) }
    }
    static func dict(_ e: io_registry_entry_t, _ key: String) -> [String: Any]? {
        IORegistryEntryCreateCFProperty(e, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
    }
    static func gpu() -> (load: Double, memory: Double)? {
        var r: (Double, Double)?
        each("IOAccelerator") { e in
            guard r == nil, let p = dict(e, "PerformanceStatistics"), let u = p["Device Utilization %"] as? NSNumber else { return }
            r = (min(1, u.doubleValue / 100), (p["In use system memory"] as? NSNumber)?.doubleValue ?? 0)
        }
        return r
    }
    static func diskBytes() -> (read: Double, write: Double) {
        var r = 0.0, w = 0.0
        each("IOBlockStorageDriver") { e in
            guard let s = dict(e, "Statistics") else { return }
            r += (s["Bytes (Read)"] as? NSNumber)?.doubleValue ?? 0
            w += (s["Bytes (Write)"] as? NSNumber)?.doubleValue ?? 0
        }
        return (r, w)
    }
}

// MARK: - Network (64-bit counters, real interfaces only)

func networkBytes() -> (down: Double, up: Double) {
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], len = 0
    guard sysctl(&mib, 6, nil, &len, nil, 0) == 0 else { return (0, 0) }
    var buf = [UInt8](repeating: 0, count: len)
    guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return (0, 0) }
    var down = 0.0, up = 0.0, o = 0
    buf.withUnsafeBytes { p in
        while o + MemoryLayout<if_msghdr>.size <= len {
            let h = p.loadUnaligned(fromByteOffset: o, as: if_msghdr.self)
            if h.ifm_msglen == 0 { break }
            if Int32(h.ifm_type) == RTM_IFINFO2 {
                let m = p.loadUnaligned(fromByteOffset: o, as: if_msghdr2.self)
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                if if_indextoname(UInt32(m.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                    down += Double(m.ifm_data.ifi_ibytes); up += Double(m.ifm_data.ifi_obytes)
                }
            }
            o += Int(h.ifm_msglen)
        }
    }
    return (down, up)
}

// MARK: - Battery

func battery() -> (percent: Int, charging: Bool, plugged: Bool)? {
    let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    for s in IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef] {
        guard let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any],
              d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let c = d[kIOPSCurrentCapacityKey] as? Int else { continue }
        return (c, d[kIOPSIsChargingKey] as? Bool ?? false, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
    }
    return nil
}

// MARK: - Apps (helper processes are added to the app they belong to)

struct AppUse: Identifiable {
    var id: String { path }
    let path: String, name: String
    var cpu = 0.0, memory = 0.0
}

func appUsage() -> [AppUse] {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/ps")
    p.arguments = ["-Axwwo", "pid=,pcpu=,rss=,comm="]
    p.standardOutput = pipe
    guard (try? p.run()) != nil else { return [] }
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
    var out: [String: AppUse] = [:]
    for line in text.split(separator: "\n") {
        let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
        guard f.count == 4, let pid = Int32(f[0]), let cpu = Double(f[1]), let rss = Double(f[2]) else { continue }
        let comm = String(f[3]).trimmingCharacters(in: .whitespaces)
        var path = comm, name = (comm as NSString).lastPathComponent
        if let r = comm.range(of: ".app/") {
            path = String(comm[..<r.lowerBound]) + ".app"
            name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        } else if comm.contains("Virtualization.VirtualMachine") { name = "Virtual machine" }
        var ru = rusage_info_v4(), bytes = rss * 1024
        let ok = withUnsafeMutablePointer(to: &ru) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        if ok == 0 { bytes = Double(ru.ri_phys_footprint) }     // same figure Activity Monitor shows
        var a = out[path] ?? AppUse(path: path, name: name)
        a.cpu += cpu / 100 / cores; a.memory += bytes
        out[path] = a
    }
    return Array(out.values)
}
