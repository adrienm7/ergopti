--- tests/unit/gestures/engine/actions/desktop/test_screen_text_native.lua

--- ==============================================================================
--- MODULE: Screen Text Native Adapter (macOS)
--- DESCRIPTION:
--- The native calls of « Capture → texte »: the region the user draws, the scale
--- of the screen it was drawn on, and the plain text of the pasteboard.
--- ==============================================================================

local helpers = require("tests.helpers")

local PNG = "/private/tmp/region.png"

--- Loads the adapter over a recording process layer.
--- @param native table The hs modules it reads.
--- @param task any What the process layer answers.
--- @param body function fn(Adapter, spawned)
local function with_adapter(native, task, body)
	helpers.with_stub_scope({ "shortcuts.adapters.screen_text_native", "core.process.adapters.shell_runner" }, function()
		local spawned = {}
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(...)
			spawned[#spawned + 1] = table.pack(...)
			return task
		end }
		body(helpers.load_with_stubs("shortcuts.adapters.screen_text_native", native), spawned)
	end)
end

helpers.describe("the region the user draws (screen text, macOS)", function()
	helpers.it("runs a silent interactive capture to a PNG file, as a private process", function()
		with_adapter(nil, { start = function() return true end }, function(Adapter, spawned)
			local answer
			helpers.assert_eq(Adapter.select_region(PNG, function(...) answer = { ... } end), true)
			helpers.assert_eq(#spawned, 1)
			helpers.assert_eq(spawned[1][1], "/usr/sbin/screencapture")
			helpers.assert_eq(spawned[1][2], { "-i", "-x", "-t", "png", PNG })
			helpers.assert_eq(spawned[1][6], true, "the path of the capture stays out of the log")
			helpers.assert_nil(answer, "nothing is answered before the capture ends")
			spawned[1][3](1, "ignored output", "cancelled")
			helpers.assert_eq(answer, { 1, "cancelled" })
		end)
	end)

	helpers.it("answers false unless the capture really started", function()
		for index, task in ipairs({ false, { start = function() return false end }, { start = function() return 1 end } }) do
			with_adapter(nil, task, function(Adapter)
				helpers.assert_eq(Adapter.select_region(PNG, function() end), false, "task " .. index)
			end)
		end
	end)
end)

helpers.describe("the screen under the pointer (screen text, macOS)", function()
	--- @param screen table|nil The screen the pointer is on.
	local function scale_of(screen)
		local scale
		with_adapter({ mouse = { getCurrentScreen = function() return screen end } }, nil, function(Adapter)
			scale = Adapter.pointer_screen_scale()
		end)
		return scale
	end
	local function screen(mode) return { currentMode = function() return mode end } end

	helpers.it("answers its number of pixels per point", function()
		helpers.assert_eq(scale_of(screen({ scale = 2 })), 2)
		helpers.assert_eq(scale_of(screen({ scale = 1 })), 1)
	end)

	helpers.it("answers nothing without a screen, a mode or a scale", function()
		helpers.assert_nil(scale_of(nil))
		helpers.assert_nil(scale_of(screen(nil)))
		helpers.assert_nil(scale_of(screen({})))
	end)
end)

helpers.describe("the plain text of the pasteboard (screen text, macOS)", function()
	helpers.it("is written and read back, and a refused write is said", function()
		local held, accepted = "before", true
		local pasteboard = {
			getContents = function() return held end,
			setContents = function(text) if accepted then held = text end; return accepted end,
		}
		with_adapter({ pasteboard = pasteboard }, nil, function(Adapter)
			helpers.assert_eq(Adapter.pasteboard_read(), "before")
			helpers.assert_eq(Adapter.pasteboard_write("recognized"), true)
			helpers.assert_eq(Adapter.pasteboard_read(), "recognized")
			accepted = false
			helpers.assert_eq(Adapter.pasteboard_write("other"), false)
			helpers.assert_eq(Adapter.pasteboard_read(), "recognized")
		end)
	end)
end)
