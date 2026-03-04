// F3Runner.swift
// Manages f3write and f3read processes with real-time output parsing

import Foundation
import Combine

// MARK: - Data Models

struct F3Results {
    var dataOk: String = ""
    var dataLost: String = ""
    var writeSpeed: String = ""
    var readSpeed: String = ""
    var sectorsBad: Int = 0
    var badFiles: [BadFileEntry] = []
    var passed: Bool { sectorsBad == 0 && (dataLost.isEmpty || dataLost.contains("0.00") || dataLost.contains("0 Byte")) }
}

struct BadFileEntry: Identifiable {
    let id = UUID()
    let fileName: String
    let corrupted: Int
    let changed: Int
    let overwritten: Int
}

struct LogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let text: String
    let level: LogLevel

    enum LogLevel {
        case info, ok, warn, error, cmd

        var color: String {
            switch self {
            case .info: return "secondary"
            case .ok: return "green"
            case .warn: return "yellow"
            case .error: return "red"
            case .cmd: return "purple"
            }
        }
    }
}

enum TestPhase: String {
    case idle = "Idle"
    case preflight = "Checking prerequisites..."
    case writing = "Writing test data (f3write)..."
    case reading = "Verifying data (f3read)..."
    case done = "Complete"
    case stopped = "Stopped"
    case error = "Error"
}

// MARK: - F3Runner

@MainActor
final class F3Runner: ObservableObject {
    // State
    @Published var phase: TestPhase = .idle
    @Published var targetPath: String = ""
    @Published var progress: Double = 0
    @Published var currentFile: Int = 0
    @Published var totalFiles: Int = 0
    @Published var currentSpeed: String = "—"
    @Published var currentEta: String = "—"
    @Published var logEntries: [LogEntry] = []
    @Published var results: F3Results?
    @Published var f3Installed: Bool? = nil
    @Published var volumeValid: Bool? = nil
    @Published var volumeWritable: Bool? = nil
    @Published var isRunning: Bool = false

    private var process: Process?
    private var startTime: Date?
    private var writeStartTime: Date?
    private var readStartTime: Date?
    private var writeDuration: TimeInterval = 0
    private var readDuration: TimeInterval = 0
    private var pathObserver: AnyCancellable?

    // Accumulated f3read output for parsing
    private var f3readLines: [String] = []

    init() {
        // Auto-recheck volume prereqs whenever targetPath changes
        pathObserver = $targetPath
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .removeDuplicates()
            .sink { [weak self] newPath in
                guard !newPath.isEmpty else { return }
                Task { @MainActor [weak self] in
                    self?.checkVolumePrereqs()
                }
            }
    }

    // MARK: - Auto-check on launch (f3 installation only — like macOS permissions dialog)
    func checkF3Installation() {
        let f3Path = findExecutable("f3write")
        f3Installed = f3Path != nil
        if let path = f3Path {
            log("✓ f3 found: \(path)", level: .ok)
        } else {
            log("✗ f3 not installed", level: .error)
            log("  Install with: brew install f3", level: .cmd)
            log("  https://github.com/AltraMayor/f3", level: .info)
        }
        log("Select a volume to begin.", level: .info)
    }

    // Re-check volume-specific prereqs (called automatically when path changes)
    private func checkVolumePrereqs() {
        let path = targetPath
        guard !path.isEmpty else { return }
        let fm = FileManager.default
        volumeValid = fm.fileExists(atPath: path)
        volumeWritable = fm.isWritableFile(atPath: path)

        if volumeValid == true {
            log("✓ Volume exists: \(path)", level: .ok)
            if let attrs = try? fm.attributesOfFileSystem(forPath: path),
               let freeSize = attrs[.systemFreeSize] as? Int64 {
                let gb = Double(freeSize) / 1_073_741_824
                log(String(format: "  Free space: %.2f GB", gb), level: .info)
                totalFiles = max(1, Int(gb))
            }
        } else {
            log("✗ Volume not found: \(path)", level: .error)
        }

        if volumeWritable == true {
            log("✓ Volume is writable", level: .ok)
        } else if volumeValid == true {
            log("✗ Volume is read-only", level: .error)
        }
    }

    // MARK: - Logging

    func log(_ text: String, level: LogEntry.LogLevel = .info) {
        let entry = LogEntry(timestamp: Date(), text: text, level: level)
        logEntries.append(entry)
    }

    func clearLog() {
        logEntries.removeAll()
    }

    // MARK: - Prerequisite Checks

