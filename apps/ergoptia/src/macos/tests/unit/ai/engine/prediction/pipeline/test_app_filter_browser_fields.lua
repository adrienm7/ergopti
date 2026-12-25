--- tests/unit/ai/engine/prediction/pipeline/test_app_filter_browser_fields.lua

--- ==============================================================================
--- MODULE: Application Filter Browser Fields
--- DESCRIPTION:
--- An address bar holds searches and addresses, not prose: every layer that
--- recognises one is exercised alone, as are the reads the keymap makes to know
--- a browser and the length its address bar completed after the caret.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.app_filter_fixture")

local BROWSERS = {
	"com.apple.Safari", "com.google.Chrome", "com.google.Chrome.canary",
	"com.microsoft.edgemac", "com.microsoft.edgemac.Dev", "com.microsoft.edgemac.Canary",
	"org.mozilla.firefox", "com.brave.Browser", "com.brave.Browser.nightly",
	"com.operasoftware.Opera", "com.vivaldi.Vivaldi", "company.thebrowser.Browser",
}
local UNSUPPORTED = "Attribute is not supported by target"

--- Asks the URL filter alone about a browser field.
--- @param attributes table Attributes of the focused element.
--- @return boolean blocked
local function url_blocked(attributes)
	local blocked
	Fixture.with_filter(function(filter, desktop)
		Fixture.use_browser(desktop, "com.google.Chrome")
		desktop.attributes = attributes
		blocked = filter.is_blocked({}, {}, true, false)
	end)
	return blocked
end

helpers.describe("application filter knows the browsers", function()
	for _, bundle in ipairs(BROWSERS) do
		helpers.it("filters the address bar of " .. bundle, function()
			Fixture.with_filter(function(filter, desktop)
				helpers.assert_eq(filter.is_browser_bundle(bundle), true)
				Fixture.use_browser(desktop, bundle)
				desktop.attributes = { AXRole = "AXTextField", AXSubrole = "AXURLField" }
				helpers.assert_eq(filter.is_blocked({}, {}, true, false), true)
			end)
		end)
	end

	helpers.it("answers false for anything else", function()
		Fixture.with_filter(function(filter)
			for _, bundle in ipairs({ "test.editor", "", "com.apple.safari", 7, true, {} }) do
				helpers.assert_eq(filter.is_browser_bundle(bundle), false)
			end
			helpers.assert_eq(filter.is_browser_bundle(nil), false)
		end)
	end)

	helpers.it("does not read the field of an application without a bundle identifier", function()
		Fixture.with_filter(function(filter, desktop)
			desktop.front = Fixture.application({ name = "Tool", pid = 5 })
			desktop.attributes = { AXRole = "AXTextField", AXSubrole = "AXURLField" }
			helpers.assert_eq(filter.is_blocked({}, {}, true, false), false)
			helpers.assert_eq(desktop.focus_reads, 0)
		end)
	end)
end)

