// tools/mutation/swift/self-tests/ShimSelfTests.swift
//
// Proves the shims that compute an answer: a wrong one would make every score
// measured on Linux worthless.

import CoreFoundationShim
import CryptoKit
import DarwinShim
import XCTest

final class ShimSelfTests: XCTestCase {
	private func hex<Bytes: Sequence>(_ bytes: Bytes) -> String where Bytes.Element == UInt8 {
		bytes.map { String(format: "%02x", $0) }.joined()
	}

	func testDigestsMatchThePublishedVectors() {
		let long = Data(repeating: UInt8(ascii: "a"), count: 1_000_000)
		XCTAssertEqual(hex(SHA256.hash(data: Data())), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
		XCTAssertEqual(hex(SHA256.hash(data: Data("abc".utf8))), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
		XCTAssertEqual(hex(SHA256.hash(data: long)), "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
		XCTAssertEqual(hex(Insecure.SHA1.hash(data: Data("abc".utf8))), "a9993e364706816aba3e25717850c26c9cd0d89d")
		XCTAssertEqual(hex(Insecure.SHA1.hash(data: long)), "34aa973cd4c4daa4f61eeb2bdbad27316534016f")
	}

	func testStreamingEqualsOneCallAtEveryBlockBoundary() {
		for count in [0, 1, 55, 56, 57, 63, 64, 65, 119, 120, 128, 1000] {
			let data = Data((0..<count).map { UInt8(truncatingIfNeeded: $0) })
			var hasher = SHA256()
			for byte in data { hasher.update(data: Data([byte])) }
			XCTAssertEqual(hasher.finalize(), SHA256.hash(data: data), "\(count) bytes")
		}
	}

	func testTypeIdentitySeparatesBooleansFromNumbers() throws {
		let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(#"{"flag":true,"one":1}"#.utf8)) as? [String: Any])
		XCTAssertEqual(CFGetTypeID(try XCTUnwrap(object["flag"] as? NSNumber)), CFBooleanGetTypeID())
		XCTAssertNotEqual(CFGetTypeID(try XCTUnwrap(object["one"] as? NSNumber)), CFBooleanGetTypeID())
		XCTAssertEqual(CFGetTypeID(NSNumber(value: false)), CFBooleanGetTypeID())
		XCTAssertNotEqual(CFGetTypeID(NSNumber(value: 0)), CFBooleanGetTypeID())
	}

	func testExclusiveRenameAndLinkRefusalKeepTheirContract() throws {
		let root = NSTemporaryDirectory() + "shim-self-" + UUID().uuidString
		try FileManager.default.createDirectory(atPath: root + "/real", withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(atPath: root) }
		_ = FileManager.default.createFile(atPath: root + "/real/a", contents: Data())
		_ = FileManager.default.createFile(atPath: root + "/b", contents: Data())
		XCTAssertEqual(renamex_np(root + "/real/a", root + "/b", RENAME_EXCL), -1)
		XCTAssertEqual(errno, EEXIST)
		XCTAssertEqual(renamex_np(root + "/b", root + "/c", RENAME_EXCL), 0)
		XCTAssertEqual(symlink(root + "/real", root + "/link"), 0)
		XCTAssertEqual(DarwinShim.open(root + "/link/a", O_RDONLY | O_NOFOLLOW_ANY), -1)
		XCTAssertEqual(errno, ELOOP)
		let through = DarwinShim.open(root + "/link/a", O_RDONLY | O_NOFOLLOW)
		XCTAssertGreaterThanOrEqual(through, 0, "O_NOFOLLOW only looks at the last component")
		close(through)
		let real = try XCTUnwrap(realpath(root + "/real/a", nil))
		defer { free(real) }
		let direct = DarwinShim.open(real, O_RDONLY | O_NOFOLLOW_ANY)
		XCTAssertGreaterThanOrEqual(direct, 0)
		errno = 0
		XCTAssertNil(acl_get_fd_np(direct, ACL_TYPE_EXTENDED))
		XCTAssertEqual(errno, ENOENT)
		close(direct)
	}

	private func spawn(_ script: String, flags: Int32, keeping kept: [Int32] = []) -> (status: Int32, child: pid_t) {
		var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?, child: pid_t = 0
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		XCTAssertEqual(posix_spawnattr_init(&attributes), 0)
		defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
		XCTAssertEqual(posix_spawnattr_setflags(&attributes, Int16(flags)), 0)
		for descriptor in kept { XCTAssertEqual(posix_spawn_file_actions_adddup2(&actions, descriptor, descriptor), 0) }
		var argv: [UnsafeMutablePointer<CChar>?] = ["/bin/sh", "-c", script].map { (text: String) in strdup(text) } + [nil]
		defer { argv.forEach { free($0) } }
		return (posix_spawn(&child, "/bin/sh", &actions, &attributes, &argv, nil), child)
	}

	func testASuspendedChildRunsNothingBeforeItsContinue() throws {
		let marker = NSTemporaryDirectory() + "shim-suspended-" + UUID().uuidString
		defer { unlink(marker) }
		let (status, child) = spawn(": > '\(marker)'; exit 7", flags: POSIX_SPAWN_START_SUSPENDED)
		XCTAssertEqual(status, 0)
		usleep(100_000)
		XCTAssertEqual(access(marker, F_OK), -1)
		XCTAssertTrue(try String(contentsOfFile: "/proc/\(child)/comm", encoding: .utf8).hasPrefix("sh"), "the image is loaded")
		XCTAssertEqual(kill(child, SIGCONT), 0)
		var raw: Int32 = 0
		XCTAssertEqual(waitpid(child, &raw, 0), child)
		XCTAssertEqual(raw, 7 << 8)
		XCTAssertEqual(access(marker, F_OK), 0)
	}

	/// One process by its number: itself, then its parent, and nothing once it is gone.
	func testTheKernelNamesTheParentOfAProcess() {
		func parent(of process: pid_t) -> pid_t? {
			var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, process], answer = kinfo_proc(), size = MemoryLayout<kinfo_proc>.size
			XCTAssertEqual(sysctl(&query, u_int(query.count), &answer, &size, nil, 0), 0)
			guard size > 0 else { return nil }
			XCTAssertEqual(answer.kp_proc.p_pid, process)
			return answer.kp_eproc.e_ppid
		}
		XCTAssertEqual(parent(of: getpid()), getppid())
		let (status, child) = spawn("read never", flags: POSIX_SPAWN_START_SUSPENDED)
		XCTAssertEqual(status, 0)
		XCTAssertEqual(parent(of: child), getpid())
		kill(child, SIGKILL)
		var raw: Int32 = 0
		XCTAssertEqual(waitpid(child, &raw, 0), child)
		XCTAssertNil(parent(of: child))
	}

	func testOnlyNamedDescriptorsSurviveAClosingSpawn() throws {
		var pair: [Int32] = [0, 0]
		XCTAssertEqual(pipe(&pair), 0)
		defer { close(pair[0]); close(pair[1]) }
		for (kept, expected) in [([pair[0]], Int32(0)), ([], Int32(1))] {
			let (status, child) = spawn("[ -e /proc/self/fd/\(pair[0]) ] && [ ! -e /proc/self/fd/\(pair[1]) ]",
				flags: POSIX_SPAWN_CLOEXEC_DEFAULT, keeping: kept)
			XCTAssertEqual(status, 0)
			var raw: Int32 = 0
			XCTAssertEqual(waitpid(child, &raw, 0), child)
			XCTAssertEqual(raw >> 8, expected)
		}
	}

	func testDirectorySourceNamesEntryRenameAndRemovalEvents() throws {
		let root = NSTemporaryDirectory() + "shim-source-" + UUID().uuidString
		XCTAssertEqual(mkdir(root, 0o700), 0)
		let descriptor = DarwinShim.open(root, O_EVTONLY | O_CLOEXEC)
		let queue = DispatchQueue(label: "shim-self-test"), received = DispatchSemaphore(value: 0), closed = DispatchSemaphore(value: 0)
		var seen: [DispatchSource.FileSystemEvent] = []
		let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: queue)
		source.setEventHandler { seen.append(source.data); received.signal() }
		source.setCancelHandler { close(descriptor); closed.signal() }
		source.resume()
		func next(_ change: () -> Void) -> DispatchSource.FileSystemEvent? {
			change()
			return received.wait(timeout: .now() + 5) == .success ? queue.sync { seen.removeFirst() } : nil
		}
		XCTAssertEqual(next { XCTAssertEqual(mkdir(root + "/a", 0o700), 0) }, .write)
		XCTAssertEqual(next { XCTAssertEqual(rmdir(root + "/a"), 0) }, .write)
		XCTAssertEqual(next { XCTAssertEqual(rename(root, root + "-moved"), 0) }, .rename)
		XCTAssertEqual(next { XCTAssertEqual(rmdir(root + "-moved"), 0) }, .delete)
		source.cancel()
		XCTAssertEqual(closed.wait(timeout: .now() + 5), .success)
	}
}
