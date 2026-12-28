import Foundation
import Darwin

enum WineProcessMonitor {
    private static let wineHostExecutables: Set<String> = [
        "wine",
        "wine64",
        "wine-preloader",
        "wine64-preloader",
        "wineserver",
        "wineloader",
        "wineloader2"
    ]

    private static let wineWindowsExecutables: Set<String> = [
        "explorer.exe",
        "plugplay.exe",
        "rpcss.exe",
        "services.exe",
        "start.exe",
        "svchost.exe",
        "winedevice.exe",
        "wineboot.exe"
    ]

    static func currentApplicationProcessCount() -> Int? {
        currentApplicationProcessIDs()?.count
    }

    static func waitForApplicationProcessExit(timeout: TimeInterval = 3) -> Int? {
        let deadline = Date().addingTimeInterval(timeout)

        while true {
            guard let processCount = currentApplicationProcessCount() else { return nil }
            if processCount == 0 || Date() >= deadline {
                return processCount
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    static func currentProcessIDs() -> Set<Int32>? {
        processIDs(applicationProcessesOnly: false)
    }

    static func currentApplicationProcessIDs() -> Set<Int32>? {
        processIDs(applicationProcessesOnly: true)
    }

    static func processIDs(inBottle bottle: URL) -> Set<Int32>? {
        var info = stat()
        guard stat(bottle.path, &info) == 0 else { return [] }
        let targetPrefix = bottle.resolvingSymlinksInPath().standardizedFileURL.path
        var matched: Set<Int32> = []

        // Primary match: inspect `ps eww` for explicit WINEPREFIX=<bottle> ownership.
        // Client Wine processes inherit WINEPREFIX in their environment even when they do
        // not hold a named open file inside wineserver's socket directory.
        let runtimeRoot = BundledWineRuntime.rootURL()?.path
        guard let envList = processListWithEnvironment() else { return nil }
        matched.formUnion(processIDs(
            inEnvironmentProcessList: envList,
            bottlePath: targetPrefix,
            runtimeRoot: runtimeRoot
        ))

        // Secondary match: catch wineserver and any processes holding open files inside
        // Wine's per-bottle `/.wine-<uid>/server-<dev>-<ino>` directory.
        var candidates = processIDs(in: envList, runtimeRoot: runtimeRoot)
        candidates.remove(ProcessInfo.processInfo.processIdentifier)
        if !candidates.isEmpty,
           let lsofResult = try? ProcessRunner.runWithBoundedOutput(
               executablePath: "/usr/sbin/lsof",
               arguments: ["-n", "-P", "-Fpn", "-p", candidates.sorted().map(String.init).joined(separator: ",")],
               timeout: 10
           ) {
            let device = UInt64(UInt32(bitPattern: info.st_dev))
            let folder = "/.wine-\(getuid())/server-\(String(device, radix: 16))-\(String(info.st_ino, radix: 16))"
            matched.formUnion(processIDs(inOpenFiles: lsofResult.stdout, serverFolder: folder))
        }

        matched.remove(ProcessInfo.processInfo.processIdentifier)
        return matched
    }

    /// Parses `ps eww -axo pid=,command=` output and returns Wine PIDs whose environment
    /// explicitly sets `WINEPREFIX=<bottlePath>` (normalized, trailing slash stripped).
    static func processIDs(
        inEnvironmentProcessList output: String,
        bottlePath: String,
        runtimeRoot: String?
    ) -> Set<Int32> {
        let normalizedTarget = bottlePath.hasSuffix("/") && bottlePath.count > 1
            ? String(bottlePath.dropLast())
            : bottlePath
        let normalizedRuntime = normalizedRuntimeRoot(runtimeRoot)
        // ps eww prints unquoted paths. Match the entire prefix and require the
        // next environment key or end of line, including for Application Support.
        guard !normalizedTarget.isEmpty else { return [] }
        let assignment = "WINEPREFIX=" + normalizedTarget
        let pattern = #"(?:^|\s)"# + NSRegularExpression.escapedPattern(for: assignment)
            + #"/?(?=$|\s+[A-Za-z_][A-Za-z0-9_]*=)"#
        guard let prefix = try? NSRegularExpression(pattern: pattern) else { return [] }
        return matchingProcessIDs(in: output) { commandAndEnv in
            // Avoid lowercasing and splitting unrelated processes and their environments.
            guard commandAndEnv.contains(assignment) else { return false }
            let lineText = String(commandAndEnv)
            guard let match = prefix.firstMatch(in: lineText, range: NSRange(lineText.startIndex..., in: lineText)),
                  let range = Range(match.range, in: lineText) else { return false }
            return isWineProcess(lineText[..<range.lowerBound], runtimeRoot: normalizedRuntime)
        }
    }

    static func processIDs(inOpenFiles output: String, serverFolder: String) -> Set<Int32> {
        var result: Set<Int32> = []
        var current: Int32?
        for line in output.split(whereSeparator: \.isNewline) {
            if line.first == "p" {
                current = Int32(line.dropFirst())
            } else if line.first == "n", let current,
                      line.hasSuffix(serverFolder) || line.contains(serverFolder + "/") {
                result.insert(current)
            }
        }
        return result
    }

    static func applicationProcessCount(inBottle bottle: URL) -> Int? {
        guard let bottlePIDs = processIDs(inBottle: bottle) else { return nil }
        guard !bottlePIDs.isEmpty else { return 0 }
        guard let appPIDs = currentApplicationProcessIDs() else { return nil }
        return bottlePIDs.intersection(appPIDs).count
    }

    private static func processListWithEnvironment() -> String? {
        guard let result = try? ProcessRunner.runWithBoundedOutput(
            executablePath: "/bin/ps",
            arguments: ["eww", "-axo", "pid=,command="],
            timeout: 5
        ), result.exitCode == 0 else {
            return nil
        }
        return result.stdout
    }

    private static func processList() -> String? {
        guard let result = try? ProcessRunner.runWithBoundedOutput(
            executablePath: "/bin/ps",
            arguments: ["-axo", "pid=,command="],
            timeout: 5
        ), result.exitCode == 0 else {
            return nil
        }
        return result.stdout
    }

    private static func processIDs(applicationProcessesOnly: Bool) -> Set<Int32>? {
        guard let list = processList() else {
            return nil
        }

        let runtimeRoot = BundledWineRuntime.rootURL()?.path
        return applicationProcessesOnly
            ? applicationProcessIDs(in: list, runtimeRoot: runtimeRoot)
            : processIDs(in: list, runtimeRoot: runtimeRoot)
    }

    static func processIDs(in processList: String, runtimeRoot: String?) -> Set<Int32> {
        let normalizedRuntime = normalizedRuntimeRoot(runtimeRoot)
        return matchingProcessIDs(in: processList) { command in
            isWineProcess(command, runtimeRoot: normalizedRuntime)
        }
    }

    static func applicationProcessIDs(in processList: String, runtimeRoot: String?) -> Set<Int32> {
        let normalizedRuntime = normalizedRuntimeRoot(runtimeRoot)
        return matchingProcessIDs(in: processList) { command in
            isWineProcess(command, runtimeRoot: normalizedRuntime)
                && isWineApplicationProcess(command)
        }
    }

    private static func matchingProcessIDs(
        in processList: String,
        where matches: (Substring) -> Bool
    ) -> Set<Int32> {
        var result: Set<Int32> = []
        for line in processList.split(whereSeparator: \Character.isNewline) {
            let fields = line.split(maxSplits: 1, whereSeparator: \Character.isWhitespace)
            guard fields.count == 2,
                  let processID = Int32(fields[0]) else {
                continue
            }

            if matches(fields[1]) {
                result.insert(processID)
            }
        }
        return result
    }

    private static func normalizedRuntimeRoot(_ runtimeRoot: String?) -> String? {
        runtimeRoot?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func isWineApplicationProcess(_ command: Substring) -> Bool {
        let executableNames = command
            .split { $0.isWhitespace || $0 == "\"" || $0 == "'" }
            .map { executableName($0) }
            .filter { $0.hasSuffix(".exe") }

        return executableNames.contains {
            !wineWindowsExecutables.contains($0) && $0 != "wowsilicon-audio.exe"
        }
    }

    private static func isWineProcess(_ command: Substring, runtimeRoot: String?) -> Bool {
        let firstToken = command.prefix(while: { !$0.isWhitespace })
        if !firstToken.isEmpty {
            let name = executableName(trimmingQuotes(firstToken))
            if wineHostExecutables.contains(name) || wineWindowsExecutables.contains(name) {
                return true
            }
        }

        if let runtimeRoot, !runtimeRoot.isEmpty,
           command.range(of: runtimeRoot, options: .caseInsensitive) != nil {
            return true
        }

        if command.range(of: "rosettax87", options: .caseInsensitive) != nil
            || command.range(of: "x87sidecar", options: .caseInsensitive) != nil {
            return true
        }

        return looksLikeWindowsExecutable(command)
    }

    private static func trimmingQuotes(_ value: Substring) -> Substring {
        var start = value.startIndex
        var end = value.endIndex
        while start < end, value[start] == "\"" || value[start] == "'" {
            value.formIndex(after: &start)
        }
        while end > start {
            let prev = value.index(before: end)
            guard value[prev] == "\"" || value[prev] == "'" else { break }
            end = prev
        }
        return value[start..<end]
    }

    private static func executableName(_ value: Substring) -> String {
        var end = value.endIndex
        while end > value.startIndex {
            let prev = value.index(before: end)
            if value[prev] == "/" || value[prev] == "\\" {
                end = prev
            } else {
                break
            }
        }
        let trimmed = value[value.startIndex..<end]
        if let lastSep = trimmed.lastIndex(where: { $0 == "/" || $0 == "\\" }) {
            return trimmed[trimmed.index(after: lastSep)...].lowercased()
        }
        return trimmed.lowercased()
    }

    private static func looksLikeWindowsExecutable(_ command: Substring) -> Bool {
        guard command.range(of: ".exe", options: .caseInsensitive) != nil else { return false }

        var prev2: Character?
        var prev1: Character?
        for ch in command {
            if ch == "\\" {
                if prev1 == "\\" {
                    return true
                }
                if prev1 == ":", let drive = prev2, drive.isLetter {
                    return true
                }
            }
            prev2 = prev1
            prev1 = ch
        }

        return false
    }
}
