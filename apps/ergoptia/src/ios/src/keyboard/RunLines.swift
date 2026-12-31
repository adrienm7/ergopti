// apps/ergoptia/src/ios/src/keyboard/RunLines.swift

import Foundation

/// Keeps which lines of the keyboard ran, for the build that measures the tests (run-simulator.mjs). iOS starts the
/// keyboard and ends it at once: the file that a program writes by itself when it ends would never come.
enum RunLines {
	static func keep() {
		#if COVERED
			setFile(NSTemporaryDirectory() + "keyboard-\(ProcessInfo.processInfo.processIdentifier).profraw")
			if writeFile() != 0 { Store.log.error("the lines that ran are not kept") }
		#endif
	}

	#if COVERED
		@_silgen_name("__llvm_profile_set_filename")
		private static func setFile(_ path: UnsafePointer<CChar>)

		@_silgen_name("__llvm_profile_write_file")
		private static func writeFile() -> Int32
	#endif
}