    func checkPrerequisites() {
        phase = .preflight
        log("── Prerequisite Check ──", level: .info)

        // Check f3 installed
        let f3Path = findExecutable("f3write")
        f3Installed = f3Path != nil
        if let path = f3Path {
            log("✓ f3 found: \(path)", level: .ok)
        } else {
            log("✗ f3 not found. Install with: brew install f3", level: .error)
        }

        // Check volume
        let path = targetPath
        if !path.isEmpty {
            let fm = FileManager.default
            volumeValid = fm.fileExists(atPath: path)
            volumeWritable = fm.isWritableFile(atPath: path)

            if volumeValid == true {
                log("✓ Volume exists: \(path)", level: .ok)
            } else {
                log("✗ Volume not found: \(path)", level: .error)
            }

            if volumeWritable == true {
                log("✓ Volume is writable", level: .ok)
            } else if volumeValid == true {
                log("✗ Volume is not writable", level: .error)
            }

            // Show volume info
            if volumeValid == true {
                if let attrs = try? fm.attributesOfFileSystem(forPath: path) {
                    if let freeSize = attrs[.systemFreeSize] as? Int64 {
                        let gb = Double(freeSize) / 1_073_741_824
                        log(String(format: "  Free space: %.2f GB", gb), level: .info)
                        totalFiles = max(1, Int(gb))
                    }
                }
            }
        } else {
            volumeValid = false
            volumeWritable = false
            log("✗ No target path specified", level: .error)
        }

        phase = .idle
    }

    var canStart: Bool {
        f3Installed == true && volumeValid == true && volumeWritable == true && !isRunning
    }

    // MARK: - Find f3 binary

    private func findExecutable(_ name: String) -> String? {
        // Check common Homebrew paths
        let paths = [
            "/opt/homebrew/bin/\(name)",    // Apple Silicon
            "/usr/local/bin/\(name)",        // Intel
            "/opt/local/bin/\(name)",        // MacPorts
        ]
        for p in paths {
            if FileManager.default.isExecutableFile(atPath: p) {
                return p
            }
        }
        // Try `which`
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        task.arguments = [name]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let result = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return result?.isEmpty == false ? result : nil
    }

    private func f3Path(_ tool: String) -> String {
        return findExecutable(tool) ?? "/opt/homebrew/bin/\(tool)"
    }

    // MARK: - Run Full Test

    func startFullTest() {
        guard canStart else { return }

        isRunning = true
        results = nil
        f3readLines = []
        startTime = Date()

        log("")
        log("══════════════════════════════════════", level: .info)
        log("  f3 FULL TEST — \(formattedDate())", level: .info)
        log("  Target: \(targetPath)", level: .info)
        log("══════════════════════════════════════", level: .info)
        log("")

        Task {
            // Phase 1: f3write
            let writeOk = await runF3Write()

            if !writeOk {
                if phase == .stopped {
                    log("Test stopped during write phase.", level: .warn)
                } else {
                    log("f3write failed. Aborting.", level: .error)
                    phase = .error
                }
                isRunning = false
                return
            }

            // Phase 2: f3read
            let readOk = await runF3Read()

            if !readOk && phase != .stopped {
                log("f3read failed.", level: .error)
                phase = .error
            }

            // Parse and show results
            parseResults()

            if phase != .stopped {
                phase = .done
            }
            isRunning = false
        }
    }

    func startWriteOnly() {
        guard canStart else { return }
        isRunning = true
        results = nil
        startTime = Date()

        Task {
            let ok = await runF3Write()
            if !ok && phase != .stopped {
                phase = .error
            } else if phase != .stopped {
                phase = .done
                log("f3write complete. Run 'Read Only' to verify.", level: .ok)
            }
            isRunning = false
        }
    }

    func startReadOnly() {
        guard canStart else { return }
        isRunning = true
        results = nil
        f3readLines = []
        startTime = Date()

        Task {
            let ok = await runF3Read()
            if ok || phase == .stopped {
                parseResults()
            }
            if phase != .stopped {
                phase = .done
            }
            isRunning = false
        }
    }

    // MARK: - f3write

