#!/usr/bin/env -S xcrun swift
// Keep policy independent of the macOS adapters so tests never need a live desktop.
import Foundation
#if os(macOS)
import AppKit
import UniformTypeIdentifiers

let fm = FileManager.default
let product = "com.chieworks.app.peblo"
let runnerSuffix = ".UITests.xctrunner"
let extensionSuffix = ".QuickLook"
let extensionPath = "/Contents/PlugIns/PebloQuickLook.appex"
let archiveApp = "/Products/Applications/Peblo.app"
let masBuild = "/Build/Intermediates.noindex/ArchiveIntermediates/Peblo"
let masApp = masBuild + "/InstallationBuildProductsLocation/Applications/Peblo.app"
let usage = """
peblo-registrations.swift [status|plan|check|apply|clean-plan|clean] [--json]
  plan|check|apply --scope project|orphan-debug|quicklook|test-runner
  plan|check|apply --scope archive --path /path/to/Peblo.xcarchive
  plan|check|apply --scope temporary --path /path/to/.dmg.XXXXXX|/path/to/build/mas-dd
  clean also removes the checkout's disposable build outputs.
"""

struct Failure: Error {
    let code: Int32
    let reason: String
    init(_ code: Int32, _ reason: String) { self.code = code; self.reason = reason }
}

enum Mode: String { case status, plan, check, apply, preview = "clean-plan", clean }
enum Scope: String {
    case project, orphan = "orphan-debug", archive, temporary, quicklook, runner = "test-runner"
}
struct Options {
    var mode = Mode.status
    var scope = Scope.project
    var path: String?
    var json = false
    init(_ args: [String]) throws {
        var args = args[...]
        if let first = args.first, !first.hasPrefix("-") {
            guard let m = Mode(rawValue: first) else { throw Failure(2, usage) }
            mode = m
            args = args.dropFirst()
        }
        var explicit = false
        while let option = args.popFirst() {
            switch option {
            case "--json" where !json: json = true
            case "--scope" where !explicit:
                guard let s = args.popFirst().flatMap(Scope.init(rawValue:)) else { throw Failure(2, usage) }
                scope = s
                explicit = true
            case "--path" where path == nil:
                guard let p = args.popFirst(), p.hasPrefix("/") else { throw Failure(2, usage) }
                path = normalized(URL(fileURLWithPath: p).path)
            default: throw Failure(2, usage)
            }
        }
        guard (mode != .apply || explicit), (!explicit || [.plan, .check, .apply].contains(mode)),
              (path != nil) == (scope == .archive || scope == .temporary) else { throw Failure(2, usage) }
    }
}

func exists(_ path: String) throws -> Bool {
    var st = stat()
    if lstat(path, &st) == 0 { return true }
    if errno == ENOENT { return false }
    throw Failure(4, "Cannot inspect \(path)")
}

// Foundation shortens /private/var to /var. Launch Services records the physical path.
func normalized(_ path: String) -> String {
    path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
}

func canonical(_ path: String) -> String {
    normalized(URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
}

func plist(_ path: String) throws -> [String: Any] {
    guard canonical(path) == path, let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let p = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    else { throw Failure(4, "Untrusted or unreadable property list at \(path)") }
    return p
}

struct Inventory {
    // Keyed by enclosing application, including extensions whose host is no longer registered.
    var apps = [String: String]()
    var plugins = [String: String]()
    var running = Set<String>()
    var markdown = Set<String>()
    var stale = [String: Int]()
    var defaultApp: String?
    var paths: Set<String> { Set(apps.keys).union(plugins.keys) }
}

protocol Registry {
    func read() throws -> Inventory
    func remove(_ path: String, plugin: Bool) throws
}

let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
let pluginkit = "/usr/bin/pluginkit"

@discardableResult
func tool(_ command: String, _ arguments: [String], seconds: Double = 8) throws -> String {
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: command)
    task.arguments = arguments
    task.environment = ["LC_ALL": "C", "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { throw Failure(3, "Cannot run \(command)") }
    let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timeout)
    defer { timeout.cancel() }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw Failure(1, "\(command) failed or timed out") }
    return String(decoding: data, as: UTF8.self)
}

