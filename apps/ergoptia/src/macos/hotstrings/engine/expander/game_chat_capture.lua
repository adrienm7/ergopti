--- hotstrings/engine/expander/game_chat_capture.lua

--- ==============================================================================
--- MODULE: Game Chat Capture (macOS)
--- DESCRIPTION:
--- « Détecter son chat à l'écran… » (layout.game_chat_vision, phase 2 of game
--- mode and chat mode): the user opens the game's chat, draws a rectangle
--- around its input box with macOS's own selection (screencapture -i), and the
--- drawing becomes the game's reference: the PNG, and its region of the game
--- window as fractions of the window.
---
--- FEATURES & RATIONALE:
--- 1. The region is found, not guessed: screencapture -i gives the image but
---    not where it was drawn, so the game window is captured once and the
---    drawing is matched in it (the anti-sleep matcher); its hit is the region,
---    and a drawing found nowhere in the window is refused as outside it.
--- 2. Only the game's own window: the capture names the front window of the
---    game, and a game that is no longer in front refuses the capture.
--- 3. One answer per run: done(true) once saved, done(false, reason) for every
---    refusal, done(false, "cancelled") on Escape (no notice); the temporary
---    drawing is removed whatever the outcome.
--- ==============================================================================

local GameChatVision = require("layouts.engine.emulation.game_chat_vision")
local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "keymap.game_chat_capture"

local REQUIRED = { "front_app", "front_window", "hint", "select_region", "capture_window", "match", "matcher_options",
	"reference_path", "ensure_dir", "copy", "remove", "save" }

--- Captures a game's chat reference.
--- @param ports table { front_app() -> bundle id|nil, front_window() -> { id }|nil, hint(), select_region(callback(path|nil,
---   reason)), capture_window(id, callback(image|nil, reason)), match(image, templates, options,
---   callback(hits, refused)), matcher_options() -> table, reference_path(image) -> path, ensure_dir(path) -> boolean,
---   copy(from, to) -> boolean, remove(path), save(ref) -> boolean }
--- @param app string The game's bundle identifier.
--- @param done function (ok, reason)
function M.run(ports, app, done)
	if type(ports) ~= "table" or type(done) ~= "function" or type(app) ~= "string" then
		error("game_chat_capture.run needs its ports, the game and a callback", 2)
	end
	for _, name in ipairs(REQUIRED) do
		if type(ports[name]) ~= "function" then error("game_chat_capture.run needs " .. name, 2) end
	end
	local answered = false
	local drawing = nil
	local function finish(ok, reason)
		if answered then return end
		answered = true
		if drawing ~= nil then ports.remove(drawing) end
		if ok then
			Logger.info(LOG, "Chat reference of %s saved.", app)
		elseif reason ~= "cancelled" then
			Logger.warn(LOG, "Chat reference of %s refused: %s.", app, tostring(reason))
		end
		done(ok, reason)
	end
	-- The game must still be in front: its window is the one captured.
	if ports.front_app() ~= app then return finish(false, "no_foreground_window") end
	local window = ports.front_window()
	if window == nil then return finish(false, "no_foreground_window") end
	ports.hint()
	ports.select_region(function(path, reason)
		if path == nil then return finish(false, reason or "cancelled") end
		drawing = path
		ports.capture_window(window.id, function(image, capture_reason)
			if image == nil then return finish(false, capture_reason or "capture_unavailable") end
			local options = ports.matcher_options()
			ports.match(image, { { id = "chat", path = path, threshold = options.threshold } }, options,
				function(hits, refused)
					if type(refused) == "table" and refused.chat ~= nil then return finish(false, refused.chat) end
					local hit = type(hits) == "table" and hits[1] or nil
					if hit == nil then return finish(false, GameChatVision.REASON_OUTSIDE_WINDOW) end
					local image_name = GameChatVision.image_name("macos", app)
					local ref, outside = GameChatVision.ref_of_selection(
						{ x = hit.x, y = hit.y, width = hit.width, height = hit.height },
						{ x = 0, y = 0, width = image.width, height = image.height }, image_name)
					if ref == nil then return finish(false, outside) end
					local target = ports.reference_path(image_name)
					if not ports.ensure_dir(require("core.fs.engine.native_path").directory_prefix(target)) or not ports.copy(path, target) then
						return finish(false, "capture_refused")
					end
					if not ports.save(ref) then return finish(false, "not_saved") end
					finish(true)
				end)
		end)
	end)
end

--- The locale key that says why the looks or a capture stopped: the shared
--- mapping (game_chat_vision.lua reason_key), the same on the three OS.
--- @param reason string
--- @return string key
function M.reason_key(reason)
	return GameChatVision.reason_key(reason)
end

return M
