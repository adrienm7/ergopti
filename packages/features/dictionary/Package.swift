// swift-tools-version: 6.0
// packages/features/dictionary/Package.swift

import PackageDescription

let package = Package(
	name: "ErgoptiDictionary",
	platforms: [.iOS(.v16), .macOS(.v13)],
	products: [
		.library(name: "ErgoptiDictionary", targets: ["ErgoptiDictionary"]),
		.executable(name: "vocabulary-image", targets: ["VocabularyImageTool"]),
		.executable(name: "word-replay", targets: ["ReplayContextCases"])
	],
	targets: [
		.target(name: "ErgoptiDictionary", path: "src/ios/engine"),
		.executableTarget(name: "VocabularyImageTool", dependencies: ["ErgoptiDictionary"], path: "src/ios/image"),
		.executableTarget(name: "ReplayContextCases", dependencies: ["ErgoptiDictionary"], path: "tests/ios/unit")
	]
)