func pluginHosts(_ output: String, id: String) throws -> Set<String> {
    let lines = output.split(separator: "\n")
    if lines.count == 1, lines[0].trimmingCharacters(in: .whitespaces) == "(no matches)" { return [] }
    var hosts = Set<String>()
    for line in lines {
        let columns = line.split(separator: "\t", maxSplits: 3)
        if columns.count == 1, line.contains("plug-in") { continue }
        guard columns.count == 4, columns[0].contains(id + "("),
              columns[3].hasPrefix("/"), columns[3].hasSuffix(extensionPath)
        else { throw Failure(3, "Unexpected pluginkit output for \(id)") }
        hosts.insert(normalized(String(columns[3].dropLast(extensionPath.count))))
    }
    guard !hosts.isEmpty else { throw Failure(3, "Missing pluginkit result for \(id)") }
    return hosts
}

struct MacRegistry: Registry {
    let base: String
    let intermediate: String?
    init(base: String = product, intermediate: String? = nil) {
        self.base = base
        self.intermediate = intermediate
    }
    func read() throws -> Inventory {
        let workspace = NSWorkspace.shared
        guard let type = UTType(filenameExtension: "md") else { throw Failure(3, "Cannot resolve file type") }
        var state = Inventory()
        state.defaultApp = workspace.urlForApplication(toOpen: type).map { normalized($0.path) }
        state.markdown = Set(workspace.urlsForApplications(toOpen: type).map { normalized($0.path) })
        for id in [base, base + ".dev", base + ".storepreview"] {
            for identifier in [id, id + runnerSuffix] {
                for url in workspace.urlsForApplications(withBundleIdentifier: identifier) {
                    state.apps[normalized(url.path)] = identifier
                }
            }
            if id.hasSuffix(".storepreview") { continue }
            let key = id + extensionSuffix
            let output = try tool(pluginkit, ["-m", "-A", "-D", "-v", "-i", key])
            for path in try pluginHosts(output, id: key) { state.plugins[path] = key }
        }
        // Quick Look and XCTest can run without a foreground application.
        let processes = try tool("/bin/ps", ["-axww", "-o", "comm="]).split(separator: "\n")
        state.running = Set(workspace.runningApplications.compactMap { $0.bundleURL.map { normalized($0.path) } })
        for process in processes where process.contains("Peblo") {
            if let end = process.range(of: ".app/Contents/") {
                state.running.insert(normalized(String(process[..<end.lowerBound]) + ".app"))
            }
        }
        // Temporary Xcode products can be absent from NSWorkspace even while registered.
        let dump = try tool(lsregister, ["-dump", "Bundle"], seconds: 20)
        try mergeDump(dump.isEmpty ? tool(lsregister, ["-dump"], seconds: 25) : dump, into: &state)
        return state
    }

    func remove(_ path: String, plugin: Bool) throws {
        if plugin { try tool(pluginkit, ["-r", path + extensionPath]) }
        else { try tool(lsregister, ["-u", path]) }
    }

    // Use the dump for discovery only. Every live target must also pass disk policy.
    func mergeDump(_ text: String, into state: inout Inventory) throws {
        let ids: Set<String> = [base, base + ".dev", base + runnerSuffix,
                                base + ".dev" + runnerSuffix, base + ".storepreview"]
        let blocks = text.components(separatedBy: "\nbundle id:")
        guard blocks.count > 1 else { throw Failure(3, "Launch Services dump format not recognized") }
        for block in blocks.dropFirst() where block.contains(base) {
            var path: String?
            for line in block.split(separator: "\n") {
                if line.hasPrefix("path:"), let end = line.range(of: " (0x", options: .backwards) {
                    path = line[..<end.lowerBound].dropFirst(5).trimmingCharacters(in: .whitespaces)
                }
                guard line.hasPrefix("identifier:") else { continue }
                let id = line.dropFirst(11).trimmingCharacters(in: .whitespaces)
                guard ids.contains(id) else { break }
                guard let p = path, p.hasPrefix("/") else { throw Failure(3, "Unrecognized Peblo path") }
                let key = normalized(p)
                if try exists(p) || (id == base && key == intermediate) {
                    if let prior = state.apps[key], prior != id {
                        throw Failure(4, "Conflicting registrations at \(key)")
                    }
                    state.apps[key] = id
                } else {
                    state.stale[id, default: 0] += 1
                }
                break
            }
        }
    }
}

enum Source: String { case project, orphan = "orphan-debug", archive, temporary, other }
struct Target: Encodable, Equatable {
    let path: String
    let id: String
    var source: String
    let markdown: Bool
    var host: Bool
    var plugin: Bool
    var action: String
    var reason: String
    var inode: UInt64 = 0
}

