// tools/mutation/swift/shims/DarwinShim/PlainBundle.swift
//
// Foundation's own answers, for the launcher's module, which names them as a Mac does
// (module/MacBundle.swift).

import Foundation

public func programBundle() -> Bundle { Bundle.main }
public func bundleExecutable(_ bundle: Bundle) -> URL? { bundle.executableURL }