helpers.describe("application filter recognises an address bar", function()
	for _, identifier in ipairs({ "Address-Field", "view_LOCATION", "myOmnibox1", "WEB_BROWSER_URL" }) do
		helpers.it("by the identifier " .. identifier, function()
			helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXIdentifier = identifier }), true)
		end)
	end

	helpers.it("but not by an unrelated subrole or identifier", function()
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXSubrole = "AXSearchField",
			AXIdentifier = "comment-box" }), false)
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXIdentifier = "" }), false)
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXIdentifier = 7 }), false)
	end)

	helpers.it("by a toolbar one or two levels up and no further", function()
		local toolbar = Fixture.element({ AXRole = "AXToolbar" })
		local function group(parent) return Fixture.element({ AXRole = "AXGroup", AXParent = parent }) end
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXParent = toolbar }), true)
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXParent = group(toolbar) }), true)
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXParent = group(group(toolbar)) }), false)
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXParent = group(nil) }), false)
	end)

	helpers.it("but not a button that sits in the same toolbar", function()
		helpers.assert_eq(url_blocked({ AXRole = "AXButton", AXIdentifier = "reload-url",
			AXParent = Fixture.element({ AXRole = "AXToolbar" }) }), false)
	end)

	helpers.it("and refuses an ancestor whose role says nothing", function()
		for _, role in ipairs({ "", 7 }) do
			local vague = Fixture.element({ AXRole = role })
			helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXParent = vague }), true)
			helpers.assert_eq(url_blocked({ AXRole = "AXTextField",
				AXParent = Fixture.element({ AXRole = "AXGroup", AXParent = vague }) }), true)
		end
		local unsupported = Fixture.element({ AXRole = function() return nil, UNSUPPORTED end })
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField", AXParent = unsupported }), true)
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField",
			AXParent = Fixture.element({ AXRole = "AXGroup", AXParent = unsupported }) }), true)
	end)

	helpers.it("keeps a value that arrives with a detail", function()
		-- Only a nil value with an unknown detail is a refused read.
		helpers.assert_eq(url_blocked({ AXRole = "AXTextField",
			AXSubrole = function() return "AXSearchField", "stale cache" end }), false)
	end)

	helpers.it("only while its filter is on", function()
		Fixture.with_filter(function(filter, desktop)
			Fixture.use_browser(desktop, "com.apple.Safari")
			desktop.attributes = { AXRole = "AXTextField", AXSubrole = "AXURLField" }
			helpers.assert_eq(filter.is_blocked({}, {}, false, true), false)
		end)
	end)
end)

helpers.describe("application filter measures the inline completion", function()
	--- Reads the completion length of a browser whose selection is given.
	--- @param range any AXSelectedTextRange value, or a function reading it.
	--- @return any length
	local function completion(range)
		local length
		Fixture.with_filter(function(filter, desktop)
			Fixture.use_browser(desktop, "org.mozilla.firefox")
			desktop.attributes = { AXSelectedTextRange = range }
			length = filter.inline_completion_length()
		end)
		return length
	end

	helpers.it("returns the whole characters selected after the caret", function()
		helpers.assert_eq(completion({ location = 3, length = 7 }), 7)
		helpers.assert_eq(completion({ location = 3, length = 1 }), 1)
		helpers.assert_eq(math.type(completion({ location = 3, length = 2.0 })), "integer")
		helpers.assert_eq(completion({ location = 3, length = 2.9 }), 2)
	end)

	helpers.it("returns 0 for an empty or unreadable selection", function()
		for _, range in ipairs({ { length = 0 }, { length = -4 }, { length = "7" }, {}, "7",
			function() error("selection unavailable") end }) do
			helpers.assert_eq(completion(range), 0)
		end
		helpers.assert_eq(completion(nil), 0)
	end)

	helpers.it("asks Accessibility only about a frontmost browser", function()
		Fixture.with_filter(function(filter, desktop)
			desktop.attributes = { AXSelectedTextRange = { location = 0, length = 4 } }
			helpers.assert_eq(filter.inline_completion_length(), 0, "an editor has no address bar")
			desktop.front = Fixture.application({ bundle = function() error("gone") end, pid = 4 })
			helpers.assert_eq(filter.inline_completion_length(), 0)
			desktop.front = nil
			helpers.assert_eq(filter.inline_completion_length(), 0)
			helpers.assert_eq(#desktop.ax_pids, 0, "the key callback pays no Accessibility round-trip")

			Fixture.use_browser(desktop, "com.apple.Safari")
			-- The focused window is not consulted: NSWorkspace answers for free.
			desktop.window = { application = function() error("the window is never asked") end }
			helpers.assert_eq(filter.inline_completion_length(), 4)
			helpers.assert_eq(desktop.ax_pids, { 4242 })
		end)
	end)

	helpers.it("returns 0 when no element has focus", function()
		Fixture.with_filter(function(filter, desktop)
			Fixture.use_browser(desktop, "com.apple.Safari")
			desktop.attributes = nil
			helpers.assert_eq(filter.inline_completion_length(), 0)
			helpers.assert_eq(desktop.focus_reads, 1)
		end)
	end)
end)
