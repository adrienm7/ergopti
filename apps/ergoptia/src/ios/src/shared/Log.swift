// apps/ergoptia/src/ios/src/shared/Log.swift

import Foundation
import KeyboardCore
import os

/// The log of this process, the app or the keyboard, each in its own folder: a file that says no typed text, and the log of
/// iOS, which alone gets what an error says, since it may quote the user.
enum Log {
	private static let folder = Store.apartFolder.appendingPathComponent("logs")
	static let files = KeyboardLog(folder: folder) { Store.log.error("the logs are not kept: \($0)") }
	/// Local state: the version that ran last, and whether the keyboard was on the screen.
	private static let versionKey = "logsVersion", shownKey = "logsShown"

	private static func say(_ variant: KeyboardLog.Variant, _ module: String, _ text: String) {
		let level: OSLogType = variant == .error ? .error : variant == .warn ? .default : .info
		Store.log.log(level: level, "[\(variant.rawValue, privacy: .public)] [\(module, privacy: .public)] \(text, privacy: .public)")
		files.say(variant, module, text)
	}

	static func info(_ module: String, _ text: String) { say(.info, module, text) }
	static func start(_ module: String, _ text: String) { say(.start, module, text) }
	static func success(_ module: String, _ text: String) { say(.success, module, text) }
	static func warn(_ module: String, _ text: String) { say(.warn, module, text) }

	/// - Parameter error: Told by its domain and its code; iOS alone keeps its words.
	static func error(_ module: String, _ text: String, _ error: Error? = nil) {
		guard let error else { return say(.error, module, text) }
		let known = error as NSError
		say(.error, module, "\(text) (\(known.domain) \(known.code))")
		Store.log.error("\(error)")
	}

	/// What the process cannot go on without.
	static func fatal(_ module: String, _ text: String, _ error: Error) -> Never {
		Log.error(module, text, error)
		files.wait()
		fatalError("\(text) \(error)")
	}

	/// The model Apple gives this device, « iPhone17,1 ».
	static let device: String = {
		var system = utsname()
		uname(&system)
		return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
	}()

	// ======= Life of the process =======

	/// Says once which version runs, whether it is a new one, and whether the last process ended under the fingers of the user.
	static let begins: Void = {
		let kept = UserDefaults.standard
		let (now, before) = (Bundle.version, kept.string(forKey: versionKey))
		if kept.bool(forKey: shownKey) { Log.warn("process", "The last process ended while the keyboard was on the screen.") }
		Log.info("process", "Process started, version \(now), iOS \(ProcessInfo.processInfo.operatingSystemVersionString).")
		if let before, before != now { Log.info("process", "Updated from \(before) to \(now).") }
		kept.set(now, forKey: versionKey)
		kept.set(false, forKey: shownKey)
	}()

	/// The keyboard comes on the screen, or leaves it: iOS says to nobody that it ended a keyboard that took too much memory.
	static func isShown(_ isShown: Bool) { UserDefaults.standard.set(isShown, forKey: shownKey) }

	/// Erases the logs written before the user asked to, once for each time they ask.
	static func forget(asked: Date?) {
		let key = "logsForgotten"
		guard let asked, asked != UserDefaults.standard.object(forKey: key) as? Date else { return }
		files.forget()
		UserDefaults.standard.set(asked, forKey: key)
	}
}
