// apps/ergoptia/src/ios/tests/unit/TestChecks.swift

import Foundation

@testable import KeyboardCore

#if canImport(CryptoKit)
	/// On a Mac the tests use what the application uses.
	typealias TestChecks = SystemChecks
#else
	/// Linux has neither CryptoKit nor Compression: openssl and gzip answer the same questions.
	struct TestChecks: FileChecks {
		private struct Failed: Error {}

		private func run(_ program: String, _ arguments: [String], input: Data) throws -> Data {
			let process = Process()
			process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
			process.arguments = [program] + arguments
			let folder = FileManager.default.temporaryDirectory
			let file = folder.appendingPathComponent(UUID().uuidString)
			try input.write(to: file)
			defer { try? FileManager.default.removeItem(at: file) }
			process.standardInput = try FileHandle(forReadingFrom: file)
			let output = Pipe()
			process.standardOutput = output
			process.standardError = FileHandle.nullDevice
			try process.run()
			let said = output.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			guard process.terminationStatus == 0 else { throw Failed() }
			return said
		}

		func digest(_ bytes: Data) -> String {
			let said = try! run("openssl", ["dgst", "-sha256", "-r"], input: bytes)
			return String(String(decoding: said, as: UTF8.self).prefix(64))
		}

		/// The two numbers of a signature as openssl reads them: each a DER integer, in a sequence.
		private func der(_ raw: Data) -> Data {
			let numbers = [raw.prefix(raw.count / 2), raw.suffix(raw.count / 2)].map { half -> Data in
				var number = Data(half.drop { $0 == 0 })
				if number.first.map({ $0 >= 0x80 }) ?? true { number.insert(0, at: 0) }
				return Data([2, UInt8(number.count)]) + number
			}
			return Data([0x30, UInt8(numbers.map(\.count).reduce(0, +))]) + numbers.joined()
		}

		func isSigned(_ record: Data, by signature: Data, key: String) -> Bool {
			let folder = FileManager.default.temporaryDirectory
			let (sign, open) = (folder.appendingPathComponent(UUID().uuidString), folder.appendingPathComponent(UUID().uuidString))
			defer { for file in [sign, open] { try? FileManager.default.removeItem(at: file) } }
			do {
				try der(signature).write(to: sign)
				try Data("-----BEGIN PUBLIC KEY-----\n\(key)\n-----END PUBLIC KEY-----\n".utf8).write(to: open)
				_ = try run("openssl", ["dgst", "-sha256", "-verify", open.path, "-signature", sign.path], input: record)
				return true
			} catch { return false }
		}

		func inflated(_ stream: Data) throws -> Data {
			// gzip asks for its own header and sum: Python takes the stream alone.
			try run("python3", ["-c", "import sys,zlib; sys.stdout.buffer.write(zlib.decompress(sys.stdin.buffer.read(), -15))"], input: stream)
		}
	}
#endif
