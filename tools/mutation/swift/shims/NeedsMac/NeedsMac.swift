// tools/mutation/swift/shims/NeedsMac/NeedsMac.swift

import CNeedsMac

/// Ends the process, naming the native entry point it reached; see CNeedsMac.c.
public func needsMac(_ entry: String = #function) -> Never { ergopti_needs_mac(entry) }
