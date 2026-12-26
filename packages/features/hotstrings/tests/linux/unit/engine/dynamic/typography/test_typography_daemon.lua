--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_daemon.lua

--- ==============================================================================
--- MODULE: Typography In The Daemon's Key Callbacks
--- DESCRIPTION:
--- Executes Main's actual character and control callbacks with the real
--- hotstring engine, the real typography layer and its shipped data; only the
--- output device, the focus guard and the metrics are doubles. A small screen
--- applies every key and every injection, so each case checks what the
--- application shows: the conversions, their Backspace undo, the pause that
--- empties the hotstring buffer, and the windows where nothing changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("hotstrings.engine.engine")
local DaemonCallbacks = require("tests.support.hotstrings.daemon_callbacks")

local LAYER = "hotstrings.engine.dynamic.typography.layer"
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
local IDLE_MS = 3000

local function drop_last(text, count)
	for _ = 1, count do text = text:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
	return text
end

--- Builds the daemon callbacks over a fresh engine and a configured layer.
--- @param options table|nil { mappings, app, mode, settings }
--- @return table world { type(text), backspace(), pause(), state }
local function daemon(options)
	options = options or {}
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
	}
end

helpers.describe("typography in the daemon", function()
	helpers.it("types the maintainer's example", function()
		local world = daemon()
		helpers.assert_eq(world.type([[L'important, c'est le "détail"... Non ?]]),
			"L’important, c’est le «\194\160détail\194\160»… Non\226\128\175?")
		helpers.assert_eq(world.state.category, "autocorrection", "the ledger keeps the edits with the corrections")
	end)

	helpers.it("gives back what was typed on an immediate Backspace, and leaves the place alone", function()
		local world = daemon()
		world.type("l'")
		helpers.assert_eq(world.backspace(), "l'")
		helpers.assert_eq(world.type("eau et l'air"), "l'eau et l’air")
	end)

	helpers.it("deletes one character after a conversion taken back", function()
		local world = daemon()
		helpers.assert_eq(world.type("foo ?b"), "foo ?b")
		helpers.assert_eq(world.backspace(), "foo ?")
	end)

	helpers.it("still knows the text a pause made the hotstrings forget", function()
		local world = daemon()
		world.type('le "dét')
		world.pause()
		helpers.assert_eq(world.type('ail" '), "le «\194\160détail\194\160» ")
		world.pause()
		helpers.assert_eq(world.type("?"), "le «\194\160détail\194\160»\226\128\175?")
		helpers.assert_eq(world.backspace(), "le «\194\160détail\194\160» ?")
	end)

end)

helpers.describe("typography in the daemon: a Backspace into the text the layer keeps", function()
	helpers.it("forgets a quotation taken back and erased", function()
		local world = daemon()
		world.type('un "')
		helpers.assert_eq(world.backspace(), 'un "')
		helpers.assert_eq(world.backspace(), "un ")
		helpers.assert_true(not world.type('mot"'):find("»", 1, true), "no closing mark without an opening one")
	end)

	helpers.it("replaces no space that a Backspace erased after a final hotstring", function()
		local world = daemon({ mappings = { { trigger = "vv", replacement = "v ", auto_expand = true,
			final_result = true } } })
		helpers.assert_eq(world.type("vv"), "v ")
		world.pause()
		helpers.assert_eq(world.backspace(), "v")
		helpers.assert_eq(world.type("?"), "v\226\128\175?")
	end)

end)

helpers.describe("typography in the daemon: hotstrings, windows and switches", function()
	helpers.it("keeps a quotation open around a final hotstring", function()
		local world = daemon({ mappings = { { trigger = "adn", replacement = "ADN", is_word = true,
			auto_expand = true, final_result = true } } })
		helpers.assert_eq(world.type('un "adn" ici'), "un «\194\160ADN\194\160» ici")
	end)

	helpers.it("leaves a character a hotstring took", function()
		local world = daemon({ mappings = { { trigger = "l'", replacement = "la ", auto_expand = true } } })
		helpers.assert_eq(world.type("l'"), "la ")
		helpers.assert_eq(world.state.injections, 1)
	end)

	helpers.it("changes nothing in a terminal, a code editor or a remote desktop", function()
		for _, app in ipairs({ "org.gnome.gnome-terminal", "code", "org.remmina.remmina" }) do
			local world = daemon({ app = app })
			helpers.assert_eq(world.type([[l'eau "vive" ?]]), [[l'eau "vive" ?]], app)
			helpers.assert_eq(world.state.injections, 0, app)
		end
	end)

	helpers.it("changes nothing where only the personal hotstrings run", function()
		local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
		local original = LanguageSettings.personal_only
		LanguageSettings.personal_only = function() return true end
		local world = daemon()
		local ok, shown = pcall(world.type, [[l'eau "vive" ?]])
		LanguageSettings.personal_only = original
		assert(ok, shown)
		helpers.assert_eq(shown, [[l'eau "vive" ?]])
	end)

	helpers.it("changes nothing in a field nobody could read, which may hold a password", function()
		local world = daemon({ mode = "window" })
		helpers.assert_eq(world.type("secret?l'eau"), "secret?l'eau")
	end)

	helpers.it("changes nothing while its switch is off", function()
		local world = daemon({ settings = { active = false } })
		helpers.assert_eq(world.type("l'eau ?"), "l'eau ?")
	end)
end)
