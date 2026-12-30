// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeHelperSiteTests.swift

// ==============================================================================
// MODULE: Owned Runtime Helper Site Tests
// DESCRIPTION:
// Who the administrator's helper is: root on both sides, under its own name, from
// an application bundle. What it holds of a folder: everything in it unless told
// otherwise. And how an installer and a launcher open the file between them.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeHelperSiteTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock
	private var parent: URL!

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }

	func testOnlyRootFromTheHelpersOwnBundleIsTheAdministratorsHelper() {
		var site = OwnedRuntimeHelperSite()
		func answer(users: (uid_t, uid_t) = (0, 0), name: String? = Identifiers.SigningIds.runtimeInstaller, bundle: String = "/a/Helper.app") -> (root: Bool, helper: Bool) {
			site.surroundings.users = { (real: users.0, effective: users.1) }
			site.surroundings.identifier = { name }
			site.surroundings.bundle = { URL(fileURLWithPath: bundle) }
			return (site.runsAsRoot(), site.isAdministratorHelper())
		}
		XCTAssertTrue(answer() == (true, true))
		for users: (uid_t, uid_t) in [(0, 1), (1, 0), (501, 501)] { XCTAssertTrue(answer(users: users) == (false, false), "\(users)") }
		for name in [nil, Identifiers.BundleIds.launcher] { XCTAssertTrue(answer(name: name) == (true, false), name ?? "no name") }
		for bundle in ["/a/Helper", "/a/Helper.bundle"] { XCTAssertTrue(answer(bundle: bundle) == (true, false), bundle) }
	}

	func testATreeOfTheSiteHoldsWhatIsInsideUnlessToldOtherwise() throws {
		var site = OwnedRuntimeHelperSite()
		site.protected = false
		let inside = parent.appendingPathComponent("inside")
		for (whole, holds) in [(true, false), (false, true)] {
			try Data("before".utf8).write(to: inside)
			let tree = whole ? try site.tree(parent) : try site.tree(parent, includeChildren: false)
			defer { XCTAssertTrue(tree.releaseOwnedDescriptors()) }
			let file = Darwin.open(inside.path, O_WRONLY | O_TRUNC)
			XCTAssertGreaterThanOrEqual(file, 0)
			Darwin.close(file)
			XCTAssertEqual((try? tree.verifyAnchor()) != nil, true)
			// The folder's own dates did not move: only the file inside changed.
			XCTAssertEqual((try? tree.verify()) != nil, holds, whole ? "with its files" : "the folder alone")
		}
	}

	/// An exclusive hold on a shared disk needs a file open for writing; a launcher only ever reads it.
	func testTheInstallerHoldsTheFileForWritingAndALauncherForReading() throws {
		for (exclusive, create, access) in [(true, true, O_RDWR), (true, false, O_RDWR), (false, false, O_RDONLY)] {
			let held = try Lock.fixtureAcquire(parent: parent, exclusive: exclusive, create: create)
			defer { XCTAssertTrue(held.retire()) }
			let file = try XCTUnwrap(Mirror(reflecting: held).children.first { $0.label == "descriptor" }?.value as? Int32)
			XCTAssertEqual(fcntl(file, F_GETFL) & O_ACCMODE, access, "exclusive \(exclusive), made here \(create)")
			XCTAssertNotEqual(fcntl(file, F_GETFD) & FD_CLOEXEC, 0, "no program started meanwhile keeps it")
		}
	}
}
#endif
