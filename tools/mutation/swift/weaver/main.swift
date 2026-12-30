// tools/mutation/swift/weaver/main.swift
//
// Lists the mutants of Swift files and weaves them into one copy of each file,
// behind a switch read at run time: one compiled test program then answers for all
// of them. Reads one JSON request on standard input, prints one JSON answer.

import Foundation

/// One file to read, and the mutants of it the compiler refused behind the switch.
struct Request: Decodable {
	let files: [String]
	let refused: [Int]
}

struct Answer: Encodable {
	var mutants: [Mutant] = []
	/// The woven sources by path.
	var woven: [String: String] = [:]
	/// The parts of each woven source, with the mutants that wrote them.
	var spans: [String: [Span]] = [:]
}

func answer(_ request: Request) throws -> Answer {
	var result = Answer()
	let refused = Set(request.refused)
	for path in request.files {
		let source = try Source(path: path)
		let found = try list(source, first: result.mutants.count)
		result.mutants += found.map(\.mutant)
		var weaver = Weaver(source: source)
		weaver.write(found.filter { $0.mutant.form == .woven && !refused.contains($0.mutant.id) })
		result.woven[path] = String(decoding: weaver.output, as: UTF8.self)
		result.spans[path] = weaver.spans
	}
	return result
}

do {
	let request = try JSONDecoder().decode(Request.self, from: FileHandle.standardInput.readDataToEndOfFile())
	FileHandle.standardOutput.write(try JSONEncoder().encode(answer(request)))
} catch {
	FileHandle.standardError.write(Data("weaver: \(error)\n".utf8))
	exit(1)
}
