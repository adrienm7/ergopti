// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AdministratorRoomFixture.swift

// ==============================================================================
// MODULE: Administrator Room Fixture
// DESCRIPTION:
// The staged helper of OwnedRuntimeHelperFixture in a room where its files really
// belong to root and must, with the means to put another file over one of them.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
@testable import ErgoptiPlus

#if os(Linux)
@_silgen_name("mount") private func show(_ source: UnsafePointer<CChar>, _ place: UnsafePointer<CChar>, _ kind: UnsafePointer<CChar>?,
	_ flags: UInt, _ data: UnsafeRawPointer?) -> Int32
#endif

extension AdministratorRoom {
	/// The helper with every file and folder root's own.
	func administratorsHelper() throws -> OwnedRuntimeHelperFixture {
		let fixture = try OwnedRuntimeHelperFixture()
		fixture.site.helper.protected = true
		return fixture
	}
	#if os(Linux)
	/// Shows a file at the place of another one, which stays hidden under it.
	func lay(_ file: String, over place: String) -> Bool { show(file, place, nil, 0x1000, nil) == 0 }
	/// Whether both files were written at the same moment of the system's clock, and have the same number if asked.
	private func areTwins(_ first: String, _ second: String, sameNumber: Bool) -> Bool {
		var a = stat(), b = stat()
		return lstat(first, &a) == 0 && lstat(second, &b) == 0 && a.st_size == b.st_size && (!sameNumber || a.st_ino == b.st_ino)
			&& a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec
			&& a.st_ctimespec.tv_sec == b.st_ctimespec.tv_sec && a.st_ctimespec.tv_nsec == b.st_ctimespec.tv_nsec
	}
	/// Writes the file with a twin of the same bytes and dates, beside it or, with the same number, on another volume.
	func twin(of path: String, onAnotherVolume: Bool) throws -> String {
		func write(_ file: String) {
			unlink(file)
			let new = Darwin.open(file, O_CREAT | O_WRONLY, 0o644)
			_ = Darwin.write(new, "service", 7)
			Darwin.close(new)
		}
		write(path)
		func number(_ file: String) -> UInt64 { var value = stat(); return lstat(file, &value) == 0 ? UInt64(value.st_ino) : 0 }
		// Both volumes give their numbers in order: the one behind catches up, then they go on together.
		let other = onAnotherVolume ? try namesake(of: path) + "-twin" : "/tmp/twin"
		for _ in 0..<500 {
			// What is removed gets a finer date than what is created: both go before either comes.
			unlink(path)
			unlink(other)
			write(path)
			write(other)
			if areTwins(path, other, sameNumber: onAnotherVolume) { return other }
			if onAnotherVolume && number(other) < number(path) { write(other) }
			if onAnotherVolume && number(path) < number(other) { write(path) }
		}
		throw POSIXError(.ENOENT)
	}
	/// Another file with the number of this one, on a volume of its own.
	func namesake(of path: String) throws -> String {
		var wanted = stat(), value = stat()
		let volume = "/tmp/volume-" + UUID().uuidString
		guard lstat(path, &wanted) == 0, mkdir(volume, 0o755) == 0, show("tmpfs", volume, "tmpfs", 0, nil) == 0 else { throw POSIXError(.EIO) }
		for number in 0..<200_000 {
			let file = volume + "/\(number)"
			Darwin.close(Darwin.open(file, O_CREAT | O_WRONLY, 0o644))
			guard lstat(file, &value) == 0 else { throw POSIXError(.EIO) }
			if value.st_ino == wanted.st_ino { return file }
			unlink(file)
		}
		throw POSIXError(.ENOENT)
	}
	#endif
}
#endif
