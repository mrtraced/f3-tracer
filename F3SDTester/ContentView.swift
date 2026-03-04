// ContentView.swift
// Main UI — multi-tab test sessions, drop zone, controls, progress, log, results

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Tab Model

struct TestSession: Identifiable {
    let id = UUID()
    let runner: F3Runner
    var label: String

    @MainActor init(label: String) {
        self.runner = F3Runner()
        self.label = label
    }
}

// MARK: - Root View (Tab Manager)

struct ContentView: View {
    @State private var sessions: [TestSession] = [TestSession(label: "Card 1")]
    @State private var selectedSessionID: UUID?
    @State private var f3InstalledChecked = false

    var body: some View {
        VStack(spacing: 0) {
            // Tab bar
            HStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(sessions) { session in
                            TabButton(
                                label: session.label,
                                phase: session.runner.phase,
                                isSelected: selectedSessionID == session.id,
                                onSelect: { selectedSessionID = session.id },
                                onClose: sessions.count > 1 ? { removeSession(session.id) } : nil
                            )
                        }
                    }
                    .padding(.leading, 12)
                }

                Spacer()

                // Add tab button
                Button(action: addSession) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New test session")
                .padding(.trailing, 12)
            }
            .frame(height: 36)
            .background(Color.black.opacity(0.08))

            Divider()

            // Active session
            if let session = sessions.first(where: { $0.id == selectedSessionID }) {
                SessionView(runner: session.runner)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            selectedSessionID = sessions.first?.id
            // Check f3 once on launch, share result across sessions
            if !f3InstalledChecked {
                sessions.first?.runner.checkF3Installation()
                f3InstalledChecked = true
            }
        }
    }

    private func addSession() {
        let n = sessions.count + 1
        let session = TestSession(label: "Card \(n)")
        // Inherit f3 install status from an existing session
        if let existing = sessions.first {
            session.runner.f3Installed = existing.runner.f3Installed
        }
        session.runner.checkF3Installation()
        sessions.append(session)
        selectedSessionID = session.id
    }

    private func removeSession(_ id: UUID) {
        // Stop any running test before removing
        if let session = sessions.first(where: { $0.id == id }), session.runner.isRunning {
            session.runner.stop()
        }
        sessions.removeAll { $0.id == id }
        if selectedSessionID == id {
            selectedSessionID = sessions.first?.id
        }
    }
}

// MARK: - Tab Button

struct TabButton: View {
    let label: String
    let phase: TestPhase
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            // Phase dot
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)

            Text(label)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)

            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
    }

    private var dotColor: Color {
        switch phase {
        case .writing: return .purple
        case .reading: return .green
        case .done: return .green
        case .error: return .red
        case .stopped: return .yellow
        default: return .gray.opacity(0.4)
        }
    }
}

// MARK: - Single Session View (the original ContentView body)

struct SessionView: View {
    @ObservedObject var runner: F3Runner
    @State private var showCleanupAlert = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("💾 F3 Tracer")
                        .font(.system(size: 18, weight: .bold))
                    Text("Full read/write integrity test via ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    + Text("[f3](https://github.com/AltraMayor/f3)")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
                Spacer()
                PhaseIndicator(phase: runner.phase)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider()

            // Top row: drop zone + controls (fixed height, doesn't scroll)
            HStack(alignment: .top, spacing: 16) {
                VolumeDropZone(path: $runner.targetPath)
                    .frame(maxWidth: .infinity)
                ControlsPanel(runner: runner, showCleanupAlert: $showCleanupAlert)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            // Warning
            if !runner.targetPath.isEmpty && runner.phase == .idle {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text("f3write is destructive — it fills the card with test files. Back up data first.")
                        .font(.caption)
                        .foregroundStyle(.yellow)
                }
                .padding(10)
                .background(.yellow.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }

            // Progress
            if runner.phase == .writing || runner.phase == .reading {
                ProgressPanel(runner: runner)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }

            // Results
            if let results = runner.results {
                ResultsPanel(results: results)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }

            // Log — fills ALL remaining vertical space
            LogPanel(runner: runner)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxHeight: .infinity)
        }
        .alert("Remove Test Files?", isPresented: $showCleanupAlert) {
            Button("Delete .h2w files", role: .destructive) {
                runner.removeTestFiles()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will delete all .h2w test files from \(runner.targetPath).")
        }
    }
}

// MARK: - Phase Indicator

struct PhaseIndicator: View {
    let phase: TestPhase

