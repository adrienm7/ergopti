// tools/mutation/swift/module/NativeFieldNames.swift
//
// Compiled into the launcher's scratch module, not into the Darwin shim: Swift 6.1
// intermittently misses members that another module adds to an imported C structure
// when it compiles files in batches.

import Darwin

// ===== Names of one field on both systems =====

extension stat {
	var st_mtimespec: timespec { get { st_mtim } set { st_mtim = newValue } }
	var st_ctimespec: timespec { get { st_ctim } set { st_ctim = newValue } }
}

/// The BSD length byte has no Linux field: the kernel takes the length from the call's own argument.
extension sockaddr_in {
	var sin_len: UInt8 { get { UInt8(MemoryLayout<sockaddr_in>.size) } set { _ = newValue } }
}
extension sockaddr_un {
	var sun_len: UInt8 { get { UInt8(MemoryLayout<sockaddr_un>.size) } set { _ = newValue } }
}
