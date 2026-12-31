--- tests/support/hotstrings/typography_world.lua

--- ==============================================================================
--- MODULE: Typography World (Linux tests)
--- DESCRIPTION:
--- Main's actual character and control callbacks over the real hotstring engine,
--- the real word-reset rules and the real typography layer with its shipped data;
--- only the output device, the focus guard and the metrics are doubles. A small
--- screen applies every key and every injection, so a case reads what the
--- application shows.
--- ==============================================================================

local Engine = require("hotstrings.engine.engine")
local WordReset = require("hotstrings.engine.word_reset")
local DaemonCallbacks = require("tests.support.hotstrings.daemon_callbacks")

local M = {}

local LAYER = "hotstrings.engine.dynamic.typography.layer"
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
local IDLE_MS = 3000

local function drop_last(text, count)
	for _ = 1, count do text = text:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
	return text
end

--- Builds the daemon callbacks over a fresh engine and a configured layer.
--- @param options table|nil { mappings, app, mode, settings,
---   arrow_resets_word = boolean, the driver's default when nil }
--- @return table world { type(text), backspace(), pause(), click(), arrow(), window(),
---   shortcut(), state, close() }: close() puts the word-reset settings back.
function M.new(options)
	options = options or {}
	local word_reset = WordReset.snapshot()
	if options.arrow_resets_word ~= nil then
		assert(WordReset.adopt_configuration({ hotstrings = { arrow_resets_word = options.arrow_resets_word } }))
	end
	local state = { screen = "", now = 1000, last_key = nil, injections = 0 }
	local engine = Engine.new()
	engine:load_mappings(options.mappings or {})
	local noop = function() end
	local injector = {
		_is_injecting = function() return false end,
		_begin_injection = noop,
		_end_injection = function() return {} end,
		caret_steps = function(text) return utf8.len(text) end,
		inject = function(erase, text, _, replay)
			state.injections = state.injections + 1
			state.screen = drop_last(state.screen, erase) .. text .. (replay or "")
			return { ok = true, cleanup_ok = true }
		end,
	}
	local character, control = DaemonCallbacks.new({
		engine = engine, injector = injector, now = function() return state.now end, app = options.app or "gedit",
		is_terminator = function(ch) return ch == " " end, automation_mode = options.mode,
		observe_key = function(now)
			local idle = state.last_key ~= nil and now - state.last_key >= IDLE_MS
			state.last_key = now
			return idle
		end,
		apply_control = WordReset.apply_control,
		record_hotstring = function(_, _, _, _, category) state.category = category end,
	})
	local layer = require(LAYER)
	layer._reset_for_tests()
	layer.init({ platform = "linux", read_shared = function(path)
		local handle = assert(io.open(require("core.fs.engine.paths").shared(path), "rb"))
		local text = handle:read("*a")
		handle:close()
		return text
	end })
	local settings = { active = true, apostrophe = true, quotes = true, spaces = true, ellipsis = true,
		dashes = true, language = "fr" }
	for name, value in pairs(options.settings or {}) do settings[name] = value end
	assert(layer.configure(settings))
	return {
		state = state,
		type = function(text)
			for char in text:gmatch(CODEPOINT) do
				state.now = state.now + 100
				state.screen = state.screen .. char
				character(char, 30)
			end
			return state.screen
		end,
		backspace = function()
			state.now = state.now + 100
			state.screen = drop_last(state.screen, 1)
			control("backspace", { mods = {} })
			return state.screen
		end,
		pause = function() state.now = state.now + IDLE_MS end,
		arrow = function() control("left", { mods = {} }) end,
		shortcut = function() control("f5", { mods = { ctrl = true } }) end,
		-- The resets Main asks of a click and of a window change.
		click = function() engine:reset(true, nil, "navigation", "elsewhere") end,
		window = function() engine:reset(true, nil, nil, "elsewhere") end,
		close = function() assert(WordReset.restore_configuration(word_reset)) end,
	}
end

return M
