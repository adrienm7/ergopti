// apps/ergoptia/src/ios/src/keyboard/Memory.swift

import Darwin

/// What the keyboard holds in memory, counted as iOS does when it ends a keyboard that holds too much.
enum Memory {
	/// Now, and at most since the process began; nil when iOS does not say.
	static var now: (kilobytes: Int, peak: Int)? {
		var info = task_vm_info_data_t()
		var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
		let result = withUnsafeMutablePointer(to: &info) { pointer in
			pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
				task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
			}
		}
		guard result == KERN_SUCCESS else { return nil }
		return (Int(info.phys_footprint / 1024), Int(info.ledger_phys_footprint_peak / 1024))
	}

	/// Says it in the log that the simulator job keeps, as Pace does.
	static func log(_ moment: String) {
		#if DEBUG || MEASURED
			guard let now else { return Store.log.error("memory not measured") }
			Store.log.notice("memory \(moment, privacy: .public): \(now.kilobytes) KB, at most \(now.peak) KB")
		#endif
	}
}
