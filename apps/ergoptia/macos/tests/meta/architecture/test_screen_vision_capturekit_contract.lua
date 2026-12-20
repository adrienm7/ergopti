--- tests/meta/architecture/test_screen_vision_capturekit_contract.lua

--- ==============================================================================
--- MODULE: Screen Vision ScreenCaptureKit Contract
--- DESCRIPTION:
--- The Linux CI has no swiftc, so the shape of the macOS 14+ capture is pinned
--- in source: CGWindowListCreateImage (obsoleted from macOS 15) is called only
--- in the below-14 branch of the worker, ScreenCaptureKit is guarded by
--- availability, and the framework is weakly linked so the launcher still loads
--- on macOS 11 to 12.2.
---
--- ROOT CAUSE ENCODED: an unguarded call to the obsoleted API breaks the build
--- on a macOS 15 deployment target; a strong ScreenCaptureKit link stops the
--- launcher before it runs on macOS earlier than 12.3.
--- ==============================================================================

local helpers = require("tests.helpers")
local SourceFile = require("tests.support.source_file")

local LAUNCHER = "launcher/"

local function read(relative)
	return assert(SourceFile.read(helpers.driver_root() .. "/" .. LAUNCHER .. relative), relative)
end

helpers.describe("screen vision: ScreenCaptureKit capture contract", function()
	local worker = read("Sources/ErgoptiPlus/ScreenVisionWorker.swift")
	local kit = read("Sources/ErgoptiPlus/ScreenVisionCaptureKit.swift")

	helpers.it("the worker reaches CoreGraphics capture only behind the availability check", function()
		local _, calls = worker:gsub("CGWindowListCreateImage%(", "")
		helpers.assert_eq(calls, 2, "two below-14 calls, one for a window and one for a rectangle")
		local check = assert(worker:find("if ScreenVisionCaptureKit.isAvailable", 1, true), "availability check")
		local first = assert(worker:find("CGWindowListCreateImage(", 1, true))
		helpers.assert_true(check < first, "ScreenCaptureKit is tried before CoreGraphics")
	end)

	helpers.it("ScreenCaptureKit is never retried on the obsoleted API", function()
		local branch = assert(worker:match("if ScreenVisionCaptureKit%.isAvailable %{(.-)%}"), "the branch")
		helpers.assert_true(branch:find("return ScreenVisionCaptureKit.capture", 1, true) ~= nil, "returns its answer")
		helpers.assert_true(not branch:find("CGWindowListCreateImage", 1, true), "no fallback inside the branch")
	end)

	helpers.it("every ScreenCaptureKit call is availability guarded and bounded", function()
		helpers.assert_true(kit:find("@available(macOS 14.0, *)", 1, true) ~= nil, "available annotation")
		helpers.assert_true(kit:find("#available(macOS 14.0, *)", 1, true) ~= nil, "runtime check")
		helpers.assert_true(kit:find("done.wait(timeout:", 1, true) ~= nil, "the wait has a timeout")
		helpers.assert_true(kit:find("showsCursor = false", 1, true) ~= nil, "no cursor in a capture")
	end)

	helpers.it("the framework is weakly linked", function()
		local package = read("Package.swift")
		helpers.assert_true(package:find('"-weak_framework", "-Xlinker", "ScreenCaptureKit"', 1, true) ~= nil,
			"ScreenCaptureKit is linked weakly")
		helpers.assert_true(not package:find('linkedFramework("ScreenCaptureKit")', 1, true), "never strongly")
	end)
end)
