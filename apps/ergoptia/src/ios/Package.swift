// swift-tools-version: 6.0
// apps/ergoptia/src/ios/Package.swift

import PackageDescription

// What the keyboard decides, without the screen: it builds and runs its tests on Linux too.
let package = Package(
	name: "KeyboardCore",
	platforms: [.iOS(.v16), .macOS(.v13)],
	products: [.library(name: "KeyboardCore", targets: ["KeyboardCore"])],
	dependencies: [
		.package(path: "../../../../packages/features/dictionary"), .package(path: "../../../../packages/features/handwriting")
	],
	targets: [
		.target(
			name: "KeyboardCore",
			dependencies: [
				.product(name: "ErgoptiDictionary", package: "dictionary"),
				.product(name: "ErgoptiHandwriting", package: "handwriting")
			],
			path: "src/core"
		),
		.testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"], path: "tests/unit")
	]
)
