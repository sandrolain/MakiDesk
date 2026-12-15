import XCTest
@testable import MakiDockerCore

final class DockerCLITests: XCTestCase {
    func testRunnerPassesContextAsArgumentsAndCapturesOutput() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("makidesk-docker-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let script = directory.appendingPathComponent("docker")
        let capture = directory.appendingPathComponent("args.txt")
        try """
        #!/bin/sh
        printf '%s\n' "$@" > "\(capture.path)"
        printf 'hello from docker'
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: script.path)

        let cli = DockerCLI(executableURL: script, context: "test-context",
                            environment: ["CAPTURE_FILE": capture.path])
        let result = try await cli.run(["ps", "-a"], timeout: 10)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.stdout, "hello from docker")
        let arguments = try String(contentsOf: capture, encoding: .utf8)
        XCTAssertEqual(arguments, "--context\ntest-context\nps\n-a\n")
    }

    func testRunnerReportsNonZeroExit() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("makidesk-docker-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("docker")
        try """
        #!/bin/sh
        echo "daemon is down" >&2
        exit 7
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: script.path)

        let cli = DockerCLI(executableURL: script, environment: [:])
        do {
            _ = try await cli.runChecked(["info"], timeout: 10)
            XCTFail("expected a non-zero error")
        } catch let DockerCLIError.nonZero(code, detail) {
            XCTAssertEqual(code, 7)
            XCTAssertTrue(detail.contains("daemon is down"))
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testRunnerTimesOutAndTerminates() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("makidesk-docker-timeout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("docker")
        try "#!/bin/sh\nsleep 5\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: script.path)
        let cli = DockerCLI(executableURL: script, environment: [:])
        let started = Date()
        do {
            _ = try await cli.run(["logs"], timeout: 0.3)
            XCTFail("expected a timeout")
        } catch DockerCLIError.timedOut {
            XCTAssertLessThan(Date().timeIntervalSince(started), 3)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testLocatorFindsDockerInPath() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("makidesk-docker-locate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("docker")
        try "#!/bin/sh\nexit 0\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: script.path)
        let found = DockerExecutableLocator.locateBlocking(
            environment: ["PATH": directory.path]
        )
        XCTAssertEqual(found?.path, script.path)
    }

    func testNetworkDetailsParseContainers() {
        let json = """
        [{"Name":"shop_default","Id":"net1","IPAM":{"Config":[{"Subnet":"172.20.0.0/16","Gateway":"172.20.0.1"}]},"Containers":{"abc":{"Name":"shop-web-1","IPv4Address":"172.20.0.2/16"}}}]
        """
        let details = DockerJSON.networkDetails(from: json)
        XCTAssertEqual(details.count, 1)
        XCTAssertEqual(details[0].subnet, "172.20.0.0/16")
        XCTAssertEqual(details[0].gateway, "172.20.0.1")
        XCTAssertEqual(details[0].containers.first?.name, "shop-web-1")
    }

    func testRunnerReturnsWhenAChildKeepsThePipesOpen() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("makidesk-docker-pipes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("docker")
        try """
        #!/bin/sh
        sleep 30 &
        echo started
        exit 0
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: script.path)
        let cli = DockerCLI(executableURL: script, environment: [:])
        let started = Date()
        let result = try await cli.run(["info"], timeout: 10)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertLessThan(Date().timeIntervalSince(started), 6)
    }

    func testAugmentedPathKeepsOrderAndAddsToolFolders() {
        let path = DockerCLI.augmentedPath(existing: "/usr/bin:/custom",
                                           executableDirectory: "/opt/x",
                                           home: "/Users/u")
        let parts = path.split(separator: ":").map(String.init)
        XCTAssertEqual(Array(parts.prefix(2)), ["/usr/bin", "/custom"])
        XCTAssertTrue(parts.contains("/opt/x"))
        XCTAssertTrue(parts.contains("/opt/homebrew/bin"))
        XCTAssertTrue(parts.contains("/Users/u/.docker/bin"))
        XCTAssertEqual(parts.count, Set(parts).count)
    }

    func testErrorSummaryKeepsTheTail() {
        let text = (1...50).map { "line \($0)" }.joined(separator: "\n")
        let summary = DockerErrorText.summarize(text, maxLines: 3)
        XCTAssertTrue(summary.hasPrefix("…"))
        XCTAssertTrue(summary.hasSuffix("line 50"))
        XCTAssertFalse(summary.contains("line 10"))
        XCTAssertEqual(DockerErrorText.summarize("  \n"), "")
    }

    func testUTF8DecoderJoinsCharactersSplitAcrossChunks() {
        let bytes = Array("a€😀z".utf8)
        for cut in 1..<bytes.count {
            var decoder = DockerUTF8Decoder()
            let text = decoder.decode(Data(bytes[..<cut])) + decoder.decode(Data(bytes[cut...])) + decoder.finish()
            XCTAssertEqual(text, "a€😀z", "cut at \(cut)")
        }
    }
}
