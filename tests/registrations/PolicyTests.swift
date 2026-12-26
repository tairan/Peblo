// Compiled only by test-registrations.sh, with a private temporary HOME and no system writes.
final class FakeRegistry: Registry {
    var state = Inventory()
    var removed = [String]()
    var fail: String?
    var rejectPlugin = false
    var ignore = false
    var unavailable = false
    var beforeRead: ((Int) -> Void)?
    var reads = 0

    func read() throws -> Inventory {
        if unavailable { throw Failure(3, "No registry") }
        reads += 1
        beforeRead?(reads)
        return state
    }

    func remove(_ path: String, plugin: Bool) throws {
        if path == fail || (plugin && rejectPlugin) { throw Failure(1, "Write failed") }
        if ignore { return }
        removed.append(plugin ? path + extensionPath : path)
        if plugin { state.plugins[path] = nil }
        else { state.apps[path] = nil; state.markdown.remove(path) }
    }
}

var passed = 0
func expect(_ value: Bool, _ label: String, line: Int = #line) {
    guard value else {
        FileHandle.standardError.write(Data("FAILED line \(line): \(label)\n".utf8))
        exit(1)
    }
    passed += 1
}

func writeFixture(_ path: String, _ value: [String: Any]) throws {
    try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    let data = try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
    try data.write(to: URL(fileURLWithPath: path))
}

func bundle(_ path: String, _ id: String, _ executable: String = "Peblo", _ type: String = "APPL") throws {
    try writeFixture(path + "/Contents/Info.plist", ["CFBundleIdentifier": id, "CFBundleExecutable": executable, "CFBundlePackageType": type])
    try fm.createDirectory(atPath: path + "/Contents/MacOS", withIntermediateDirectories: true)
    let binary = path + "/Contents/MacOS/" + executable
    try "#!/bin/sh\nexit 0\n".write(toFile: binary, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary)
}

