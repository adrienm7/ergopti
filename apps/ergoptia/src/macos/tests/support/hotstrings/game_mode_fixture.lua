--- tests/support/hotstrings/game_mode_fixture.lua

--- ==============================================================================
--- MODULE: Game Mode Fixture
--- DESCRIPTION:
--- A fresh game chat mode over recorded ports: the sources it selects, the badge,
--- the log lines and the chat looks on hand-fired timers.
--- ==============================================================================

local M = {}

local NAME = "hotstrings.engine.expander.game_chat_mode"

M.GAME = "com.mojang.minecraft"
M.FRENCH = "com.apple.keylayout.French"
M.ABC = "com.apple.keylayout.ABC"
M.KEY = { W = 13, T = 17, RETURN = 36, GRAVE = 50 }

local CODE_OF = { [13] = "KeyW", [17] = "KeyT", [36] = "Enter", [50] = "Backquote" }

--- A configuration listing the game, with its chat reference when `ref` is given.
function M.config(ref)
	return { layout = { game_keys_apps = { [M.GAME] = "physical" }, game_chat_keys = { [M.GAME] = { "KeyT" } },
		game_chat_vision = ref and { [M.GAME] = ref } or nil } }
end

M.REF = { image = M.GAME .. ".png", x = 0.05, y = 0.9, width = 0.4, height = 0.05 }

--- A key event: its flags and right Option.
function M.event(flags, right_option)
	return { getFlags = function() return flags or {} end, right_option = right_option }
end

local function vision_ports(world)
	return {
		window = function() return world.frame end,
		capture_region = function(rect, callback)
			world.captures[#world.captures + 1] = rect
			world.on_capture = callback
		end,
		match = function(image, templates, options, callback)
			world.matches[#world.matches + 1] = { image = image, templates = templates, options = options }
			world.on_match = callback
		end,
		reference_path = function(image) return "refs/" .. image end,
		after = function(ms, fn)
			local handle = { ms = ms, fn = fn }
			world.timers[#world.timers + 1] = handle
			return handle
		end,
		cancel = function(handle) handle.cancelled = true end,
		now = function() return world.clock end,
		limits = function() return world.limits end,
		matcher_options = function() return { threshold = 0.7 } end,
	}
end

local function ports(world)
	return {
		read_config = function() return world.config end,
		default_for = require("menu.engine.manifest_reader").default_for,
		watch_front = function(on_front)
			world.on_front = on_front
			return { stop = function() world.stopped = true end }
		end,
		frontmost_app = function() return world.front end,
		code_of = function(_, key_code) return CODE_OF[key_code] end,
		keycode_of = function() return world.resync_keycode end,
		right_option = function(e) return e.right_option == true end,
		current_source = function() return world.current or nil end,
		enabled_sources = function() return world.enabled or nil end,
		select_source = function(name, id)
			world.selected[#world.selected + 1] = { name = name, id = id }
			if world.refuse_select then return false end
			world.current = id
			return true
		end,
		show_indicator = function(text) world.badge[#world.badge + 1] = "show " .. text end,
		hide_indicator = function() world.badge[#world.badge + 1] = "hide" end,
		t = function(key) return key end,
		vision = vision_ports(world),
	}
end

--- The armed look, nil when none is.
function M.pending(world)
	local last = world.timers[#world.timers]
	if last == nil or last.cancelled or last.fired then return nil end
	return last
end

--- Fires the armed look.
function M.tick(world)
	local handle = assert(M.pending(world), "no look is armed")
	handle.fired = true
	world.clock = world.clock + handle.ms
	handle.fn()
end

--- Runs `body(Mode, world)` over a fresh module. `setup` overrides the world.
--- @param setup table
--- @param body function
function M.with(setup, body)
	local helpers = require("tests.helpers")
	local world = { config = M.config(), front = M.GAME, current = M.FRENCH, resync_keycode = 50,
		enabled = { ids = { M.FRENCH, M.ABC }, names = { "French", "ABC" } },
		selected = {}, badge = {}, logs = {}, captures = {}, matches = {}, timers = {}, clock = 0,
		frame = { x = 100, y = 50, width = 1000, height = 800 },
		limits = { budget_ms = 60, max_interval_ms = 800, grace_ms = 500, confirmations = 2, max_region_px = 200000 } }
	for key, value in pairs(setup or {}) do world[key] = value end
	helpers.with_fresh_modules({ NAME, "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...)
				world.logs[#world.logs + 1] = level .. " " .. string.format(message, ...)
			end
		end })
		local Mode = require(NAME)
		world.ports = ports(world)
		if not world.manual then
			Mode.init(world.ports)
			Mode.start()
		end
		local ok, failure = xpcall(body, debug.traceback, Mode, world)
		Mode._reset_for_test()
		if not ok then error(failure, 0) end
	end)
end

--- The logged lines of one level.
function M.logged(world, level)
	local lines = {}
	for _, line in ipairs(world.logs) do
		if line:sub(1, #level + 1) == level .. " " then lines[#lines + 1] = line:sub(#level + 2) end
	end
	return lines
end

return M
