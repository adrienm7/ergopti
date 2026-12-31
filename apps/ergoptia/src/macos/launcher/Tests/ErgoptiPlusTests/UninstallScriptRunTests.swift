// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/UninstallScriptRunTests.swift

// ==============================================================================
// MODULE: Uninstall Script Run Tests
// DESCRIPTION:
// The one script that runs with administrator rights, run for real by a shell on a
// disposable copy of the system's folders: what it removes, and what stays.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class UninstallScriptRunTests: XCTestCase {
	private var root: URL!
	private var library: URL { root.appendingPathComponent("Library") }

	override func setUpWithError() throws {
		root = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: library, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	private func moved(_ path: String) -> String { root.path + path }

	private func write(_ path: String) throws {
		let file = URL(fileURLWithPath: moved(path))
		try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data("x".utf8).write(to: file)
	}

	/// Everything under the copy of the system's folder, a link counted as itself.
	private func left() throws -> Set<String> {
		Set(try FileManager.default.subpathsOfDirectory(atPath: library.path))
	}

	/// The script with every system folder moved into the disposable one. `launchctl` writes what it is asked, and
	/// ends the stop of this job with an error.
	private func runScript(refusing job: String? = nil) throws -> (status: Int32, asked: [String]) {
		let launchctl = root.appendingPathComponent("launchctl"), asked = root.appendingPathComponent("asked")
		try Data("""
		#!/bin/sh
		echo "$*" >> '\(asked.path)'
		[ "$*" != 'bootout system/\(job ?? "none")' ]
		""".utf8).write(to: launchctl)
		try Data().write(to: asked)
		XCTAssertEqual(chmod(launchctl.path, 0o755), 0)
		let script = OwnedRuntimeUninstall.script()
			.replacingOccurrences(of: "/Library/", with: moved("/Library/"))
			.replacingOccurrences(of: "/bin/launchctl", with: "'" + launchctl.path + "'")
		// Nothing runs unless every system folder was moved.
		try OwnedRuntimeFixtureDirectory.requireMoved(script, below: root)
		let shell = Process()
		shell.executableURL = URL(fileURLWithPath: "/bin/sh")
		shell.arguments = ["-c", script]
		try shell.run()
		shell.waitUntilExit()
		return (shell.terminationStatus, try String(contentsOf: asked, encoding: .utf8).split(separator: "\n").map(String.init))
	}

	private func install() throws -> [(label: String, plist: String)] {
		let jobs = OwnedRuntimeUninstall.jobs + OwnedRuntimeUninstall.formerJobs
		for job in jobs { try write(job.plist) }
		try write(OwnedRuntimeUninstall.runtimeDirectory + "/bin/program")
		for folder in OwnedRuntimeUninstall.formerFolders { try write(folder + "/Runtime/bin/program") }
		try write("/Library/LaunchDaemons/com.example.other.plist")
		try write("/Library/Application Support/Other/file")
		return jobs
	}

	/// This computer's own folders are safe from these tests, also when the disposable copy is below a Library itself.
	func testAScriptWithASystemFolderLeftIsNeverRun() throws {
		let below = URL(fileURLWithPath: "/home/someone/Library/Caches/copy")
		try OwnedRuntimeFixtureDirectory.requireMoved("rm -rf '\(below.path)/Library/Some'; '\(below.path)/launchctl'", below: below)
		for left in ["rm -rf /Library/Some", "rm -rf '\(below.path)/Library/Some' /Library/Other"] {
			XCTAssertThrowsError(try OwnedRuntimeFixtureDirectory.requireMoved(left, below: below), left)
		}
	}

	func testTheScriptRemovesEveryRuntimeAndNothingElse() throws {
		let jobs = try install()
		let (status, asked) = try runScript()
		XCTAssertEqual(status, 0)
		XCTAssertEqual(asked, jobs.flatMap { ["print system/" + $0.label, "bootout system/" + $0.label] })
		let owned = OwnedRuntimeUninstall.ownedFolder.replacingOccurrences(of: "/Library/", with: "")
		XCTAssertEqual(try left(), ["LaunchDaemons", "LaunchDaemons/com.example.other.plist", "Application Support",
			"Application Support/Other", "Application Support/Other/file", owned])
	}

	func testAJobThatDoesNotStopKeepsItsFilesAndAllThatFollow() throws {
		_ = try install()
		let before = try left()
		let (status, _) = try runScript(refusing: OwnedRuntimeUninstall.jobs[0].label)
		XCTAssertNotEqual(status, 0)
		XCTAssertEqual(try left(), before)
	}

	func testALinkInTheFormerFoldersPlaceIsNotFollowed() throws {
		_ = try install()
		let former = moved(OwnedRuntimeUninstall.formerFolders[0]), personal = root.appendingPathComponent("personal")
		try FileManager.default.removeItem(atPath: former)
		try FileManager.default.createDirectory(at: personal, withIntermediateDirectories: false)
		try Data("keep".utf8).write(to: personal.appendingPathComponent("letter"))
		XCTAssertEqual(symlink(personal.path, former), 0)
		XCTAssertEqual(try runScript().status, 77)
		XCTAssertTrue(FileManager.default.fileExists(atPath: personal.appendingPathComponent("letter").path))
		XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: former), personal.path)
	}
}
