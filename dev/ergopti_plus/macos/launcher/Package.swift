// swift-tools-version:5.9
// apps/ergoptia/src/macos/launcher/Package.swift
//
// MODULE: ErgoptiPlus launcher Swift package
// DESCRIPTION:
// Builds the tiny native binary that lives at Ergoptia.app/Contents/MacOS/Ergoptia.
// Its interactive role hosts Sparkle and spawns embedded Hammerspoon with our
// config-dir override. The same signed executable also provides exact headless
// lease, revocation, guardian, status, and explicit settings roles that guard
// only ErgoptiPlus Karabiner generation variables.
// Hammerspoon itself stays untouched as a vendored .app inside Contents/Frameworks.
//
// FEATURES & RATIONALE:
// 1. Single executable authority: GUI launch and headless lease roles cannot
//    drift between separately installed or unsigned helper artifacts.
// 2. Sparkle via SPM: the official channel; pins one reviewed release so a
//    clean checkout cannot resolve a different updater implementation.
// 3. ErgoptiPlusTests: covers bundle validation, exact child environment, and
//    adversarial lease loss/process-isolation behavior.

import Foundation
import CoreFoundation
import PackageDescription

let launcherTestTargetPath = "Tests/ErgoptiPlusTests"

let package = Package(
	name: "ErgoptiPlus",
	platforms: [
		.macOS(.v11) // Sparkle 2.x baseline; matches Hammerspoon’s own floor.
	],
	products: [
		.executable(name: "ErgoptiPlus", targets: ["ErgoptiPlus"])
	],
	dependencies: [
		.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.5")
	],
	targets: [
		.target(
			name: "CPOSIXCompatibility",
			path: "Sources/CPOSIXCompatibility",
			publicHeadersPath: "include",
			cSettings: [.define("ERGOPTI_GUARDIAN_TEST_SUPPORT", .when(configuration: .debug))]
		),
		.executableTarget(
			name: "ErgoptiPlus",
			dependencies: [
				"CPOSIXCompatibility",
				.product(name: "Sparkle", package: "Sparkle")
			],
			path: "Sources/ErgoptiPlus",
			swiftSettings: [
				.define("ERGOPTI_GUARDIAN_TEST_SUPPORT", .when(configuration: .debug))
			],
			linkerSettings: [
				.linkedFramework("Security"),
				// ScreenCaptureKit only exists from macOS 12.3 and is used from 14
				// (ScreenVisionCaptureKit.swift): weak, so the launcher still loads on 11.
				.unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "ScreenCaptureKit"]),
				// dyld resolves @rpath by walking each entry in LC_RPATH; without
				// this entry the loader cannot find Sparkle.framework at runtime
				// because SPM does not inject this path automatically for dynamic
				// frameworks that land in Contents/Frameworks/ (not next to the binary).
				.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
				// A release carries no debug map: it names object files of the build
				// machine that no user has, 0.7 MB in each of the two copies the app
				// ships. The function names stay, so crash reports still name them.
				.unsafeFlags(["-Xlinker", "-S"], .when(configuration: .release))
			]
		),
		.testTarget(
			name: "ErgoptiPlusTests",
			dependencies: ["ErgoptiPlus"],
			path: launcherTestTargetPath,
			swiftSettings: [
				.define("ERGOPTI_GUARDIAN_TEST_SUPPORT", .when(configuration: .debug))
			]
		)
	],
	cxxLanguageStandard: .cxx17
)
