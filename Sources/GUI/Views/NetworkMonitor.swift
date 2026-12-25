import SwiftUI
import MapKit
import AppKit

struct NetworkMonitorView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HelperBanner()
            MonitorDashboard(live: state.helperConnected ? state.monitor.snapshot : nil)
        }
        .background(PSTheme.bgPrimary)
        .preferredColorScheme(.dark)
    }
}

struct MonitorDashboard: View {
    let live: MonitorSnapshot?
    @State private var paused: MonitorSnapshot?
    @State private var filter = MonitorFilter()
    @State private var selectedID: UUID?
    @State private var showMap = false
    @FocusState private var searchFocused: Bool

    private var snapshot: MonitorSnapshot? { paused ?? live }

    var body: some View {
        let all = snapshot?.connections ?? []
        let rows = filter.apply(to: all)
        HStack(spacing: 0) {
            sidebar(total: all.count)
                .frame(width: 212)
                .background(PSTheme.bgSidebar)
            Divider()
            VStack(spacing: 0) {
                toolbar(rows: rows, total: all.count)
                Divider()
                results(rows)
            }
            .frame(minWidth: 350, maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            summary(rows)
                .frame(width: 258)
                .background(PSTheme.bgSecondary)
        }
        .onChange(of: rows.map(\.id)) { ids in
            if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
        }
    }

    private func sidebar(total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connections by process").font(.headline)
                .padding(.horizontal, 14).padding(.top, 16)
            ScrollView {
                LazyVStack(spacing: 2) {
                    processButton("All processes", id: nil, count: total)
                    ForEach(snapshot?.processes ?? []) { group in
                        processButton(group.name, id: group.id, count: group.count)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func processButton(_ title: String, id: String?, count: Int) -> some View {
        let selected = id == filter.processID
        return Button {
            filter.processID = selected ? nil : id
        } label: {
            HStack(spacing: 8) {
                Image(systemName: id == nil ? "square.grid.2x2" : "app")
                    .foregroundColor(selected ? PSTheme.accent : PSTheme.textSecondary)
                    .frame(width: 16)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text(count, format: .number).monospacedDigit().foregroundColor(PSTheme.textSecondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(selected ? PSTheme.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count) connections")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(id ?? "Show all processes")
    }

    private func toolbar(rows: [Connection], total: Int) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("Connections").font(.title2.bold())
                Text("\(rows.count) of \(total)").monospacedDigit().foregroundColor(PSTheme.textSecondary)
                Spacer(minLength: 0)
                if #available(macOS 14.0, *), rows.contains(where: { $0.latitude != nil && $0.longitude != nil }) {
                    Button(showMap ? "List" : "Map") { showMap.toggle() }
                }
                Button {
                    paused = paused == nil ? live : nil
                } label: {
                    Label(paused == nil ? "Pause" : "Resume", systemImage: paused == nil ? "pause.fill" : "play.fill")
                }
                .disabled(snapshot == nil)
                .help("Freeze or resume the display. Monitoring continues in the background.")
            }
            HStack(spacing: 6) {
                Button { searchFocused = true } label: {
                    Image(systemName: "magnifyingglass").foregroundColor(PSTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("f")
                .accessibilityLabel("Find connections")
                TextField("Process, host, IP, PID or port", text: $filter.query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .help("Combine search terms with spaces. Numbers match exact ports or process IDs.")
                if filter.isFiltering {
                    Button("Clear filters") { clearFilters() }
                        .buttonStyle(.link)
                }
            }
            .padding(8)
            .background(PSTheme.bgTertiary, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Picker("Protocol", selection: $filter.transport) {
                    ForEach(MonitorFilter.Transport.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 160)
                Spacer()
                Picker("Sort by", selection: $filter.order) {
                    ForEach(MonitorFilter.Order.allCases, id: \.self) { Text($0.rawValue) }
                }
                .labelsHidden().frame(width: 137)
            }
        }
        .padding(14)
    }

    private func clearFilters() {
        filter = MonitorFilter(order: filter.order)
    }

    @ViewBuilder private func results(_ rows: [Connection]) -> some View {
        if rows.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: filter.isFiltering ? "magnifyingglass" : "network")
                    .font(.largeTitle).foregroundColor(PSTheme.textSecondary)
                if snapshot == nil {
                    Text("Waiting for a connection snapshot")
                } else if filter.isFiltering {
                    Text("No matching connections").font(.headline)
                    Button("Clear filters") { clearFilters() }
                } else {
                    Text("No connections observed")
                    if paused != nil { Text("Resume to see new activity.").foregroundColor(PSTheme.textSecondary) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if #available(macOS 14.0, *), showMap,
                  rows.contains(where: { $0.latitude != nil && $0.longitude != nil }) {
            ConnectionMapPane(connections: rows.filter { $0.latitude != nil && $0.longitude != nil })
        } else {
            List(rows, selection: $selectedID) { row in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.monitorEndpoint).font(.system(.body, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                        Text("\(row.monitorProcessName)  ·  PID \(String(row.pid))")
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(row.protocolName.uppercased()).font(.caption.bold())
                        Text(row.firstSeen, format: .dateTime.hour().minute().second()).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 5)
                .help("\(row.monitorEndpoint) • First seen \(row.firstSeen.formatted())")
                .tag(row.id)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func summary(_ rows: [Connection]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let snapshot {
                    HStack {
                        PSChip(paused == nil ? "Connections" : "Paused",
                               color: paused == nil ? PSTheme.accentBlue : PSTheme.accentYellow,
                               icon: paused == nil ? "clock" : "pause.fill")
                        Spacer()
                        Text(snapshot.capturedAt, format: .dateTime.hour().minute().second()).monospacedDigit()
                    }
                    .help("Time of the last connection snapshot")
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Mac traffic").font(.headline)
                            Spacer()
                            if let traffic = snapshot.traffic {
                                Text(traffic.timestamp, format: .dateTime.hour().minute().second()).monospacedDigit()
                                    .help("Time of the last traffic sample")
                            }
                        }
                        if let traffic = snapshot.traffic {
                            rate("Download", value: traffic.bytesIn, icon: "arrow.down", color: PSTheme.trafficIn)
                            rate("Upload", value: traffic.bytesOut, icon: "arrow.up", color: PSTheme.trafficOut)
                        } else {
                            Text(paused == nil ? "Waiting for a traffic sample" : "No traffic sample at pause")
                                .foregroundColor(PSTheme.textSecondary)
                        }
                    }
                    Divider()
                }
                if let row = rows.first(where: { $0.id == selectedID }) {
                    inspector(row)
                } else {
                    Text("Connections by destination").font(.headline)
                    let hosts = MonitorSnapshot.topDestinations(in: rows)
                    ForEach(hosts.prefix(6), id: \.host) { item in
                        HStack {
                            Text(item.host).lineLimit(1).truncationMode(.middle).help(item.host)
                            Spacer()
                            Text(item.count, format: .number).monospacedDigit()
                        }
                    }
                    Text("Select a connection to inspect its endpoints and process.")
                        .foregroundColor(PSTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    private func rate(_ title: String, value: Int64, icon: String, color: Color) -> some View {
        HStack {
            Image(systemName: icon).foregroundColor(color)
            Text(title).foregroundColor(PSTheme.textSecondary)
            Spacer()
            Text(PSFormat.bytesPerSec(value)).monospacedDigit()
        }
    }

    private func inspector(_ row: Connection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Connection details").font(.headline)
                Spacer()
                Button { selectedID = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel("Close connection details")
            }
            detail("Destination", row.monitorEndpoint)
            if !row.remoteIP.isEmpty, row.remoteIP != row.monitorHost { detail("Remote IP", row.remoteIP) }
            detail("Process", "\(row.monitorProcessName) (PID \(row.pid))")
            if !row.processPath.isEmpty { detail("Executable", row.processPath) }
            if let bundle = row.processBundleId, !bundle.isEmpty { detail("Bundle ID", bundle) }
            if row.localPort > 0 { detail("Local port", String(row.localPort)) }
            detail("Protocol", row.protocolName.uppercased())
            detail("First seen", row.firstSeen.formatted(date: .abbreviated, time: .standard))
            detail("Last seen", row.lastSeen.formatted(date: .abbreviated, time: .standard))
        }
    }

    private func detail(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.callout).foregroundColor(PSTheme.textSecondary)
            Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct NodePin: View {
    let label: String
    var body: some View {
        VStack(spacing: 4) {
            Text(label).font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .foregroundColor(.white)
                .background(Color.black.opacity(0.55))
                .clipShape(Capsule())
            Circle().fill(Color.white.opacity(0.9))
                .frame(width: 10, height: 10)
                .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
        }
    }
}

@available(macOS 14.0, *)
private struct ConnectionMapPane: View {
    let connections: [Connection]
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: .init(latitude: 20, longitude: 0),
                           span: .init(latitudeDelta: 130, longitudeDelta: 360)))

    var body: some View {
        Map(position: $cameraPosition) {
            ForEach(connections) { c in
                Annotation(c.country ?? "?", coordinate: .init(latitude: c.latitude ?? 0, longitude: c.longitude ?? 0)) {
                    NodePin(label: c.country ?? c.remoteHost)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .colorScheme(.dark)
    }
}
