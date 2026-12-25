// tools/mutation/swift/shims/Network/Network.swift
//
// MODULE: Network
// DESCRIPTION:
// NWConnection's shape. Its state machine belongs to Network.framework, so starting one stops the process.

import Dispatch
import NeedsMac

public enum NWEndpoint {
	public struct Port: RawRepresentable { public let rawValue: UInt16; public init?(rawValue: UInt16) { self.rawValue = rawValue } }
	public struct Host { public init(_ name: String) {} }
}
public struct NWParameters { public static var tcp: NWParameters { NWParameters() } }
public final class NWConnection {
	public enum State { case setup, waiting(Error), preparing, ready, failed(Error), cancelled }
	public var stateUpdateHandler: ((State) -> Void)?
	public init(host: NWEndpoint.Host, port: NWEndpoint.Port, using: NWParameters) {}
	public func start(queue: DispatchQueue) { needsMac() }
	public func cancel() { needsMac() }
}