    private static let dotInfo: [(label: String, quote: String, image: String)] = [
        ("Preflight",  "TEA. EARL GREY.\nHOT.",                        "picard-happy"),
        ("Writing",    "MAKE IT SO.",                                   "picard-point"),
        ("Reading",    "A SINGLE DATA IS\nA CURIOSITY…",               "picard-getty"),
        ("Done",       "THERE ARE\nFOUR LIGHTS!",                      "picard-yay"),
    ]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { i in
                PhaseDot(
                    active: isDotActive(i),
                    done: isDotDone(i),
                    label: Self.dotInfo[i].label,
                    quote: Self.dotInfo[i].quote,
                    imageName: Self.dotInfo[i].image
                )
            }
        }
    }

    private var phaseIndex: Int {
        switch phase {
        case .idle: return 0
        case .preflight: return 0
        case .writing: return 1
        case .reading: return 2
        case .done: return 4
        case .stopped, .error: return -1
        }
    }

    private func isDotActive(_ i: Int) -> Bool {
        switch i {
        case 0: return phase == .preflight
        case 1: return phase == .writing
        case 2: return phase == .reading
        case 3: return phase == .done
        default: return false
        }
    }

    private func isDotDone(_ i: Int) -> Bool {
        i < phaseIndex
    }
}

struct PhaseDot: View {
    let active: Bool
    let done: Bool
    let label: String
    let quote: String
    let imageName: String
    @State private var isHovered = false

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(active ? Color.green : done ? Color.purple : Color.gray.opacity(0.2))
            .frame(width: 24, height: 4)
            // Pad the hit target so it's not pixel-hunting
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovered = hovering
            }
            .popover(isPresented: $isHovered, arrowEdge: .bottom) {
                VStack(spacing: 4) {
                    if let url = Bundle.main.url(forResource: imageName, withExtension: "png"),
                       let img = NSImage(contentsOf: url) {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 120)
                    }
                    Text(quote)
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .multilineTextAlignment(.center)
                    Text(label)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .padding(10)
                .frame(width: 150)
            }
    }
}

// MARK: - Volume Drop Zone

struct VolumeDropZone: View {
    @Binding var path: String
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 12) {
            Text("TARGET VOLUME")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            // Drop area
            VStack(spacing: 8) {
                if path.isEmpty {
                    Image(systemName: "externaldrive.badge.plus")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("Drop a volume here or type path below")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "externaldrive.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.green)
                    Text(path)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.green)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 90)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(
                        path.isEmpty ? (isTargeted ? Color.green : Color.gray.opacity(0.3)) : Color.green.opacity(0.5),
                        style: path.isEmpty ? StrokeStyle(lineWidth: 2, dash: [6]) : StrokeStyle(lineWidth: 2)
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(isTargeted ? Color.green.opacity(0.05) : Color.clear)
                    )
            )
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
                handleDrop(providers)
            }

            // Manual path input
            TextField("/Volumes/MY_SD_CARD", text: $path)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))

            // Quick volume buttons
            VolumeButtons(path: $path)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
            if let data = data as? Data,
               let url = URL(dataRepresentation: data, relativeTo: nil) {
                DispatchQueue.main.async {
                    path = url.path
                }
            }
        }
        return true
    }
}

struct VolumeButtons: View {
    @Binding var path: String
    @State private var normalVolumes: [String] = []
    @State private var hiddenVolumes: [String] = []
    @State private var showHidden = false

