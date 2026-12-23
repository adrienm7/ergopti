--- tests/unit/core/ui/tooltip/test_preview_prewarm.lua

--- ==============================================================================
--- MODULE: Preview Prewarm (Linux)
--- DESCRIPTION:
--- The first preview of a session opened its fonts and created its GTK window
--- on the loop that reads the keyboard: about 50 ms, in the middle of a word,
--- where a later draw takes less than 1 ms. That work now runs after the start,
--- in steps, and only while nobody types. These cases pin when it runs, that it
--- shows nothing, and that a failure leaves the first preview as it was.
--- ==============================================================================

local helpers = require("tests.helpers")

local STYLE = { positioning = {} }

--- Runs one case over a fresh preview, a controlled clock and a recording renderer.
--- @param options table { quiet = function, available? = boolean, step_error? = string }
--- @param body function Receives the preview and the state { ran, shown, timers }.
local function with_preview(options, body)
	local names = { "core.ui.adapters.graphics_renderer", "core.events.input_activity", "core.events.timer_scheduler",
		"core.ui.ui.tooltip.preview", "core.ui.ui.tooltip.prewarm" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local state = { ran = {}, shown = 0, timers = {} }
	package.loaded[names[1]] = {
		is_available = function() return options.available ~= false end,
		show = function() state.shown = state.shown + 1; return true end,
		hide = function() return true end,
		paint_offscreen = function(rows, opts)
			helpers.assert_true(#rows > 0 and rawequal(opts.style, STYLE), "the sample is measured in the real style")
			state.ran[#state.ran + 1] = "fonts"
			if options.step_error then error(options.step_error, 0) end
		end,
		realize_window = function() state.ran[#state.ran + 1] = "window" end,
	}
	package.loaded[names[2]] = { config_folder_quiet = function() return options.quiet() end }
	package.loaded[names[3]] = {
		after = function(delay, fn)
			state.timers[#state.timers + 1] = { delay = delay, fn = fn }
			return { armed = true }
		end,
		cancel = function() return true end,
	}
	package.loaded[names[4]], package.loaded[names[5]] = nil, nil
	local ok, failure = pcall(function()
		local preview = require(names[4])
		preview.init({ style = STYLE })
		body(preview, state)
	end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

--- Fires the oldest armed timer.
--- @param state table
--- @return number delay The delay it was armed with.
local function fire(state)
	local timer = assert(table.remove(state.timers, 1), "a timer must be armed")
	timer.fn()
	return timer.delay
end

helpers.describe("preview prewarm (preview-prewarm)", function()
	helpers.it("runs one step per turn, so a key can be read between them, and draws nothing", function()
		with_preview({ quiet = function() return true end }, function(preview, state)
			helpers.assert_true(preview.prewarm())
			helpers.assert_eq(state.ran, {}, "nothing runs inside the call")
			fire(state)
			helpers.assert_eq(state.ran, { "fonts" })
			helpers.assert_true(fire(state) > 0, "the second step leaves the loop a turn first")
			helpers.assert_eq(state.ran, { "fonts", "window" })
			helpers.assert_eq(#state.timers, 0, "no timer outlives the work")
			helpers.assert_eq(state.shown, 0)
			helpers.assert_eq(preview.is_showing(), false)
		end)
	end)

	helpers.it("waits while the user types and resumes once the keyboard is quiet", function()
		local quiet = false
		with_preview({ quiet = function() return quiet end }, function(preview, state)
			preview.prewarm()
			fire(state)
			helpers.assert_eq(state.ran, {}, "typing holds the first step back")
			quiet = true
			fire(state)
			helpers.assert_eq(state.ran, { "fonts" })
			quiet = false
			fire(state)
			helpers.assert_eq(state.ran, { "fonts" }, "typing between two steps holds the second back")
			quiet = true
			fire(state)
			helpers.assert_eq(state.ran, { "fonts", "window" })
		end)
	end)

	helpers.it("stops at a failed step and leaves the preview usable", function()
		with_preview({ quiet = function() return true end, step_error = "no fonts" }, function(preview, state)
			preview.prewarm()
			fire(state)
			helpers.assert_eq(state.ran, { "fonts" })
			helpers.assert_eq(#state.timers, 0, "a failed prewarm is not retried")
		end)
	end)

	helpers.it("does nothing without a renderer or with every preview off", function()
		with_preview({ quiet = function() return true end, available = false }, function(preview, state)
			helpers.assert_eq(preview.prewarm(), false)
			helpers.assert_eq(#state.timers, 0)
		end)
		with_preview({ quiet = function() return true end }, function(preview, state)
			for _, name in ipairs({ "star", "autocorrect", "ai" }) do preview.set_enabled(name, false) end
			helpers.assert_eq(preview.prewarm(), false)
			helpers.assert_eq(#state.timers, 0)
		end)
	end)
end)

helpers.describe("preview renderer without a display (preview-no-display)", function()
	--- Whether the renderer can draw over a scripted lgi whose GTK is loaded.
	--- @param display table|nil What Gdk answers for the default display.
	--- @return boolean available
	local function available_with(display)
		local names = { "lgi", "core.ui.adapters.system_accessibility" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		package.loaded["lgi"] = { cairo = {}, require = function(name)
			return name == "Gdk" and { Display = { get_default = function() return display end } } or {}
		end }
		package.loaded["core.ui.adapters.system_accessibility"] = { ensure_started = function() end }
		local ok, available = pcall(function() return helpers.load_module("core.ui.adapters.graphics_renderer").is_available() end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		package.loaded["core.ui.adapters.graphics_renderer"] = nil
		if not ok then error(available, 0) end
		return available
	end

	helpers.it("(preview-no-display) draws nothing once GTK is loaded but has no display, where a window aborts the process", function()
		helpers.assert_eq(available_with(nil), false)
		helpers.assert_eq(available_with({}), true, "the same GTK with a display draws")
	end)
end)
