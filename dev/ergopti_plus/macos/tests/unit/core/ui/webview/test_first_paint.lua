--- tests/unit/core/ui/webview/test_first_paint.lua

--- ==============================================================================
--- MODULE: No white flash before a dark page (macOS)
--- DESCRIPTION:
--- A Hammerspoon web view is white until its page is drawn, so every window of a
--- dark Mac opened with a white flash. These cases drive the wait over a
--- controlled clock: the window appears once its page has loaded, at the limit
--- when it never does, and at once in the light appearance.
--- ==============================================================================

local h = require("tests.helpers")

local MODULE = "core.ui.adapters.first_paint"
local WORK = "core.timing.engine.deferred_work"

--- Loads the adapter over a clock the test turns.
--- @param style string|nil hs.host.interfaceStyle's answer: nil is light.
--- @param loading function The view's loading().
--- @return table adapter, table view, function turn Runs what is due.
local function build(style, loading)
	local queue = {}
	local saved_work, saved_style = package.loaded[WORK], hs.host.interfaceStyle
	package.loaded[MODULE] = nil
	package.loaded[WORK] = { after = function(_, callback) queue[#queue + 1] = callback; return true end }
	hs.host.interfaceStyle = function() return style end
	local adapter = require(MODULE)
	local view = { opacity = 1, loading = loading }
	function view:alpha(value) self.opacity = value; return self end
	return adapter, view, function()
		local due = queue
		queue = {}
		for _, callback in ipairs(due) do callback() end
		return #due > 0
	end, function()
		package.loaded[WORK], package.loaded[MODULE], hs.host.interfaceStyle = saved_work, nil, saved_style
	end
end

h.describe("a dark page's window waits for its page (macos-first-paint)", function()
	h.it("(macos-first-paint) stays unseen while the page loads, then shows", function()
		local loading = true
		local adapter, view, turn, restore = build("Dark", function() return loading end)
		h.assert_true(adapter.hold(view))
		h.assert_eq(view.opacity, 0)
		for _ = 1, 5 do turn() end
		h.assert_eq(view.opacity, 0, "the page is still loading")
		loading = false
		turn()
		turn()
		h.assert_eq(view.opacity, 1, "the page is loaded and drawn")
		h.assert_eq(turn(), false, "nothing more is asked")
		restore()
	end)

	h.it("(macos-first-paint) a page that never loads does not keep the window away", function()
		local adapter, view, turn, restore = build("Dark", function() return true end)
		adapter.hold(view)
		local turns = 0
		while view.opacity == 0 and turns < 100 do turn(); turns = turns + 1 end
		h.assert_eq(view.opacity, 1)
		h.assert_true(turns < 40, "about one second of turns: " .. turns)
		restore()
	end)

	h.it("(macos-first-paint) a view that cannot answer is shown", function()
		local adapter, view, turn, restore = build("Dark", function() error("no such view") end)
		adapter.hold(view)
		turn()
		turn()
		h.assert_eq(view.opacity, 1)
		restore()
	end)

	h.it("(macos-first-paint) a view that refuses to hide still opens", function()
		local adapter, view, turn, restore = build("Dark", function() return true end)
		function view:alpha() error("refused") end
		h.assert_eq(adapter.hold(view), false)
		h.assert_eq(turn(), false)
		restore()
	end)

	h.it("(macos-first-paint) a light window shows at once, as before", function()
		local adapter, view, turn, restore = build(nil, function() return true end)
		h.assert_eq(adapter.hold(view), false)
		h.assert_eq(view.opacity, 1)
		h.assert_eq(turn(), false)
		restore()
	end)
end)
