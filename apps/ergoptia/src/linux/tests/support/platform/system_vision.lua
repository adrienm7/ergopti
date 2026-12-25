--- tests/support/platform/system_vision.lua

--- ==============================================================================
--- MODULE: Screen Vision Service Over Scripted Parts
--- DESCRIPTION:
--- A private copy of the service whose capture and text recognition are
--- scripted and recorded, over the real matcher and text targets. Whatever a
--- case leaves running is dropped with that copy.
--- ==============================================================================

local M = {}

local Session = require("tests.support.platform.system_session")

local CAPTURE, OCR = "platform.system.vision.x11_capture", "platform.system.vision.tesseract_ocr"
local TARGETS = "shortcuts.engine.keep_awake.text_target"

--- The scripted capture.
local function capture_part(world)
	return {
		bind = function(transport)
			world.binds[#world.binds + 1] = transport or "production"
			if world.unbound then return false, "libxcb is not installed" end
			return true
		end,
		close = function() world.closed = world.closed + 1 end,
		capture = function(target, gray)
			world.captures[#world.captures + 1] = target
			world.gray = gray
			if world.capture_refusal then return nil, world.capture_refusal end
			return { width = 1, height = 1, pixels = { 5 }, target = target }
		end,
		window_frame = function(window)
			if window == 7 then return { x = 1, y = 2, width = 3, height = 4 } end
			return nil, "no_foreground_window"
		end,
	}
end

--- The scripted text recognition: every recognition answers world.words.
local function ocr_part(world)
	local function recognize(source, options, callback)
		world.readings[#world.readings + 1] = { source = source, options = options }
		if world.words then callback(world.words) else callback(nil, "ocr_failed") end
	end
	return {
		available = function()
			if world.no_ocr then return false, "ocr_engine_missing" end
			return true
		end,
		recognize = recognize, recognize_file = recognize,
	}
end

--- Runs a body over a private service that is not started.
--- @param world table { unbound, capture_refusal, no_ocr, words }: what its parts answer; the
---   fixture adds { binds, captures, readings, closed, gray }.
--- @param body function (Service, world, log)
function M.with_service(world, body)
	world.binds, world.captures, world.readings, world.closed = {}, {}, {}, 0
	local loaded = {}
	for name, double in pairs({ [CAPTURE] = capture_part(world), [OCR] = ocr_part(world), [TARGETS] = false }) do
		loaded[name] = package.loaded[name] or false
		package.loaded[name] = double or nil
	end
	local ok, service, log = pcall(Session.load_with_log, "platform.system.vision.screen_vision")
	for name, module in pairs(loaded) do package.loaded[name] = module or nil end
	if not ok then error(service, 0) end
	body(service, world, log)
end

--- The options of a session with the given variables and display scale.
--- @param variables table|nil
--- @param scale number|nil
--- @return table options What the service's start takes.
function M.session(variables, scale)
	local environment = variables or { DISPLAY = ":0" }
	return {
		transport = "a transport", getenv = function(name) return environment[name] end,
		display_scale = function() return scale, "scripted" end,
	}
end

return M