struct Policy {
    let root: String
    let home: String
    let base: String
    init(root: String, home: String = NSHomeDirectory(), base: String = product) {
        self.root = canonical(root)
        self.home = canonical(home)
        self.base = base
    }
    var workspace: String { root + "/macOS/Peblo.xcodeproj" }

    func validate(_ options: Options) throws {
        guard let dir = options.path else { return }
        guard canonical(dir) == dir, !protected(dir), !dir.contains(".xcarchive/") else {
            throw Failure(4, "Protected or linked path \(dir)")
        }
        let url = URL(fileURLWithPath: dir)
        if options.scope == .archive {
            guard url.pathExtension == "xcarchive",
                  dir.hasPrefix(home + "/Library/Developer/Xcode/Archives/") || dir.hasPrefix(root + "/build/")
            else { throw Failure(4, "Expected a Peblo archive in Xcode Archives or this checkout's build/") }
        } else {
            guard dir == root + "/build/mas-dd" ||
                  url.lastPathComponent.range(of: #"^\.dmg\.[a-zA-Z0-9]{6}$"#, options: .regularExpression) != nil
            else { throw Failure(4, "Expected a package-dmg work directory or build/mas-dd") }
        }
    }

    func protected(_ path: String) -> Bool {
        ["/Applications", home + "/Applications", "/System", "/Volumes", home + "/Library/Containers",
         home + "/Library/Group Containers", home + "/Library/Preferences", home + "/Library/Application Support"]
            .contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    func classify(_ path: String, options: Options) throws -> Source {
        guard !protected(path) else { return .other }
        if let dir = options.path {
            if options.scope == .archive, path == dir + archiveApp { return .archive }
            if options.scope == .temporary {
                if dir == root + "/build/mas-dd" { return path == dir + masApp ? .temporary : .other }
                if path == dir + "/stage/Peblo.app" || path == dir + "/dd/Build/Products/Release/Peblo.app" {
                    return .temporary
                }
            }
            return .other
        }
        if path.hasSuffix(".xcarchive" + archiveApp) { return .archive }
        if path == root + "/build/mas-dd" + masApp { return .project }
        let suffix = path.hasSuffix("/PebloUITests-Runner.app")
            ? "/Build/Products/Debug/PebloUITests-Runner.app" : "/Build/Products/Debug/Peblo.app"
        guard path.hasSuffix(suffix) else { return .other }
        let dd = String(path.dropLast(suffix.count))
        if dd == root + "/build/dd" { return .project }
        let derived = home + "/Library/Developer/Xcode/DerivedData/"
        guard dd.hasPrefix(derived + "Peblo-"), !dd.dropFirst(derived.count).contains("/") else { return .other }
        guard let origin = try plist(dd + "/info.plist")["WorkspacePath"] as? String,
              origin.hasPrefix("/"), origin.hasSuffix("/macOS/Peblo.xcodeproj") else {
            throw Failure(4, "Unknown Xcode workspace")
        }
        if canonical(origin) == workspace { return .project }
        guard options.scope != .project || options.mode == .status else { return .other }
        guard origin.hasPrefix(home + "/"), !protected(origin), try !exists(origin) else { return .other }
        let record = dd + "/Build/Intermediates.noindex/XCBuildData/registered-launchservices.txt"
        let host = dd + "/Build/Products/Debug/Peblo.app"
        guard canonical(record) == record, let rows = try? String(contentsOfFile: record, encoding: .utf8),
              rows.split(separator: "\n").contains(where: { $0 == host || $0 == path }) else {
            throw Failure(4, "Missing Xcode registration evidence")
        }
        return .orphan
    }

    // Xcode moves the installed app into the archive before xcodebuild returns.
    // A missing product is eligible only at this checkout's exact intermediate path.
    func verifyMovedProduct(_ path: String) throws {
        let dd = root + "/build/mas-dd"
        let record = dd + masBuild + "/IntermediateBuildFilesPath/XCBuildData/registered-launchservices.txt"
        guard path == dd + masApp, canonical(dd) == dd,
              let origin = try plist(dd + "/info.plist")["WorkspacePath"] as? String,
              canonical(origin) == workspace, canonical(record) == record,
              let rows = try? String(contentsOfFile: record, encoding: .utf8),
              rows.split(separator: "\n").contains(where: { normalized(String($0)) == path })
        else { throw Failure(4, "Cannot attribute moved product to this archive build") }
    }

    func verifyBundle(_ path: String, id: String, name: String, type: String) throws -> UInt64 {
        let executable = path + "/Contents/MacOS/" + name
        guard canonical(path) == path, !protected(path), canonical(executable) == executable,
              fm.isExecutableFile(atPath: executable),
              let attributes = try? fm.attributesOfItem(atPath: path),
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let inode = attributes[.systemFileNumber] as? NSNumber else {
            throw Failure(4, "Linked, foreign or incomplete bundle")
        }
        let info = try plist(path + "/Contents/Info.plist")
        guard info["CFBundleIdentifier"] as? String == id, info["CFBundlePackageType"] as? String == type,
              info["CFBundleExecutable"] as? String == name else { throw Failure(4, "Bundle identity mismatch") }
        return inode.uint64Value
    }

    func target(_ path: String, in state: Inventory, options: Options) -> Target {
        let runner = path.hasSuffix("/PebloUITests-Runner.app")
        let id = state.apps[path] ?? String((state.plugins[path] ?? "").dropLast(extensionSuffix.count))
        var item = Target(path: path, id: id, source: Source.other.rawValue, markdown: state.markdown.contains(path),
                          host: state.apps[path] != nil, plugin: state.plugins[path] != nil,
                          action: "protect", reason: "outside selected scope")
        do {
            let source = try classify(path, options: options)
            item.source = source.rawValue
            let development = source == .project || source == .orphan
            switch options.scope {
            case .quicklook:
                guard development, item.plugin, !runner else { return item }
                item.host = false
            case .orphan:
                guard source == .orphan, !runner else { return item }
            case .runner:
                guard development, runner else { return item }
            case .archive:
                guard source == .archive else { return item }
                let props = try plist(options.path! + "/Info.plist")["ApplicationProperties"] as? [String: Any]
                guard props?["ApplicationPath"] as? String == "Applications/Peblo.app" else {
                    throw Failure(4, "Archive application mismatch")
                }
            default:
                guard source.rawValue == options.scope.rawValue else { return item }
            }
            let validIDs = [base, base + ".dev"].map { runner ? $0 + runnerSuffix : $0 }
            guard validIDs.contains(id), !runner || !item.plugin else { throw Failure(4, "Unexpected identifier") }
            if source == .temporary, id == base, !item.plugin, try !exists(path) {
                try verifyMovedProduct(path)
            } else {
                item.inode = try verifyBundle(path, id: id, name: runner ? "PebloUITests-Runner" : "Peblo", type: "APPL")
            }
            if item.plugin {
                guard state.plugins[path] == id + extensionSuffix else { throw Failure(4, "Extension ID mismatch") }
                _ = try verifyBundle(path + extensionPath, id: id + extensionSuffix, name: "PebloQuickLook", type: "XPC!")
            }
            guard !state.running.contains(path), !state.running.contains(path + extensionPath) else {
                throw Failure(4, "Application or extension is running")
            }
            guard path != state.defaultApp else { throw Failure(4, "Current default application") }
            guard !item.markdown || state.defaultApp != nil else { throw Failure(4, "Unknown Markdown default") }
            item.action = "unregister"
            item.reason = "verified \(source.rawValue)"
        } catch {
            item.action = "blocked"
            item.reason = (error as? Failure)?.reason ?? "Cannot verify identity"
        }
        return item
    }
    // Only named, regenerable checkout outputs can be deleted.
    func outputs(in state: Inventory) throws -> [String] {
        guard !protected(root), !root.contains(".xcarchive/"), try exists(workspace) else {
            throw Failure(4, "Expected a local Peblo checkout")
        }
        let names = ["build/dd", "build/mas-dd", "build/hosted.xcresult", "build/ui.xcresult",
                     "web-engine/dist", "web-engine/test-results", "web-engine/playwright-report",
                     "macOS/PebloCore/.build", "macOS/Peblo/Resources/WebApp", "macOS/PebloQuickLook/Resources/QuickLook"]
        var directories = [String]()
        for name in names {
            let path = root + "/" + name
            guard try exists(path) else { continue }
            let attrs = try fm.attributesOfItem(atPath: path)
            guard canonical(path) == path, attrs[.type] as? FileAttributeType == .typeDirectory,
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else {
                throw Failure(4, "Unsafe build directory \(path)")
            }
            if state.running.contains(where: { $0.hasPrefix(path + "/") }) ||
                state.defaultApp?.hasPrefix(path + "/") == true {
                throw Failure(4, "Running or default application in \(path)")
            }
            var failed = false
            guard let files = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [],
                                           errorHandler: { _, _ in failed = true; return false }) else {
                throw Failure(4, "Cannot inspect \(path)")
            }
            for case let url as URL in files {
                let ext = url.pathExtension.lowercased()
                if ["xcarchive", "pkg", "zip", "dmg"].contains(ext) || url.lastPathComponent == "SHA256SUMS.txt" {
                    throw Failure(4, "Release artifact inside disposable output: \(url.path)")
                }
                if ext == "app", try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true {
                    let info = try plist(url.path + "/Contents/Info.plist")
                    let id = info["CFBundleIdentifier"] as? String ?? ""
                    let runner = url.lastPathComponent == "PebloUITests-Runner.app"
                    let ids = [base, base + ".dev"].map { runner ? $0 + runnerSuffix : $0 }
                    guard ids.contains(id), try classify(url.path, options: Options([])) == .project else {
                        throw Failure(4, "Unmanaged application under \(path)")
                    }
                    _ = try verifyBundle(url.path, id: id, name: runner ? "PebloUITests-Runner" : "Peblo", type: "APPL")
                }
            }
            if failed { throw Failure(4, "Incomplete inspection of \(path)") }
            directories.append(path)
        }
        return directories
    }
}

struct Report: Encodable {
    struct Summary: Encodable {
        var active = 0, planned = 0, protected = 0, blocked = 0, changed = 0, failed = 0
        var stale = [String: Int]()
    }
    let schemaVersion = 1
    let mode: String
    let scope: String
    var summary = Summary()
    var targets = [Target]()
    var plannedOutputs = [String]()
    var removedOutputs = [String]()
    var defaultBefore: String?
    var defaultAfter: String?
    var verified = false
    var error: String?
    var exitCode: Int32 = 0

