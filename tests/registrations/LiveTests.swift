// The only writes to Launch Services are for a random test ID and two generated apps.
// Neither fixture advertises a document type or uses a real Peblo bundle identifier.
func liveTest() throws {
    let workspace = canonical(fm.currentDirectoryPath)
    let id = "local.peblo.registrationtest." + UUID().uuidString.lowercased()
    let registry = MacRegistry(base: id)
    let policy = Policy(root: workspace, home: workspace, base: id)
    let toolset = Maintenance(policy: policy, registry: registry)
    let debug = workspace + "/build/dd/Build/Products/Debug/Peblo.app"
    let installed = workspace + "/Applications/Peblo.app"
    let original = try registry.read()
    guard original.paths.isEmpty else { throw Failure(4, "Test identifier already in use") }
    for path in [debug, installed] {
        let contents = path + "/Contents"
        try fm.createDirectory(atPath: contents + "/MacOS", withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleExecutable": "Peblo",
                    "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleName": "Registration Fixture"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: contents + "/Info.plist"))
        let binary = contents + "/MacOS/Peblo"
        try "#!/bin/sh\nexit 0\n".write(toFile: binary, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary)
        try tool(lsregister, ["-f", path])
    }
    let before = try registry.read()
    guard before.paths == [debug, installed] else { throw Failure(1, "Missing test registrations") }
    let apply = try Options(["apply", "--scope", "project"])
    for expected in [1, 0] {
        let result = toolset.run(apply)
        guard result.verified, result.summary.changed == expected, result.defaultAfter == original.defaultApp,
              fm.fileExists(atPath: debug), try registry.read().paths == [installed] else {
            throw Failure(1, result.error ?? "Unexpected registration state")
        }
        print("Live apply changed \(expected), protected app and Markdown default intact")
    }
    try tool(lsregister, ["-f", debug])
    guard try registry.read().paths == before.paths else { throw Failure(1, "Re-registration failed") }
    for path in [debug, installed] { try tool(lsregister, ["-u", path]) }
    let restored = try registry.read()
    guard restored.paths.isEmpty, restored.defaultApp == original.defaultApp else { throw Failure(1, "Fixture cleanup failed") }
    print("Live restore and final cleanup passed")
}

do { try liveTest() }
catch {
    FileHandle.standardError.write(Data(((error as? Failure)?.reason ?? error.localizedDescription).utf8))
    exit(1)
}