    private func runF3Write() async -> Bool {
        phase = .writing
        progress = 0
        currentFile = 0
        writeStartTime = Date()

        log("── PHASE 1: f3write ──", level: .ok)
        log("Filling \(targetPath) with test data...", level: .info)
        log("")

        let execPath = f3Path("f3write")

        return await withCheckedContinuation { continuation in
            let task = Process()
            let pipe = Pipe()

            task.executableURL = URL(fileURLWithPath: execPath)
            task.arguments = [targetPath]
            task.standardOutput = pipe
            task.standardError = pipe
            task.environment = ProcessInfo.processInfo.environment

            self.process = task

            // Read output line by line
            let handle = pipe.fileHandleForReading
            handle.readabilityHandler = { [weak self] fh in
                let data = fh.availableData
                guard !data.isEmpty else { return }
                if let str = String(data: data, encoding: .utf8) {
                    Task { @MainActor [weak self] in
                        self?.handleWriteOutput(str)
                    }
                }
            }

            task.terminationHandler = { [weak self] proc in
                handle.readabilityHandler = nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.writeDuration = Date().timeIntervalSince(self.writeStartTime ?? Date())
                    self.process = nil
                    if proc.terminationStatus == 0 {
                        self.log("")
                        self.log(String(format: "✓ f3write complete (%.0fs)", self.writeDuration), level: .ok)
                        continuation.resume(returning: true)
                    } else if self.phase == .stopped {
                        continuation.resume(returning: false)
                    } else {
                        self.log("f3write exited with code \(proc.terminationStatus)", level: .error)
                        continuation.resume(returning: false)
                    }
                }
            }

            do {
                try task.run()
            } catch {
                Task { @MainActor in
                    self.log("Failed to launch f3write: \(error.localizedDescription)", level: .error)
                    self.process = nil
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func handleWriteOutput(_ text: String) {
        let lines = text.components(separatedBy: .newlines)
        for line in lines where !line.isEmpty {
            // Parse "Free space: XX.XX GB"
            if line.contains("Free space:") {
                log(line, level: .info)
                if let match = line.range(of: #"([\d.]+)\s*GB"#, options: .regularExpression) {
                    if let gb = Double(line[match].replacingOccurrences(of: " GB", with: "")) {
                        totalFiles = max(1, Int(gb))
                    }
                }
            }
            // Parse "Creating file N.h2w ... XX.XX% -- YY.YY MB/s"
            else if line.contains("Creating file") {
                // Extract file number
                if let numMatch = line.range(of: #"(\d+)\.h2w"#, options: .regularExpression) {
                    let numStr = line[numMatch].replacingOccurrences(of: ".h2w", with: "")
                    if let num = Int(numStr) {
                        currentFile = num
                    }
                }

                // Extract percentage
                if let pctMatch = line.range(of: #"([\d.]+)%"#, options: .regularExpression) {
                    let pctStr = line[pctMatch].replacingOccurrences(of: "%", with: "")
                    if let pct = Double(pctStr) {
                        let fileProgress = pct / 100.0
                        let overallProgress = (Double(currentFile - 1) + fileProgress) / Double(max(1, totalFiles))
                        progress = min(1.0, overallProgress)
                    }
                }

                // Extract speed
                if let speedMatch = line.range(of: #"[\d.]+ [MKG]B/s"#, options: .regularExpression) {
                    currentSpeed = String(line[speedMatch])
                }

                // Log completed files
                if line.contains("OK!") {
                    log(line.trimmingCharacters(in: .whitespaces), level: .ok)
                    progress = Double(currentFile) / Double(max(1, totalFiles))
                }
            }
            // Parse average writing speed
            else if line.contains("Average writing speed:") {
                log(line, level: .info)
            }
            else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                log(line, level: .info)
            }
        }
    }

    // MARK: - f3read

    private func runF3Read() async -> Bool {
        phase = .reading
        progress = 0
        currentFile = 0
        readStartTime = Date()

        log("")
        log("── PHASE 2: f3read ──", level: .ok)
        log("Verifying data on \(targetPath)...", level: .info)
        log("")

        let execPath = f3Path("f3read")

        return await withCheckedContinuation { continuation in
            let task = Process()
            let pipe = Pipe()

            task.executableURL = URL(fileURLWithPath: execPath)
            task.arguments = [targetPath]
            task.standardOutput = pipe
            task.standardError = pipe
            task.environment = ProcessInfo.processInfo.environment

            self.process = task

            let handle = pipe.fileHandleForReading
            handle.readabilityHandler = { [weak self] fh in
                let data = fh.availableData
                guard !data.isEmpty else { return }
                if let str = String(data: data, encoding: .utf8) {
                    Task { @MainActor [weak self] in
                        self?.handleReadOutput(str)
                    }
                }
            }

            task.terminationHandler = { [weak self] proc in
                handle.readabilityHandler = nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.readDuration = Date().timeIntervalSince(self.readStartTime ?? Date())
                    self.process = nil
                    if proc.terminationStatus == 0 {
                        self.log("")
                        self.log(String(format: "✓ f3read complete (%.0fs)", self.readDuration), level: .ok)
                        continuation.resume(returning: true)
                    } else if self.phase == .stopped {
                        continuation.resume(returning: false)
                    } else {
                        self.log("f3read exited with code \(proc.terminationStatus)", level: .error)
                        continuation.resume(returning: false)
                    }
                }
            }

            do {
                try task.run()
            } catch {
                Task { @MainActor in
                    self.log("Failed to launch f3read: \(error.localizedDescription)", level: .error)
                    self.process = nil
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func handleReadOutput(_ text: String) {
        let lines = text.components(separatedBy: .newlines)
        for line in lines where !line.isEmpty {
            f3readLines.append(line)

            // Parse "Validating file N.h2w ... sectors"
            if line.contains("Validating file") {
                if let numMatch = line.range(of: #"(\d+)\.h2w"#, options: .regularExpression) {
                    let numStr = line[numMatch].replacingOccurrences(of: ".h2w", with: "")
                    if let num = Int(numStr) {
                        currentFile = num
                        progress = Double(num) / Double(max(1, totalFiles))
                    }
                }

                // Check for bad sectors in this line
                let pattern = #"(\d+)/\s*(\d+)/\s*(\d+)/\s*(\d+)"#
                if let match = line.range(of: pattern, options: .regularExpression) {
                    let matched = String(line[match])
                    let parts = matched.components(separatedBy: "/").map { $0.trimmingCharacters(in: .whitespaces) }
                    if parts.count == 4 {
                        let corrupted = Int(parts[1]) ?? 0
                        let changed = Int(parts[2]) ?? 0
                        let overwritten = Int(parts[3]) ?? 0
                        if corrupted + changed + overwritten > 0 {
                            log(line, level: .error)
                        } else {
                            log(line, level: .ok)
                        }
                    } else {
                        log(line, level: .info)
                    }
                } else {
                    log(line, level: .info)
                }
            }
            else if line.contains("Data OK:") || line.contains("Data LOST:") ||
                    line.contains("Average") {
                log(line, level: line.contains("LOST") && !line.contains("0.00") && !line.contains("0 Byte") ? .error : .ok)
            }
            else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                log(line, level: .info)
            }
        }
    }

    // MARK: - Parse Results

    private func parseResults() {
        var res = F3Results()

        for line in f3readLines {
            if line.contains("Data OK:") {
                res.dataOk = line.replacingOccurrences(of: ".*Data OK:\\s*", with: "", options: .regularExpression)
            }
            if line.contains("Data LOST:") {
                res.dataLost = line.replacingOccurrences(of: ".*Data LOST:\\s*", with: "", options: .regularExpression)
            }
            if line.contains("Average writing speed:") {
                res.writeSpeed = line.replacingOccurrences(of: ".*Average writing speed:\\s*", with: "", options: .regularExpression)
            }
            if line.contains("Average reading speed:") {
                res.readSpeed = line.replacingOccurrences(of: ".*Average reading speed:\\s*", with: "", options: .regularExpression)
            }

            // Parse per-file sectors
            if line.contains("Validating file") {
                let pattern = #"file (\d+)\.h2w.*?(\d+)/\s*(\d+)/\s*(\d+)/\s*(\d+)"#
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
                    let fileNum = String(line[Range(match.range(at: 1), in: line)!])
                    let corrupted = Int(String(line[Range(match.range(at: 3), in: line)!])) ?? 0
                    let changed = Int(String(line[Range(match.range(at: 4), in: line)!])) ?? 0
                    let overwritten = Int(String(line[Range(match.range(at: 5), in: line)!])) ?? 0

                    let bad = corrupted + changed + overwritten
                    if bad > 0 {
                        res.sectorsBad += bad
                        res.badFiles.append(BadFileEntry(
                            fileName: "\(fileNum).h2w",
                            corrupted: corrupted,
                            changed: changed,
                            overwritten: overwritten
                        ))
                    }
                }
            }
        }

        results = res

        log("")
        log("══════════════════════════════════════", level: .info)
        log("  RESULTS: \(res.passed ? "✅ PASS" : "❌ FAIL")", level: res.passed ? .ok : .error)
        log("  Data OK: \(res.dataOk)", level: .ok)
        if !res.dataLost.isEmpty {
            log("  Data LOST: \(res.dataLost)", level: res.sectorsBad > 0 ? .error : .ok)
        }
        log("  Bad sectors: \(res.sectorsBad)", level: res.sectorsBad > 0 ? .error : .ok)
        log("══════════════════════════════════════", level: .info)
    }

    // MARK: - Stop

    func stop() {
        phase = .stopped
        process?.terminate()
        process = nil
        log("")
        log("⛔ Test stopped by user.", level: .error)
        isRunning = false
    }

    // MARK: - Export Log

    func exportLog() -> String {
        logEntries.map { entry in
            let ts = formattedTime(entry.timestamp)
            return "[\(ts)] \(entry.text)"
        }.joined(separator: "\n")
    }

    // MARK: - Cleanup

    func removeTestFiles() {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(atPath: targetPath) else { return }
        var count = 0
        for file in contents where file.hasSuffix(".h2w") {
            let fullPath = (targetPath as NSString).appendingPathComponent(file)
            try? fm.removeItem(atPath: fullPath)
            count += 1
        }
        log("Removed \(count) test files (.h2w) from \(targetPath)", level: .ok)
    }

    // MARK: - Helpers

    private func formattedDate() -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f.string(from: Date())
    }

    private func formattedTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }
}
