// swift-tools-version: 6.0
// packages/services/search/Package.swift

import PackageDescription

let package = Package(
	name: "ErgoptiSearch",
	platforms: [.iOS(.v16), .macOS(.v13)],
	products: [.library(name: "ErgoptiSearch", targets: ["ErgoptiSearch"])],
	targets: [
		// The engine and the data made for it, in the two folders every module has.
		.target(
			name: "ErgoptiSearch",
			path: ".",
			exclude: [
				"_generated/android", "catalog", "src/android", "src/common", "src/node", "tests", "CHANGELOG.md", "README.fr.md", "README.md",
				"competitors.fr.json", "competitors.json", "module.json", "package.json"
			],
			sources: ["src/ios/engine", "_generated/ios/engine"]
		),
		.executableTarget(name: "ReplaySearchCases", dependencies: ["ErgoptiSearch"], path: "tests/ios/unit")
	]
)