    // Volumes to hide behind the "…" button
    private static let hiddenPatterns: [String] = [
        "Time Machine",
        "Backups",
        "com.apple.TimeMachine",
        "Recovery",
        "Preboot",
        "VM",
        "Update",
        "Macintosh HD",
        ".timemachine",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(normalVolumes, id: \.self) { vol in
                        volumeChip(vol)
                    }

                    if !hiddenVolumes.isEmpty {
                        Button(action: { withAnimation(.easeInOut(duration: 0.2)) { showHidden.toggle() } }) {
                            Text(showHidden ? "◂" : "…")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 20)
                                .background(
                                    Capsule()
                                        .fill(Color.gray.opacity(0.1))
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Show \(hiddenVolumes.count) hidden volume(s) (Time Machine, backups, etc.)")
                    }

                    if showHidden {
                        ForEach(hiddenVolumes, id: \.self) { vol in
                            volumeChip(vol, dimmed: true)
                        }
                    }
                }
            }
        }
        .onAppear { refreshVolumes() }
    }

    private func volumeChip(_ vol: String, dimmed: Bool = false) -> some View {
        Button(action: { path = "/Volumes/\(vol)" }) {
            Text(vol)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(dimmed ? .secondary : .primary)
                .background(
                    Capsule()
                        .fill(path == "/Volumes/\(vol)" ? Color.green.opacity(0.2) :
                              dimmed ? Color.gray.opacity(0.05) : Color.gray.opacity(0.1))
                )
        }
        .buttonStyle(.plain)
    }

    private func refreshVolumes() {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(atPath: "/Volumes") else { return }

        let all = contents.filter { !$0.hasPrefix(".") }.sorted()
        var normal: [String] = []
        var hidden: [String] = []

        for vol in all {
            let lowered = vol.lowercased()
            let isHidden = Self.hiddenPatterns.contains { lowered.contains($0.lowercased()) }
                || isTimeMachineVolume(vol)

            if isHidden {
                hidden.append(vol)
            } else {
                normal.append(vol)
            }
        }

        normalVolumes = normal
        hiddenVolumes = hidden
    }

    /// Check if a volume is a Time Machine local snapshot or backup disk
    private func isTimeMachineVolume(_ name: String) -> Bool {
        let fullPath = "/Volumes/\(name)"
        // Time Machine backup disks contain a "Backups.backupdb" folder
        let fm = FileManager.default
        if fm.fileExists(atPath: "\(fullPath)/Backups.backupdb") { return true }
        if fm.fileExists(atPath: "\(fullPath)/.com.apple.timemachine.supported") { return true }
        // APFS TM local snapshots often have "- Data" or ".timemachine" in the name
        if name.contains(".timemachine") || name.contains("com.apple.TimeMachine") { return true }
        return false
    }
}

// MARK: - Controls Panel

struct ControlsPanel: View {
    @ObservedObject var runner: F3Runner
    @Binding var showCleanupAlert: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Prerequisites
            Text("PREREQUISITES")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                PrereqRow(label: "f3 installed", status: runner.f3Installed)
                PrereqRow(label: "Volume exists", status: runner.volumeValid)
                PrereqRow(label: "Volume writable", status: runner.volumeWritable)
            }

            Button("Check Prerequisites") {
                runner.checkPrerequisites()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(runner.targetPath.isEmpty || runner.isRunning)

            Divider()

            // Actions
            Text("ACTIONS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button(action: { runner.startFullTest() }) {
                    Label("Start Full Test", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(!runner.canStart)

                Button(action: { runner.stop() }) {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(!runner.isRunning)
            }
            .controlSize(.small)

            HStack(spacing: 8) {
                Button("Write Only") { runner.startWriteOnly() }
                    .disabled(!runner.canStart)
                Button("Read Only") { runner.startReadOnly() }
                    .disabled(!runner.canStart)
                Button("Clean Up") { showCleanupAlert = true }
                    .disabled(runner.targetPath.isEmpty || runner.isRunning)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}

struct PrereqRow: View {
    let label: String
    let status: Bool?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: status == true ? "checkmark.circle.fill" :
                    status == false ? "xmark.circle.fill" : "circle")
                .foregroundStyle(status == true ? .green : status == false ? .red : .secondary)
                .font(.system(size: 12))
            Text(label)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(status == nil ? .secondary : .primary)
        }
    }
}

// MARK: - Progress Panel

struct ProgressPanel: View {
    @ObservedObject var runner: F3Runner

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(runner.phase.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(String(format: "%.1f%%", runner.progress * 100))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(.green)
            }

            AquaProgressBar(
                value: runner.progress,
                tintColor: runner.phase == .writing ? .purple : .green
            )

            HStack(spacing: 16) {
                Label(runner.currentSpeed, systemImage: "gauge.medium")
                Label("File \(runner.currentFile)/\(runner.totalFiles)", systemImage: "doc")
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}

// MARK: - Aqua Shimmer Progress Bar

struct AquaProgressBar: View {
    let value: Double
    let tintColor: Color
    @State private var shimmerOffset: CGFloat = -1.0

