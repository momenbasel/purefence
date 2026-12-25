import Foundation

struct MonitorFeed {
    private var lastConnections: (rows: [Connection], capturedAt: Date)?
    var traffic: TrafficSample?

    mutating func updateConnections(_ rows: [Connection], at date: Date = Date()) {
        lastConnections = (rows, date)
    }

    var snapshot: MonitorSnapshot? {
        guard let lastConnections else { return nil }
        return MonitorSnapshot(connections: lastConnections.rows, capturedAt: lastConnections.capturedAt, traffic: traffic)
    }
}

struct MonitorSnapshot {
    let connections: [Connection]
    let capturedAt: Date
    let traffic: TrafficSample?

    struct ProcessGroup: Identifiable {
        let id: String
        let name: String
        let count: Int
    }

    struct Destination {
        let host: String
        let count: Int
    }

    static func topDestinations(in rows: [Connection]) -> [Destination] {
        var counts: [String: Int] = [:]
        for row in rows where !row.monitorHost.isEmpty { counts[row.monitorHost, default: 0] += 1 }
        let destinations = counts.map { Destination(host: $0.key, count: $0.value) }
        return destinations.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.host < $1.host
        }
    }

    var processes: [ProcessGroup] {
        Dictionary(grouping: connections, by: \.monitorProcessID).compactMap { id, rows in
            guard let first = rows.first else { return nil }
            return ProcessGroup(id: id, name: first.monitorProcessName, count: rows.count)
        }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.id < $1.id
        }
    }
}

struct MonitorFilter {
    enum Transport: String, CaseIterable {
        case all = "All", tcp = "TCP", udp = "UDP"
    }

    enum Order: String, CaseIterable {
        case newest = "Newest first", process = "Process", destination = "Destination", port = "Remote port"
    }

    var processID: String?
    var query = ""
    var transport = Transport.all
    var order = Order.newest

    var isFiltering: Bool {
        processID != nil || transport != .all || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func apply(to connections: [Connection]) -> [Connection] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace)
        return connections.filter { row in
            guard processID == nil || processID == row.monitorProcessID,
                  transport == .all || row.protocolName.uppercased() == transport.rawValue else { return false }
            guard !terms.isEmpty else { return true }
            let fields = [row.monitorProcessName, row.processPath, row.processBundleId ?? "",
                          row.remoteHost, row.remoteIP, row.monitorEndpoint, row.protocolName].map { $0.lowercased() }
            return terms.allSatisfy { term in
                if let number = Int(term) {
                    return number > 0 && (number == row.remotePort || number == row.localPort || number == row.pid)
                }
                return fields.contains { $0.contains(term) }
            }
        }.sorted { lhs, rhs in
            switch order {
            case .process where lhs.monitorProcessName != rhs.monitorProcessName:
                return lhs.monitorProcessName < rhs.monitorProcessName
            case .destination where lhs.monitorHost != rhs.monitorHost:
                return lhs.monitorHost < rhs.monitorHost
            case .port where lhs.remotePort != rhs.remotePort:
                return lhs.remotePort < rhs.remotePort
            default:
                if lhs.firstSeen != rhs.firstSeen { return lhs.firstSeen > rhs.firstSeen }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }
}

extension Connection {
    var monitorProcessID: String {
        if let bundle = processBundleId, !bundle.isEmpty { return "bundle:\(bundle)" }
        if !processPath.isEmpty { return "path:\(processPath)" }
        return "pid:\(pid):\(processName)"
    }

    var monitorProcessName: String {
        if !processName.isEmpty { return processName }
        if !processPath.isEmpty { return (processPath as NSString).lastPathComponent }
        if let bundle = processBundleId, !bundle.isEmpty { return bundle }
        return "PID \(pid)"
    }

    var monitorHost: String {
        remoteHost.isEmpty ? remoteIP : remoteHost
    }

    var monitorEndpoint: String {
        guard !monitorHost.isEmpty else { return "Unknown destination" }
        guard remotePort > 0 else { return monitorHost }
        let host = monitorHost.contains(":") && !monitorHost.hasPrefix("[") ? "[\(monitorHost)]" : monitorHost
        return "\(host):\(remotePort)"
    }
}
