--- hotstrings/engine/expander/game_chat_capture.lua

--- ==============================================================================
--- MODULE: Game Chat Capture (Linux)
--- DESCRIPTION:
--- Captures a listed game's chat reference for the chat detection on screen
--- (game chat phase 2, layout.game_chat_vision): the user opens the game's chat
--- and draws a rectangle around its input box with the region tools; the
--- drawing is found in the game window, the region it covers becomes the
--- reference (fractions of the window, _shared/layouts/engine/emulation/
--- game_chat_vision.lua ref_of_selection) and the PNG is kept in the
--- configuration folder's game_chat/. The menu (layouts/ui/menu/layouts.lua) only
--- calls run; the twin of macos/hotstrings/engine/expander/game_chat_capture.lua.
---
--- FEATURES & RATIONALE:
--- 1. Never outside the game: a drawing not found inside the game window is
---    refused with its reason and nothing is written.
--- 2. Native calls behind ports (dialogs, region tools, X11 focus, the screen
---    vision service, files), so the flow is tested with fakes.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local SystemCommands = require("core.process.engine.system_commands")

local M = {}

local LOG = "keymap.game_chat_capture"

--- A translated string, or its key when the catalogue cannot answer.
--- @param key string
--- @return string
local function tr(key)
	local ok, i18n = pcall(require, "core.i18n.engine.i18n")
	local value = ok and type(i18n.get) == "function" and i18n.get(key) or nil
	return type(value) == "string" and value ~= "" and value or key
end

--- The native ports of a chat reference capture.
--- @return table ports
function M.ports()
	local Dialogs = require("menu.ui.builder.dialogs")
	local Capture = require("shortcuts.engine.actions.ocr_capture")
	local function service() return require("platform.system.vision.session").service() end
	return {
		info = function(text) Dialogs.show_info(text) end,
		show_error = function(text) Dialogs.show_error(text) end,
		select = function(callback) Capture.select_region(callback) end,
		-- The game is in front again once the drawing tool closes.
		window = function(app)
			local Focus = require("platform.focus.x11_focus")
			local window = Focus.query()
			local class = window and Focus.window_class(window) or nil
			if type(class) ~= "string" or class:lower() ~= tostring(app):lower() then return nil end
			return window
		end,
		frame = function(window) return (service().window_frame(window)) end,
		locate = function(window, path)
			local FileSystem = require("core.fs.adapters.file_system")
			local Json = require("core.text.engine.json")
			local Paths = require("core.fs.engine.paths")
			local bytes = FileSystem.read(path)
			if type(bytes) ~= "string" then return nil end
			local steps = Json.decode(FileSystem.read(Paths.shared("shortcuts/data/workflows/steps.json")))
			local template = require("platform.system.vision.png_codec").decode_gray(bytes, steps.limits.template_pixels_max)
			if template == nil then return nil end
			local options = Json.decode(FileSystem.read(Paths.shared("shortcuts/data/auto_click_defaults.json")))
			local found = nil
			service().capture_window(window, function(image)
				if image == nil then return end
				service().match(image, { { id = "chat", image = template, threshold = options.threshold,
					capture_scale = image.display_scale } }, options, function(hits)
					local hit = hits[1]
					if hit then found = { x = hit.x, y = hit.y, width = hit.width, height = hit.height } end
				end)
			end)
			return found
		end,
		store = function(path, name)
			local ShellRunner = require("core.process.adapters.shell_runner")
			local folder = require("settings.engine.paths").config(require("hotstrings.engine.expander.game_chat_look").FOLDER)
			if ShellRunner.run(SystemCommands.path("mkdir") .. " -p -m 700 " .. ShellRunner.quote(folder)) ~= true then return false end
			local bytes = require("core.fs.adapters.file_system").read(path)
			return type(bytes) == "string" and require("core.fs.adapters.file_system").write(folder .. "/" .. name, bytes)
		end,
		remove = function(path) Capture.remove_capture(path) end,
		write = function(app, ref) return require("layouts.engine.registry.emulation_preferences").set_game_chat_vision(app, ref) end,
	}
end

--- Captures a game's chat reference: the user opens the game's chat and draws
--- a rectangle around its input box; the drawing is found in the game window,
--- whose region it covers becomes the reference (fractions of the window), and
--- the PNG is kept in the configuration folder's game_chat/.
--- @param app string The game's WM class or app_id.
--- @param changed function (committed) Called after a write.
--- @param ports table|nil Test seam: { info, show_error, select (callback(path|nil, reason)),
---   window = fn(app) -> X window id|nil, frame = fn(window) -> frame|nil,
---   locate = fn(window, path) -> { x, y, width, height } in window pixels or nil, store = fn(path, name) -> boolean,
---   remove = fn(path), write = fn(app, ref) -> boolean }
--- @return boolean|nil committed nil when cancelled.
function M.run(app, changed, ports)
	ports = ports or M.ports()
	local Vision = require("layouts.engine.emulation.game_chat_vision")
	ports.info(tr("menu.layout.game_chat_vision_hint"))
	local result = nil
	ports.select(function(path, reason)
		if path == nil then
			if reason ~= "cancelled" then
				Logger.warn(LOG, "The chat region of %s was not drawn: %s.", tostring(app), tostring(reason))
				ports.show_error(tr(Vision.reason_key(reason)))
				result = false
			end
			return
		end
		local window = ports.window(app)
		local frame = window and ports.frame(window) or nil
		local found = frame and ports.locate(window, path) or nil
		local ref = found and Vision.ref_of_selection({ x = frame.x + found.x, y = frame.y + found.y,
			width = found.width, height = found.height }, frame, Vision.image_name("linux", app)) or nil
		if ref == nil then
			Logger.warn(LOG, "The chat region drawn for %s is not inside its window.", tostring(app))
			ports.remove(path)
			ports.show_error(tr("menu.layout.game_chat_vision_outside"))
			result = false
			return
		end
		local stored = ports.store(path, ref.image)
		ports.remove(path)
		result = stored and ports.write(app, ref) == true
		if not stored then Logger.error(LOG, "The chat reference of %s could not be stored.", tostring(app)) end
		changed(result)
	end)
	return result
end

return M
