// Sources/ErgoptiPlus/OwnedRuntimeInstallOwner.swift
// The signed products an owned runtime is made of, and the shape of their images. It publishes nothing.
import Foundation
import Security

/// Checks only: OwnedRuntimeFirstInstallOwner publishes, and no result here grants a start or a readiness.
enum OwnedRuntimeInstallOwner {
	private struct Product {
		let path: String, identifier: String, executableRelative: String?
	}
	// Fixed native product identity, rather than selectable paths or application defaults.
	private static let products = [
		Product(path: "Ergoptia-Remap-Core.app", identifier: Identifiers.SigningIds.remapCore, executableRelative: "Contents/MacOS/Ergoptia-Remap-Core"),
		Product(path: "Ergoptia-Remap-Console.app", identifier: Identifiers.SigningIds.remapConsole, executableRelative: "Contents/MacOS/Ergoptia-Remap-Console"),
		Product(path: "bin/ergoptia_remap_cli", identifier: Identifiers.SigningIds.remapCli, executableRelative: nil)
	]
	/// What the system answers about the signature of a file or a bundle.
	struct Signatures {
		/// The signing certificate of the code at this place, when it is validly signed for this role.
		var leaf: (URL, String) -> Data? = { path, identifier in
			var code: SecStaticCode?
			guard SecStaticCodeCreateWithPath(path as CFURL, [], &code) == errSecSuccess, let code,
				let role = OwnedRuntimePublisherSignature.Role(rawValue: identifier) else { return nil }
			return OwnedRuntimePublisherSignature.leaf(code, role: role)
		}
		/// Whether every architecture and nested code of it is valid under this identifier.
		var strictlyNamed: (URL, String) -> Bool = { path, identifier in
			var code: SecStaticCode?, requirement: SecRequirement?
			let expression = "identifier \"" + identifier + "\""
			let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
			guard SecStaticCodeCreateWithPath(path as CFURL, [], &code) == errSecSuccess, let code,
				SecRequirementCreateWithString(expression as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
			return SecStaticCodeCheckValidity(code, strict, requirement) == errSecSuccess
		}
	}
	/// Supporting validator only. The peer factory supplies its own fixed native protected tree and executing leaf.
	/// Calling this byte/signature inventory validator never constructs an installed peer or grants launch authority.
	static func validateInstalledProductsForPeer(at directory: URL, leaf: Data) throws {
		try validateProducts(at: directory, leaf: leaf)
	}
	/// Inert packaging validation reuses the actual parser/product roster and never calls a privileged factory.
	static func validateSignedProductsForBuild(at directory: URL, leaf: Data, signatures: Signatures = Signatures()) throws {
		try validateProducts(at: directory, leaf: leaf, signatures: signatures)
		for product in products {
			guard signatures.strictlyNamed(directory.appendingPathComponent(product.path), product.identifier) else {
				throw OwnedRuntimeInstallFailure.traced(.signature)
			}
		}
	}
	static func validateSignedInstallerForBuild(at helper: URL, leaf: Data, signatures: Signatures = Signatures()) throws {
		let identifier = Identifiers.SigningIds.runtimeInstaller
		guard helper.pathExtension == "app", Set(try FileManager.default.contentsOfDirectory(atPath: helper.path)) == ["Contents"] else {
			throw OwnedRuntimeInstallFailure.traced(.signature)
		}
		let contents = helper.appendingPathComponent("Contents", isDirectory: true)
		let names = Set(try FileManager.default.contentsOfDirectory(atPath: contents.path))
		let required: Set<String> = ["Info.plist", "MacOS", "Resources", "_CodeSignature"]
		guard names == required || names == required.union(["PkgInfo"]),
			try FileManager.default.contentsOfDirectory(atPath: contents.appendingPathComponent("MacOS").path) == ["Ergoptia-Runtime-Installer"],
			try FileManager.default.contentsOfDirectory(atPath: contents.appendingPathComponent("Resources").path) == ["OwnedRuntime"] else {
			throw OwnedRuntimeInstallFailure.traced(.signature)
		}
		if names.contains("PkgInfo") {
			guard try Data(contentsOf: contents.appendingPathComponent("PkgInfo")) == Data("APPL????".utf8) else { throw OwnedRuntimeInstallFailure.traced(.signature) }
		}
		guard signatures.strictlyNamed(helper, identifier), signatures.leaf(helper, identifier) == leaf,
			universalExecutable(try Data(contentsOf: contents.appendingPathComponent("MacOS/Ergoptia-Runtime-Installer"))) else {
			throw OwnedRuntimeInstallFailure.traced(.signature)
		}
		try validateSignedProductsForBuild(at: contents.appendingPathComponent("Resources/OwnedRuntime", isDirectory: true), leaf: leaf, signatures: signatures)
	}
	private static func validateProducts(at directory: URL, leaf: Data, signatures: Signatures = Signatures()) throws {
		guard Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)) == Set(["Ergoptia-Remap-Core.app", "Ergoptia-Remap-Console.app", "bin"]) else {
			throw OwnedRuntimeInstallFailure.traced(.signature)
		}
		guard try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("bin").path) == ["ergoptia_remap_cli"] else {
			throw OwnedRuntimeInstallFailure.traced(.signature)
		}
		for product in products {
			let bundle = directory.appendingPathComponent(product.path)
			guard signatures.leaf(bundle, product.identifier) == leaf else { throw OwnedRuntimeInstallFailure.traced(.signature) }
			let executable = product.executableRelative.map { bundle.appendingPathComponent($0) } ?? bundle
			let bytes = try Data(contentsOf: executable)
			guard universalExecutable(bytes) else { throw OwnedRuntimeInstallFailure.traced(.signature) }
		}
	}
	/// The fixed native module has its own exact bundle file type and signed role, never an executable grant.
	static func validateSignedInstalledSourceForBuild(at module: URL, leaf: Data, signatures: Signatures = Signatures()) throws {
		let identifier = Identifiers.SigningIds.installedPhysicalSource
		guard module.lastPathComponent == "installed_physical_source.so" else { throw OwnedRuntimeInstallFailure.traced(.signature) }
		let parent = try OwnedRuntimeInstallTree(root: module.deletingLastPathComponent(), protected: false)
		try parent.verify()
		guard signatures.strictlyNamed(module, identifier), signatures.leaf(module, identifier) == leaf,
			systemClosedBundleForInstalledSource(try Data(contentsOf: module)) else { throw OwnedRuntimeInstallFailure.traced(.signature) }
		try parent.verify()
		guard parent.releaseOwnedDescriptors() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
	}
	/// Both intended native slices and their load paths must be closed before these bytes can be published.
	/// Private/framework dependencies are unavailable until a signed packaging closure is implemented.
	private static func universalExecutable(_ data: Data) -> Bool { universalImage(data, expectedType: 2) }
	private static func universalImage(_ data: Data, expectedType: UInt32) -> Bool {
		func word(_ offset: Int, little: Bool) -> UInt32? {
			guard offset <= data.count - 4 else { return nil }
			let bytes = Array(data[offset..<(offset + 4)])
			return little ? UInt32(bytes[3]) << 24 | UInt32(bytes[2]) << 16 | UInt32(bytes[1]) << 8 | UInt32(bytes[0])
				: UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
		}
		func wide(_ offset: Int, little: Bool) -> UInt64? {
			guard let first = word(offset, little: little), let second = word(offset + 4, little: little) else { return nil }
			return little ? UInt64(second) << 32 | UInt64(first) : UInt64(first) << 32 | UInt64(second)
		}
		func systemPath(_ path: String, rpath: Bool = false) -> Bool {
			guard !path.contains("//"), path.split(separator: "/").allSatisfy({ $0 != "." && $0 != ".." }) else { return false }
			if rpath { return path == "/usr/lib/swift" || path == "/System/Library/Frameworks" }
			return path.hasPrefix("/usr/lib/") || path.hasPrefix("/System/Library/Frameworks/")
		}
		func thin(offset: Int, size: Int, cpu: UInt32) -> Bool {
			guard size >= 32, let magic = word(offset, little: false),
				magic == 0xcffaedfe || magic == 0xfeedfacf else { return false }
			let little = magic == 0xcffaedfe
			guard word(offset + 4, little: little) == cpu, word(offset + 12, little: little) == expectedType,
				let commands = word(offset + 16, little: little), commands <= 128,
				let commandBytes = word(offset + 20, little: little), commandBytes <= 65536,
				Int(commandBytes) <= size - 32 else { return false }
			var cursor = offset + 32
			let end = cursor + Int(commandBytes)
			for _ in 0..<commands {
				guard let command = word(cursor, little: little), let length = word(cursor + 4, little: little),
					length >= 8, length % 8 == 0, Int(length) <= end - cursor else { return false }
				let load = [UInt32(0xc), 0x80000018, 0x8000001f, 0x80000023, 0x20].contains(command)
				if load || command == 0x8000001c || command == 0xe {
					let minimum = load ? 24 : 12
					guard Int(length) >= minimum, let name = word(cursor + 8, little: little),
						Int(name) >= minimum, name < length else { return false }
					let bytes = data[(cursor + Int(name))..<(cursor + Int(length))]
					guard let zero = bytes.firstIndex(of: 0),
						let path = String(data: Data(bytes[..<zero]), encoding: .utf8) else { return false }
					if command == 0xe { guard path == "/usr/lib/dyld" else { return false } }
					else { guard systemPath(path, rpath: command == 0x8000001c) else { return false } }
				} else {
					// Only known non-path commands are admitted. DYLD_ENVIRONMENT and unclassified commands refuse.
					let ordinary: Set<UInt32> = [0x19, 0x2, 0xb, 0x1b, 0x1d, 0x26, 0x29, 0x32,
						0x24, 0x80000022, 0x22, 0x80000028, 0x80000033, 0x80000034, 0x1a, 0x16, 0x2a, 0x2b]
					guard ordinary.contains(command) else { return false }
				}
				cursor += Int(length)
			}
			return cursor == end
		}
		guard let magic = word(0, little: false) else { return false }
		let little = magic == 0xbebafeca || magic == 0xbfbafeca
		let fat64 = magic == 0xcafebabf || magic == 0xbfbafeca
		guard [UInt32(0xcafebabe), 0xcafebabf, 0xbebafeca, 0xbfbafeca].contains(magic),
			word(4, little: little) == 2 else { return false }
		var cpus = Set<UInt32>(), ranges: [Range<Int>] = []
		let stride = fat64 ? 32 : 20, header = 8 + 2 * stride
		for index in 0..<2 {
			let record = 8 + index * stride
			guard let cpu = word(record, little: little), [UInt32(0x01000007), 0x0100000c].contains(cpu), cpus.insert(cpu).inserted else { return false }
			let rawOffset = fat64 ? wide(record + 8, little: little) : word(record + 8, little: little).map(UInt64.init)
			let rawSize = fat64 ? wide(record + 16, little: little) : word(record + 12, little: little).map(UInt64.init)
			guard let rawOffset, let rawSize, rawOffset >= UInt64(header), rawOffset <= UInt64(data.count),
				rawSize <= UInt64(data.count) - rawOffset else { return false }
			let offset = Int(rawOffset), size = Int(rawSize), range = offset..<(offset + size)
			guard !ranges.contains(where: { $0.overlaps(range) }), thin(offset: offset, size: size, cpu: cpu) else { return false }
			ranges.append(range)
		}
		return true
	}
	/// Administrative staging admits only the same reviewed two-slice closed load inventory.
	/// This byte-shape seam supplies no signer, consent, installed principal or runtime readiness.
	static func systemClosedExecutableForInstaller(_ data: Data) -> Bool { universalExecutable(data) }
	/// Exact native bundle shape only; it supplies no signer, installed owner or load/READY authority.
	static func systemClosedBundleForInstalledSource(_ data: Data) -> Bool { universalImage(data, expectedType: 8) }
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	/// Shape controls supply no production principal, signer or installer authority.
	static func fixtureSystemClosedExecutable(_ data: Data) -> Bool { universalExecutable(data) }
	#endif
}
