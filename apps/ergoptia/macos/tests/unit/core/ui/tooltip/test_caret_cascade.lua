--- tests/unit/core/ui/tooltip/test_caret_cascade.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Cascade (macOS)
--- DESCRIPTION:
--- Electron and Chromium build no accessibility tree until an assistive
--- technology asks, and a collapsed range at a line end has no bounds in
--- Chromium, Electron and AppKit: the caret read failed and the tooltip went to
--- the field's frame. These cases pin the AXManualAccessibility switch, the
--- neighbouring-character fallback and the per-application source memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.tooltip_renderer_fixture")

--- Installs an AX world whose focused field answers from a table of reads.
--- @param reads table { [attribute] = function(param) -> value }
--- @return table counts Read counts by attribute.
local function ax_world(reads)
	local counts = {}
	local function count(name) counts[name] = (counts[name] or 0) + 1 end
	local element = {
		attributeValue = function(_, name)
			count(name)
			local reader = reads[name]
			return reader and reader() or nil
		end,
		parameterizedAttributeValue = function(_, name, param)
			count(name)
			local reader = reads[name]
			return reader and reader(param) or nil
		end,
	}
	package.loaded["hs.axuielement"] = {
		systemWideElement = function() return { attributeValue = function() return element end } end,
		applicationElementForPID = function()
			return { setAttributeValue = function(self, name)
				count("set:" .. name)
				return reads["set:" .. name] and self or nil, "kAXErrorAttributeUnsupported"
			end }
		end,
	}
	hs.application.frontmostApplication = function() return { pid = function() return 5151 end } end
	hs.application.applicationForPID = function()
		return { bundleID = function() return reads.bundle end }
	end
	hs.window.focusedWindow = function() return nil end
	return counts
end

helpers.describe("tooltip caret cascade (caret-tooltip)", function()
	Fixture.it("a zero-height caret box uses the previous character's right edge", function()
		helpers.with_stub_scope({ "hs.axuielement" }, function()
			local renderer = Fixture.load()
			ax_world({
				AXSelectedTextRange = function() return { location = 5, length = 0 } end,
				AXBoundsForRange = function(range)
					if range.length == 0 then return { x = 0, y = 0, w = 0, h = 0 } end
					if range.location == 4 then return { x = 390, y = 302, w = 9, h = 18 } end
					return nil
				end,
				AXStringForRange = function() return "a" end,
			})
			local anchor = renderer.resolve_placement()
			helpers.assert_eq(anchor and anchor.type, "caret")
			helpers.assert_eq(anchor.x, 399, "the previous character's right edge")
			helpers.assert_eq(anchor.h, 18)
		end)
	end)

	Fixture.it("a line break before the caret is skipped for the next character", function()
		helpers.with_stub_scope({ "hs.axuielement" }, function()
			local renderer = Fixture.load()
			ax_world({
				AXSelectedTextRange = function() return { location = 5, length = 0 } end,
				AXBoundsForRange = function(range)
					if range.length == 0 then return nil end
					if range.location == 4 then return { x = 900, y = 280, w = 4, h = 18 } end
					return { x = 120, y = 302, w = 8, h = 18 }
				end,
				AXStringForRange = function() return "\n" end,
			})
			local anchor = renderer.resolve_placement()
			helpers.assert_eq(anchor and anchor.x, 120, "the box of the line above is never used")
			helpers.assert_eq(anchor.y, 302)
		end)
	end)

	Fixture.it("the source that answered is asked first on the next render", function()
		helpers.with_stub_scope({ "hs.axuielement" }, function()
			local renderer = Fixture.load()
			local counts = ax_world({
				AXSelectedTextRange = function() return nil end,
				AXInsertionPointLineNumber = function() return 3 end,
				AXRangeForLine = function() return { location = 40, length = 10 } end,
				AXBoundsForRange = function() return { x = 200, y = 400, w = 300, h = 18 } end,
			})
			helpers.assert_eq(renderer.resolve_placement().y, 400)
			helpers.assert_eq(counts.AXSelectedTextRange, 1)
			renderer.resolve_placement()
			helpers.assert_eq(counts.AXSelectedTextRange, 1, "the insertion line answered, so it is asked first")
		end)
	end)
end)

helpers.describe("web-content accessibility switch (caret-tooltip)", function()
	Fixture.it("turns an Electron application's tree on once, through AXManualAccessibility", function()
		helpers.with_stub_scope({ "hs.axuielement" }, function()
			local renderer = Fixture.load()
			local counts = ax_world({ ["set:AXManualAccessibility"] = true, bundle = "com.microsoft.VSCode" })
			renderer.resolve_placement()
			renderer.resolve_placement()
			helpers.assert_eq(counts["set:AXManualAccessibility"], 1, "asked once per application")
			helpers.assert_eq(counts["set:AXEnhancedUserInterface"], nil,
				"VoiceOver's switch, which slows window animations, is never needed then")
		end)
	end)

	Fixture.it("sets VoiceOver's switch only on a Chromium browser that refused the manual one", function()
		helpers.with_stub_scope({ "hs.axuielement" }, function()
			local renderer = Fixture.load()
			local counts = ax_world({ ["set:AXEnhancedUserInterface"] = true, bundle = "com.google.Chrome" })
			renderer.resolve_placement()
			helpers.assert_eq(counts["set:AXEnhancedUserInterface"], 1)
		end)
		helpers.with_stub_scope({ "hs.axuielement" }, function()
			local renderer = Fixture.load()
			local counts = ax_world({ ["set:AXEnhancedUserInterface"] = true, bundle = "com.apple.TextEdit" })
			renderer.resolve_placement()
			helpers.assert_eq(counts["set:AXEnhancedUserInterface"], nil, "never on another application")
		end)
	end)
end)