    var body: some View {
        GeometryReader { geo in
            let trackWidth = geo.size.width
            let fillWidth = trackWidth * CGFloat(min(max(value, 0), 1))

            ZStack(alignment: .leading) {
                // Track
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.black.opacity(0.2))

                // Filled portion with aqua gradient
                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        LinearGradient(
                            colors: [
                                tintColor.opacity(0.6),
                                tintColor,
                                tintColor.opacity(0.8),
                                tintColor,
                                tintColor.opacity(0.6),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: fillWidth)
                    .overlay(
                        // Shimmer highlight that sweeps across
                        RoundedRectangle(cornerRadius: 5)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        .white.opacity(0.0),
                                        .white.opacity(0.35),
                                        .white.opacity(0.5),
                                        .white.opacity(0.35),
                                        .white.opacity(0.0),
                                        .clear,
                                    ],
                                    startPoint: UnitPoint(x: shimmerOffset - 0.3, y: 0.5),
                                    endPoint: UnitPoint(x: shimmerOffset + 0.3, y: 0.5)
                                )
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    )
                    .overlay(
                        // Top gloss (aqua bubble effect)
                        VStack(spacing: 0) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(
                                    LinearGradient(
                                        colors: [.white.opacity(0.45), .white.opacity(0.0)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: 5)
                                .padding(.horizontal, 1)
                                .padding(.top, 1)
                            Spacer()
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    )
                    .animation(.easeInOut(duration: 0.3), value: value)
            }
        }
        .frame(height: 12)
        .onAppear {
            withAnimation(
                .linear(duration: 1.8)
                .repeatForever(autoreverses: false)
            ) {
                shimmerOffset = 2.0
            }
        }
    }
}

// MARK: - Results Panel

struct ResultsPanel: View {
    let results: F3Results

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RESULTS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            // Grid of stats
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                StatCard(
                    value: results.passed ? "✅ PASS" : "❌ FAIL",
                    label: "Verdict",
                    color: results.passed ? .green : .red
                )
                StatCard(value: results.dataOk.isEmpty ? "—" : results.dataOk, label: "Data OK", color: .green)
                StatCard(
                    value: results.dataLost.isEmpty ? "0" : results.dataLost,
                    label: "Data Lost",
                    color: results.sectorsBad > 0 ? .red : .green
                )
                StatCard(value: results.writeSpeed.isEmpty ? "—" : results.writeSpeed, label: "Write Speed", color: .primary)
                StatCard(value: results.readSpeed.isEmpty ? "—" : results.readSpeed, label: "Read Speed", color: .primary)
                StatCard(
                    value: "\(results.badFiles.count)",
                    label: "Bad Regions",
                    color: results.badFiles.isEmpty ? .green : .red
                )
            }

            // Bad file details
            if !results.badFiles.isEmpty {
                Divider()
                Text("BAD SECTOR LOG")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.red)

                ForEach(results.badFiles) { entry in
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.system(size: 10))
                        Text("\(entry.fileName): \(entry.corrupted) corrupted, \(entry.changed) changed, \(entry.overwritten) overwritten")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}

struct StatCard: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.black.opacity(0.15))
        )
    }
}

// MARK: - Log Panel

struct LogPanel: View {
    @ObservedObject var runner: F3Runner
    @State private var autoScroll = true

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                Text("LIVE OUTPUT")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("Auto-scroll", isOn: $autoScroll)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                Button(action: { runner.clearLog() }) {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Button(action: { exportLogToFile() }) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.1))

            // Log content
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(runner.logEntries) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(timeString(entry.timestamp))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary.opacity(0.5))
                                    .frame(width: 55, alignment: .leading)
                                Text(entry.text)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(logColor(entry.level))
                                    .textSelection(.enabled)
                            }
                            .id(entry.id)
                        }
                    }
                    .padding(12)
                }
                .onChange(of: runner.logEntries.count) { _, _ in
                    if autoScroll, let last = runner.logEntries.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .background(Color.black.opacity(0.85))
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.gray.opacity(0.15))
        )
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }

    private func logColor(_ level: LogEntry.LogLevel) -> Color {
        switch level {
        case .info: return .secondary
        case .ok: return .green
        case .warn: return .yellow
        case .error: return .red
        case .cmd: return .purple
        }
    }

    private func exportLogToFile() {
        let text = runner.exportLog()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let ts = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "f3-test-\(ts).log"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                try? text.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ContentView()
        .frame(width: 780, height: 700)
}