func exercise(_ home: String) throws {
    let root = home + "/测 试/Peblo"
    let policy = Policy(root: root, home: home)
    try fm.createDirectory(atPath: policy.workspace, withIntermediateDirectories: true)
    let fake = FakeRegistry()
    let tool = Maintenance(policy: policy, registry: fake)
    func run(_ command: String, _ scope: String = "project", _ args: [String] = []) throws -> Report {
        try tool.run(Options([command, "--scope", scope] + args))
    }
    let installed = home + "/Applications/Peblo.app"
    let debug = root + "/build/dd/Build/Products/Debug/Peblo.app"
    let runner = root + "/build/dd/Build/Products/Debug/PebloUITests-Runner.app"
    let dd = home + "/Library/Developer/Xcode/DerivedData/Peblo-abcd"
    let legacy = dd + "/Build/Products/Debug/Peblo.app"
    let record = dd + "/Build/Intermediates.noindex/XCBuildData/registered-launchservices.txt"
    let origin = home + "/old/macOS/Peblo.xcodeproj"
    let archive = root + "/build/mas.abc123/Peblo.xcarchive"
    let archived = archive + archiveApp
    let dev = product + ".dev"
    try bundle(installed, product)
    try bundle(debug, dev)
    try bundle(debug + extensionPath, dev + extensionSuffix, "PebloQuickLook", "XPC!")
    try bundle(legacy, product)
    try bundle(archived, product)
    try writeFixture(archive + "/Info.plist", ["ApplicationProperties": ["ApplicationPath": "Applications/Peblo.app"]])
    try writeFixture(dd + "/info.plist", ["WorkspacePath": origin])
    try fm.createDirectory(atPath: (record as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try "\(legacy)\n\(legacy)\n".write(toFile: record, atomically: true, encoding: .utf8)

    expect(try run("apply").verified && fake.removed.isEmpty, "empty is a no-op")
    fake.state.apps = [installed: product, debug: dev, archived: product, legacy: product]
    fake.state.plugins[debug] = dev + extensionSuffix
    fake.state.defaultApp = installed
    fake.state.markdown = [installed, archived, legacy]
    let initial = fake.state
    let project = try run("plan")
    expect(project.summary.planned == 1 && project.summary.protected == 3, "checkout only")
    expect(try run("plan", "orphan-debug").summary.planned == 1, "orphan, duplicate evidence")
    expect(try run("check").exitCode == 5 && fake.removed.isEmpty, "check reports without writing")
    let json = try project.render(json: true, home: home)
    let parsed = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    expect(parsed?["schemaVersion"] as? Int == 1 && !json.contains(home), "JSON and redaction")
    fake.state.running = [debug]
    expect(try run("apply").exitCode == 4, "running application")
    fake.state.running = [debug + extensionPath]
    expect(try run("apply").exitCode == 4, "running Quick Look")
    fake.state = initial
    fake.state.defaultApp = debug
    expect(try run("apply").exitCode == 4, "default application")
    fake.state.defaultApp = nil
    fake.state.markdown.insert(debug)
    expect(try run("apply").exitCode == 4, "missing default handler evidence")
    fake.state = initial
    fake.state.apps[debug] = product
    expect(try run("apply").exitCode == 4, "identifier mismatch")
    fake.state = initial
    fake.unavailable = true
    expect(try run("apply").exitCode == 3, "missing system tool")
    fake.unavailable = false
    fake.reads = 0
    fake.beforeRead = { [weak fake] count in if count == 2 { fake?.state.running = [debug] } }
    expect(try run("apply").exitCode == 4 && fake.removed.isEmpty, "revalidate before writing")
    fake.beforeRead = nil
    fake.state = initial
    fake.ignore = true
    expect(try run("apply").exitCode == 1 && fake.removed.isEmpty, "successful command with no effect")
    fake.ignore = false
    expect(try run("apply", "quicklook").verified && fake.removed == [debug + extensionPath], "plugin only")
    expect(fake.state.apps[debug] == dev, "Quick Look leaves host")
    fake.state = initial
    fake.rejectPlugin = true
    expect(try run("apply").exitCode == 6 && fake.state.apps[debug] == nil, "partial plugin failure")
    fake.rejectPlugin = false
    expect(try run("apply").verified && fake.state.plugins[debug] == nil, "retry plugin without host registration")
    fake.state = initial
    fake.removed = []
    expect(try run("apply").verified && fake.removed == [debug, debug + extensionPath], "host and extension")
    expect(try run("apply").summary.changed == 0 && fake.removed.count == 2, "repeat is a no-op")
    expect(try run("check").exitCode == 0 && fake.state.defaultApp == installed, "default unchanged")
    expect(fake.state.apps[installed] == product && fake.state.apps[archived] == product, "installed and archive protected")
    expect(try run("apply", "archive", ["--path", archive]).verified && fm.fileExists(atPath: archived), "archive preserved")
    expect(try run("apply", "temporary", ["--path", root]).exitCode == 4, "broad path refused")
    let temp = root + "/dist-packages/.dmg.abc123"
    let transient = temp + "/dd/Build/Products/Release/Peblo.app"
    try bundle(transient, product)
    fake.state.apps[transient] = product
    fake.state.markdown.insert(transient)
    fake.state.defaultApp = transient
    expect(try run("apply", "temporary", ["--path", temp]).exitCode == 4 && !fake.removed.contains(transient),
           "temporary default stays registered")
    fake.state.defaultApp = installed
    expect(try run("apply", "temporary", ["--path", temp]).summary.changed == 1, "only package staging")
    expect(try run("apply", "temporary", ["--path", temp]).summary.changed == 0, "package repeated")
    let mas = root + "/build/mas-dd"
    let ledger = mas + masBuild + "/IntermediateBuildFilesPath/XCBuildData/registered-launchservices.txt"
    let archiveOptions = ["--path", mas]
    fake.state.apps[mas + masApp] = product
    expect(try run("apply", "temporary", archiveOptions).exitCode == 4, "missing archive metadata")
    try writeFixture(mas + "/info.plist", ["WorkspacePath": policy.workspace])
    try fm.createDirectory(atPath: (ledger as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try archived.write(toFile: ledger, atomically: true, encoding: .utf8)
    expect(try run("apply", "temporary", archiveOptions).exitCode == 4, "unrelated ledger entry")
    try (mas + masApp).write(toFile: ledger, atomically: true, encoding: .utf8)
    expect(try run("apply", "temporary", archiveOptions).summary.changed == 1, "exact moved intermediate only")
    expect(try run("apply", "temporary", archiveOptions).summary.changed == 0, "moved product repeated")
    try fm.createDirectory(atPath: origin, withIntermediateDirectories: true)
    expect(try run("plan", "orphan-debug").summary.planned == 0, "live worktree protected")
    try fm.removeItem(atPath: origin)
    try fm.removeItem(atPath: record)
    expect(try run("apply", "orphan-debug").exitCode == 4, "unknown origin blocked")
    try legacy.write(toFile: record, atomically: true, encoding: .utf8)
    expect(try run("apply", "orphan-debug").summary.changed == 1, "orphan unregister")
    expect(try run("apply", "orphan-debug").summary.changed == 0, "orphan repeated")

    fake.state = initial
    try bundle(runner, dev + runnerSuffix, "PebloUITests-Runner")
    fake.state.apps[runner] = dev + runnerSuffix
    fake.fail = runner
    expect(try run("apply").exitCode == 6 && fake.state.apps[debug] == nil, "partial result")
    fake.fail = nil
    expect(try run("apply").summary.changed == 1 && fake.state.apps[runner] == nil, "retry outstanding item")
    fake.state.apps[runner] = dev + runnerSuffix
    expect(try run("apply", "test-runner").summary.changed == 1, "test runner")
    try fm.removeItem(atPath: debug)
    try fm.createSymbolicLink(atPath: debug, withDestinationPath: installed)
    fake.state.apps[debug] = product
    expect(try run("apply").exitCode == 4, "symlink escape")
    try fm.removeItem(atPath: debug)
    try bundle(debug, product)
    try Data("corrupt".utf8).write(to: URL(fileURLWithPath: debug + "/Contents/Info.plist"))
    expect(try run("apply").exitCode == 4, "corrupt bundle")
    let protected = root + "/build/dd/nested/keep.xcarchive"
    try fm.createDirectory(atPath: protected, withIntermediateDirectories: true)
    let count = fake.removed.count
    try bundle(debug, product)
    expect(try tool.run(Options(["clean"])).exitCode == 4 && fake.removed.count == count, "preflight before unregister")
    try fm.removeItem(atPath: protected)
    try fm.createDirectory(atPath: root + "/web-engine", withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: root + "/web-engine/dist", withDestinationPath: installed)
    expect(try tool.run(Options(["clean"])).exitCode == 4 && fake.removed.count == count, "linked output")
    try fm.removeItem(atPath: root + "/web-engine/dist")
    fake.fail = debug
    expect(try tool.run(Options(["clean"])).exitCode == 1 && fm.fileExists(atPath: debug), "failed unregister retains files")
    fake.fail = nil
    expect(try tool.run(Options(["clean"])).verified && !fm.fileExists(atPath: debug), "clean after unregister")
    expect(try tool.run(Options(["clean"])).removedOutputs.isEmpty && fm.fileExists(atPath: installed), "repeat clean")

    for invalid in [["apply"], ["apply","--scope","all"], ["apply","--scope","archive"],
                    ["apply","--scope","project","--force"], ["clean","--scope","orphan-debug"], ["--path","/"]] {
        expect((try? Options(invalid)) == nil, "invalid CLI \(invalid)")
    }
    let ext = product + extensionSuffix
    let sample = "    \(ext)(1.0)\tuuid\t2026\t\(legacy)\(extensionPath)\n (1 plug-in)"
    expect(try pluginHosts(sample, id: ext) == [legacy], "PluginKit path with spaces")
    expect((try? pluginHosts("broken", id: ext)) == nil, "unrecognized PluginKit output")
    var snapshot = Inventory()
    let section = "\nbundle id: Peblo\npath: \(legacy) (0x1)\nidentifier: \(product)"
    try MacRegistry().mergeDump(section + section + "\nbundle id: Peblo\npath: \(debug) (0x2)\nidentifier: \(product)", into: &snapshot)
    expect(snapshot.apps.count == 1 && snapshot.stale[product] == 1, "deduplicate and count stale paths")
    print("Registration policy: \(passed) assertions passed")
}

let args = Array(CommandLine.arguments.dropFirst())
if args == ["test"] {
    try exercise(canonical(fm.currentDirectoryPath))
} else {
    let result = Maintenance(policy: Policy(root: fm.currentDirectoryPath), registry: FakeRegistry()).run(try Options(args))
    print(try result.render(json: false, home: NSHomeDirectory()))
    exit(result.exitCode)
}
