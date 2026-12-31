// swift-tools-version: 6.0
// packages/features/hotstrings/Package.swift

import PackageDescription

// Its tests run with those of the keyboard (ExchangeTests.swift).
let package = Package(
	name: "ErgoptiHotstrings",
	platforms: [.iOS(.v16), .macOS(.v13)],
	products: [.library(name: "ErgoptiHotstrings", targets: ["ErgoptiHotstrings"])],
	targets: [.target(name: "ErgoptiHotstrings", path: "src/ios/engine")]
)
