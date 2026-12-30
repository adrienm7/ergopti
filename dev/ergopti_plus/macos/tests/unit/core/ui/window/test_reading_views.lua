--- tests/unit/core/ui/window/test_reading_views.lua

--- ==============================================================================
--- MODULE: Open Window List and Named Window Opener
--- DESCRIPTION:
--- The list of windows a reading choice and the Dock icon follow: who is in it,
--- who leaves it, and that being in it keeps no closed window alive. The opener
--- of a named window is covered here too, because all it promises is when its
--- module is loaded.
--- ==============================================================================

local helpers = require("tests.helpers")

local VIEWS, DOCK = "core.ui.ui.reading_views", "core.ui.engine.dock_icon"

--- Runs a callback on a fresh list over a recorded Dock icon owner.
local function with_views(callback)
	return helpers.with_fresh_modules({ VIEWS, DOCK }, function()
		local dock = { follows = 0 }
		package.loaded[DOCK] = { follow = function(list) dock.follows, dock.list = dock.follows + 1, list end }
		return callback(require(VIEWS), dock)
	end)
end

--- A webview double recording its scripts; a deleted one raises.
local function webview()
	local view = { scripts = {} }
	function view:evaluateJavaScript(script)
		if self.deleted then error("deleted webview", 0) end
		self.scripts[#self.scripts + 1] = script
	end
	return view
end

helpers.describe("reading_views", function()
	helpers.it("lists each reported window once and tells the Dock icon every time", function()
		with_views(function(Views, dock)
			local first, second = webview(), webview()
			Views.track(nil)
			helpers.assert_eq(dock.follows, 0, "no window, nothing to follow")
			Views.track(first)
			helpers.assert_eq(#dock.list(), 1)
			helpers.assert_true(rawequal(dock.list()[1], first))
			Views.track(first)
			Views.track(second)
			helpers.assert_eq(dock.follows, 3)
			local listed = {}
			for _, view in ipairs(dock.list()) do listed[view] = true end
			helpers.assert_eq({ #dock.list(), listed[first], listed[second] }, { 2, true, true })
			Views.refresh_dock_icon()
			helpers.assert_eq(dock.follows, 4)
		end)
	end)

	helpers.it("hands a script to every open window, counts them, and drops the deleted ones", function()
		with_views(function(Views, dock)
			helpers.assert_eq(Views.push("none"), 0)
			local first, second, gone = webview(), webview(), webview()
			Views.track(first)
			Views.track(second)
			Views.track(gone)
			gone.deleted = true
			helpers.assert_eq(Views.push("a()"), 2)
			helpers.assert_eq(#dock.list(), 2, "the deleted window left the list")
			gone.deleted = false
			helpers.assert_eq(Views.push("b()"), 2)
			helpers.assert_eq({ first.scripts, second.scripts, gone.scripts }, { { "a()", "b()" }, { "a()", "b()" }, {} })
		end)
	end)

	helpers.it("keeps no closed window alive", function()
		with_views(function(Views, dock)
			Views.track(webview())
			collectgarbage()
			collectgarbage()
			helpers.assert_eq(#dock.list(), 0)
		end)
	end)
end)

helpers.describe("window_opener", function()
	helpers.it("loads the window module only when the action runs, and returns what it answers", function()
		local name = "tests.fixture.named_window"
		helpers.with_fresh_modules({ name, "core.ui.engine.window_opener" }, function()
			local open = require("core.ui.engine.window_opener")(name)
			local arguments
			package.loaded[name] = { open = function(...) arguments = select("#", ...); return "opened", 2 end }
			helpers.assert_eq({ open("ignored") }, { "opened", 2 })
			helpers.assert_eq(arguments, 0, "the action's own arguments are not the window's")
		end)
	end)
end)

return true