    func render(json: Bool, home: String) throws -> String {
        let output: String
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            output = String(decoding: try encoder.encode(self), as: UTF8.self)
        } else {
            var rows = ["Peblo \(mode) [\(scope)]  .md default: \(defaultBefore ?? "unknown")"]
            for t in targets {
                if scope == Scope.temporary.rawValue && t.action == "protect" { continue }
                let components = [t.host ? "app" : nil, t.plugin ? "Quick Look" : nil, t.markdown ? ".md" : nil]
                    .compactMap { $0 }.joined(separator: ", ")
                let action = t.action == "unregister" ? "would unregister" : t.action
                rows.append("[\(action)] \(t.path) (\(components)) — \(t.reason)")
            }
            if mode == Mode.preview.rawValue {
                for path in plannedOutputs { rows.append("[would remove] \(path)") }
            }
            for path in removedOutputs { rows.append("[removed] \(path)") }
            for id in summary.stale.keys.sorted() { rows.append("[stale] \(id): \(summary.stale[id]!)") }
            rows.append("Planned \(summary.planned), changed \(summary.changed), protected \(summary.protected), blocked \(summary.blocked), failed \(summary.failed), removed outputs \(removedOutputs.count)")
            if let error = error { rows.append("Error: \(error)") }
            output = rows.joined(separator: "\n")
        }
        return output.replacingOccurrences(of: home + "/", with: "~/")
    }
}

