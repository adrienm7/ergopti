// swift-tools-version: 6.0
// packages/features/handwriting/Package.swift

import PackageDescription

let package = Package(
	name: "ErgoptiHandwriting",
	platforms: [.iOS(.v16), .macOS(.v13)],
	products: [
		.library(name: "ErgoptiHandwriting", targets: ["ErgoptiHandwriting"])
	],
	targets: [
		.target(name: "ErgoptiHandwriting", path: "src/ios/engine")
	]
)
