--- tests/unit/hotstrings/engine/expander/capture/test_game_chat_capture_refusals.lua

--- ==============================================================================
--- MODULE: Game Chat Capture, Every Refusal
--- DESCRIPTION:
--- Each way the capture of a game's chat box can stop: the reason the caller
--- gets, what is logged, what is saved and whether the drawing is removed.
--- ==============================================================================

local helpers = require("tests.helpers")

local GAME = "com.example.game"
local DRAWING = "drawing.png"

--- Runs a capture over ports where every step succeeds unless `over` says not.
local function run(over)
	local record = { removed = {}, logs = {}, answers = {}, calls = {} }
	local function step(name) record.calls[#record.calls + 1] = name end
	local ports = {
		front_app = function() return GAME end,
		front_window = function() return { id = 7 } end,
		hint = function() step("hint") end,
		select_region = function(callback) callback(DRAWING) end,
		capture_window = function(_, callback) callback({ width = 100, height = 50 }) end,
		match = function(image, templates, options, callback)
			record.image, record.templates, record.options = image, templates, options
			callback({ { x = 10, y = 20, width = 30, height = 5 } }, nil)
		end,
		matcher_options = function() return { threshold = 0.5 } end,
		reference_path = function(name) return "store/refs/" .. name end,
		ensure_dir = function(path) record.directory = path; return true end,
		copy = function() step("copy"); return true end,
		remove = function(path) record.removed[#record.removed + 1] = path end,
		save = function(ref) step("save"); record.saved = ref; return true end,
	}
	for name, port in pairs(over or {}) do ports[name] = port end
	helpers.with_fresh_modules({ "core.logger.engine.logger",
		"hotstrings.engine.expander.game_chat_capture" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...)
				record.logs[#record.logs + 1] = level .. " " .. string.format(message, ...)
			end
		end })
		require("hotstrings.engine.expander.game_chat_capture").run(ports, GAME, function(ok, reason)
			record.answers[#record.answers + 1] = { ok = ok, reason = reason }
		end)
	end)
	return record
end

local function refused(over, reason, removed)
	local record = run(over)
	helpers.assert_eq(#record.answers, 1, reason)
	helpers.assert_eq(record.answers[1], { ok = false, reason = reason })
	helpers.assert_nil(record.saved, reason)
	helpers.assert_eq(#record.removed, removed, reason)
	helpers.assert_eq(record.logs, { "warn Chat reference of " .. GAME .. " refused: " .. reason .. "." })
	return record
end

helpers.describe("game chat capture: each refusal", function()
	helpers.it("saves once, over the whole captured window, with the matcher's threshold", function()
		local record = run()
		helpers.assert_eq(record.answers, { { ok = true } })
		helpers.assert_eq(record.logs, { "info Chat reference of " .. GAME .. " saved." })
		helpers.assert_eq(record.removed, { DRAWING })
		helpers.assert_eq(record.image, { width = 100, height = 50 })
		helpers.assert_eq(record.templates, { { id = "chat", path = DRAWING, threshold = 0.5 } })
		helpers.assert_eq(record.options, { threshold = 0.5 })
		helpers.assert_eq(record.directory, "store/refs/")
		helpers.assert_eq({ record.saved.x, record.saved.y, record.saved.width, record.saved.height },
			{ 0.1, 0.4, 0.3, 0.1 })
	end)

	helpers.it("asks for nothing without a game window", function()
		local record = refused({ front_window = function() return nil end }, "no_foreground_window", 0)
		helpers.assert_eq(record.calls, {})
	end)

	helpers.it("names why the selection or the window capture stopped", function()
		refused({ select_region = function(callback) callback(nil, "capture_busy") end }, "capture_busy", 0)
		refused({ capture_window = function(_, callback) callback(nil, "window_gone") end }, "window_gone", 1)
		refused({ capture_window = function(_, callback) callback(nil) end }, "capture_unavailable", 1)
	end)

	helpers.it("stays quiet on a cancelled selection", function()
		local record = run({ select_region = function(callback) callback(nil) end })
		helpers.assert_eq(record.answers, { { ok = false, reason = "cancelled" } })
		helpers.assert_eq(record.logs, {})
		helpers.assert_eq(record.removed, {})
	end)

	helpers.it("refuses a match the matcher could not judge or did not find", function()
		refused({ match = function(_, _, _, callback) callback({ { x = 1, y = 1, width = 1, height = 1 } },
			{ chat = "template_too_large" }) end }, "template_too_large", 1)
		refused({ match = function(_, _, _, callback) callback(nil) end }, "outside_window", 1)
		refused({ match = function(_, _, _, callback) callback({}, {}) end }, "outside_window", 1)
	end)

	helpers.it("takes a match when only another template was refused", function()
		local record = run({ match = function(_, _, _, callback)
			callback({ { x = 0, y = 0, width = 10, height = 5 } }, { other = "unreadable" })
		end })
		helpers.assert_eq(record.answers, { { ok = true } })
	end)

	helpers.it("saves nothing when the reference cannot be placed", function()
		local record = refused({ ensure_dir = function() return false end }, "capture_refused", 1)
		helpers.assert_eq(record.calls, { "hint" })
		refused({ copy = function() return false end }, "capture_refused", 1)
	end)

	helpers.it("says so when the reference cannot be saved", function()
		local record = run({ save = function() return false end })
		helpers.assert_eq(record.answers, { { ok = false, reason = "not_saved" } })
	end)

	helpers.it("answers only once when a port answers twice", function()
		local record = run({ select_region = function(callback) callback(nil, "capture_busy"); callback(DRAWING) end })
		helpers.assert_eq(record.answers, { { ok = false, reason = "capture_busy" } })
	end)

	helpers.it("refuses to run without its game, its callback or any port", function()
		local Capture = require("hotstrings.engine.expander.game_chat_capture")
		local nothing = function() end
		helpers.assert_throws(function() Capture.run(nil, GAME, nothing) end)
		helpers.assert_throws(function() Capture.run({}, nil, nothing) end)
		helpers.assert_throws(function() Capture.run({}, GAME, nil) end)
		local names = { "front_app", "front_window", "hint", "select_region", "capture_window", "match",
			"matcher_options", "reference_path", "ensure_dir", "copy", "remove", "save" }
		for _, missing in ipairs(names) do
			local ports = {}
			for _, name in ipairs(names) do if name ~= missing then ports[name] = function() return "other" end end end
			local ok, message = pcall(Capture.run, ports, GAME, nothing)
			helpers.assert_eq(ok, false, missing)
			helpers.assert_contains(message, "needs " .. missing)
		end
	end)
end)