struct Maintenance {
    let policy: Policy
    let registry: Registry

    func run(_ options: Options) -> Report {
        var report = Report(mode: options.mode.rawValue, scope: options.scope.rawValue)
        do {
            try policy.validate(options)
            let initial = try registry.read()
            report.defaultBefore = initial.defaultApp
            report.defaultAfter = initial.defaultApp
            report.summary.active = initial.apps.count
            report.summary.stale = initial.stale
            report.targets = initial.paths.sorted().map { policy.target($0, in: initial, options: options) }
            let planned = report.targets.indices.filter { report.targets[$0].action == "unregister" }
            report.summary.planned = planned.count
            report.summary.protected = report.targets.filter { $0.action == "protect" }.count
            report.summary.blocked = report.targets.filter { $0.action == "blocked" }.count
            if options.mode == .status || options.mode == .plan { return report }
            guard report.summary.blocked == 0 else { throw Failure(4, "Resolve blocked targets first") }
            if options.mode == .check {
                report.exitCode = planned.isEmpty ? 0 : 5
                report.verified = planned.isEmpty
                return report
            }

            let outputs = [.clean, .preview].contains(options.mode) ? try policy.outputs(in: initial) : []
            report.plannedOutputs = outputs
            if options.mode == .preview { return report }
            var state = initial
            for index in planned {
                let item = report.targets[index]
                let path = item.path
                var hostRemoved = false
                do {
                    state = try registry.read()
                    guard state.defaultApp == initial.defaultApp, state.paths.contains(path),
                          policy.target(path, in: state, options: options) == item else {
                        throw Failure(4, "Target changed. Recheck \(path)")
                    }
                    if item.host {
                        try registry.remove(path, plugin: false)
                        state = try confirmed(path, plugin: false)
                        hostRemoved = true
                    }
                    // Launch Services can remove the embedded provider together with its host.
                    if item.plugin && state.plugins[path] != nil {
                        let current = policy.target(path, in: state, options: options)
                        guard state.defaultApp == initial.defaultApp, current.action == "unregister",
                              current.id == item.id, current.inode == item.inode else {
                            throw Failure(4, "Extension host changed")
                        }
                        try registry.remove(path, plugin: true)
                        state = try confirmed(path, plugin: true)
                    }
                    report.defaultAfter = state.defaultApp
                    guard state.defaultApp == initial.defaultApp,
                          !item.host || (state.apps[path] == nil && !state.markdown.contains(path)),
                          !item.plugin || state.plugins[path] == nil else { throw Failure(1, "Postcondition failed") }
                    report.targets[index].action = "unregistered"
                    report.summary.changed += 1
                } catch {
                    if hostRemoved { report.summary.changed += 1 }
                    report.targets[index].action = hostRemoved ? "partial" : "failed"
                    report.summary.failed += 1
                    throw error
                }
            }
            if !planned.isEmpty || !outputs.isEmpty {
                state = try registry.read()
                report.defaultAfter = state.defaultApp
                for t in report.targets where t.action == "protect" {
                    guard state.apps[t.path] == initial.apps[t.path], state.plugins[t.path] == initial.plugins[t.path]
                    else { throw Failure(1, "Protected registration changed: \(t.path)") }
                }
                guard state.defaultApp == initial.defaultApp, state.paths.allSatisfy({
                    policy.target($0, in: state, options: options).action == "protect"
                }) else { throw Failure(1, "Registrations changed during cleanup. Recheck before retrying.") }
            }
            if !outputs.isEmpty {
                guard try policy.outputs(in: state) == outputs else { throw Failure(4, "Build outputs changed") }
                for path in outputs {
                    try fm.removeItem(atPath: path)
                    report.removedOutputs.append(path)
                }
            }
            report.verified = true
        } catch {
            report.error = (error as? Failure)?.reason ?? error.localizedDescription
            report.exitCode = report.summary.changed > 0 || !report.removedOutputs.isEmpty ? 6 : (error as? Failure)?.code ?? 1
        }
        return report
    }

    func confirmed(_ path: String, plugin: Bool) throws -> Inventory {
        for attempt in 0..<3 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.2 * Double(attempt)) }
            let state = try registry.read()
            if plugin ? state.plugins[path] == nil : state.apps[path] == nil && !state.markdown.contains(path) {
                return state
            }
        }
        throw Failure(1, "Registration still present for \(path)")
    }
}

#if !PEBLO_REGISTRATION_TEST
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["--help"] || arguments == ["-h"] { print(usage); exit(0) }
do {
    let options = try Options(arguments)
    let root = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
    let policy = Policy(root: root.path)
    let masDD = policy.root + "/build/mas-dd"
    let intermediate = options.scope == .temporary && options.path == masDD ? masDD + masApp : nil
    let maintenance = Maintenance(policy: policy, registry: MacRegistry(intermediate: intermediate))
    let report = maintenance.run(options)
    print(try report.render(json: options.json, home: NSHomeDirectory()))
    exit(report.exitCode)
} catch {
    let reason = (error as? Failure)?.reason ?? error.localizedDescription
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit((error as? Failure)?.code ?? 1)
}
#endif
#else
FileHandle.standardError.write(Data("Peblo registration maintenance requires macOS.\n".utf8))
exit(3)
#endif
