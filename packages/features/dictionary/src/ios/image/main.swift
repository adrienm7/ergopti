// packages/features/dictionary/src/ios/image/main.swift

import ErgoptiDictionary
import Foundation

// Writes what the keyboard maps of one language, its image and the tree of its words:
// vocabulary-image <charset.txt> <language>.txt <context.txt> <image> <tree>

/// Ends the program with a message for the build that started it.
func fail(_ message: String) -> Never {
	FileHandle.standardError.write(Data("vocabulary-image: \(message)\n".utf8))
	exit(1)
}

let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard arguments.count == 5 else { fail("charset, dictionary, context, image and tree expected") }
do {
	let letters = try Letters(String(contentsOf: arguments[0], encoding: .utf8))
	let image = try VocabularyImage.build(
		dictionary: [UInt8](Data(contentsOf: arguments[1])), context: [UInt8](Data(contentsOf: arguments[2])),
		letters: letters
	)
	try Data(image).write(to: arguments[3])
	try Data(WordTree.build(Vocabulary(WordFile(image)))).write(to: arguments[4])
} catch {
	fail("\(error)")
}
