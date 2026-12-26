// packages/features/dictionary/src/ios/image/main.swift

import ErgoptiDictionary
import Foundation

// Writes the image of one language that the keyboard maps:
// vocabulary-image <charset.txt> <language>.txt <context.txt> <image>

/// Ends the program with a message for the build that started it.
func fail(_ message: String) -> Never {
	FileHandle.standardError.write(Data("vocabulary-image: \(message)\n".utf8))
	exit(1)
}

let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard arguments.count == 4 else { fail("charset, dictionary, context and image expected") }
do {
	let letters = try Letters(String(contentsOf: arguments[0], encoding: .utf8))
	let image = try VocabularyImage.build(
		dictionary: [UInt8](Data(contentsOf: arguments[1])), context: [UInt8](Data(contentsOf: arguments[2])),
		letters: letters
	)
	try Data(image).write(to: arguments[3])
} catch {
	fail("\(error)")
}
