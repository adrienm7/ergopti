--- tests/unit/modules/keymap/layout/test_game_chat_capture.lua

--- ==============================================================================
--- MODULE: Game Chat Capture (macOS)
--- DESCRIPTION:
--- Drives hotstrings/engine/expander/game_chat_capture.lua through fake ports: the drawing
--- found in the game window becomes the game's reference (fractions of the
--- window), a drawing found nowhere is refused as outside it, Escape cancels
--- quietly, a game no longer in front refuses, the temporary drawing is always
--- removed; and the menu rows offer the capture, the removal and the reason
--- the looks stopped.
--- ==============================================================================

local helpers = require("tests.helpers")

local Capture = require("hotstrings.engine.expander.game_chat_capture")

--- Fake ports: a game window 1000 x 800 captured whole; the drawing found at hit.
--- @param opts table { front, hit, select_path, select_reason, refused }
local function ports(opts)
	local record = { removed = {}, copied = {}, saved = nil, hinted = false }
	record.ports = {
		front_app = function() return opts.front end,
		front_window = function() return { id = 42 } end,
		hint = function() record.hinted = true end,
		select_region = function(callback) callback(opts.select_path, opts.select_reason) end,
		capture_window = function(id, callback)
			record.window = id
			callback({ width = 1000, height = 800 })
		end,
		match = function(_, templates, _, callback)
			record.templates = templates
			callback(opts.hit and { opts.hit } or {}, opts.refused or {})
		end,
		matcher_options = function() return { threshold = 0.92 } end,
		reference_path = function(image) return "/cfg/game_chat/" .. image end,
		ensure_dir = function() return true end,
		copy = function(from, to)
			record.copied[#record.copied + 1] = from .. " -> " .. to
			return true
		end,
		remove = function(path) record.removed[#record.removed + 1] = path end,
		save = function(ref)
			record.saved = ref
			return true
		end,
	}
	return record
end

helpers.describe("game chat capture (macOS)", function()
	helpers.it("turns the drawing found in the game window into its reference (game-chat-capture-saved)", function()
		local record = ports({ front = "com.mojang.minecraft", select_path = "/tmp/drawing.png",
			hit = { x = 50, y = 720, width = 400, height = 40 } })
		local outcome = {}
		Capture.run(record.ports, "com.mojang.minecraft", function(ok, reason) outcome = { ok, reason } end)
		helpers.assert_eq(outcome[1], true)
		helpers.assert_eq(record.hinted, true, "the user is told what to draw")
		helpers.assert_eq(record.window, 42, "only the game's window is captured")
		helpers.assert_eq(record.templates[1].path, "/tmp/drawing.png", "the drawing is found in the window")
		helpers.assert_eq(record.saved.image, "com.mojang.minecraft.png")
		helpers.assert_eq(record.saved.x, 0.05)
		helpers.assert_eq(record.saved.y, 0.9)
		helpers.assert_eq(record.saved.width, 0.4)
		helpers.assert_eq(record.saved.height, 0.05)
		helpers.assert_eq(record.copied[1], "/tmp/drawing.png -> /cfg/game_chat/com.mojang.minecraft.png")
		helpers.assert_eq(record.removed[1], "/tmp/drawing.png", "the temporary drawing is removed")
	end)

	helpers.it("refuses a drawing outside the window, a cancel and a game left (game-chat-capture-refused)", function()
		local record = ports({ front = "com.mojang.minecraft", select_path = "/tmp/drawing.png" })
		local outcome = {}
		Capture.run(record.ports, "com.mojang.minecraft", function(ok, reason) outcome = { ok, reason } end)
		helpers.assert_eq(outcome[2], "outside_window", "found nowhere in the window")
		helpers.assert_eq(record.saved, nil)
		helpers.assert_eq(record.removed[1], "/tmp/drawing.png")
		local cancelled = ports({ front = "com.mojang.minecraft", select_reason = "cancelled" })
		Capture.run(cancelled.ports, "com.mojang.minecraft", function(ok, reason) outcome = { ok, reason } end)
		helpers.assert_eq(outcome[2], "cancelled")
		helpers.assert_eq(cancelled.saved, nil)
		local left = ports({ front = "com.apple.Safari", select_path = "/tmp/drawing.png", hit = { x = 0, y = 0, width = 1, height = 1 } })
		Capture.run(left.ports, "com.mojang.minecraft", function(ok, reason) outcome = { ok, reason } end)
		helpers.assert_eq(outcome[2], "no_foreground_window", "another application in front is never captured")
		helpers.assert_eq(left.hinted, false)
		local denied = ports({ front = "com.mojang.minecraft", select_path = "/tmp/drawing.png",
			refused = { chat = "capture_permission_missing" } })
		Capture.run(denied.ports, "com.mojang.minecraft", function(ok, reason) outcome = { ok, reason } end)
		helpers.assert_eq(outcome[2], "capture_permission_missing")
		helpers.assert_eq(Capture.reason_key("capture_permission_missing"), "keepawake.reason.capture_permission_missing")
		helpers.assert_eq(Capture.reason_key("outside_window"), "menu.layout.game_chat_vision_outside")
	end)
end)
