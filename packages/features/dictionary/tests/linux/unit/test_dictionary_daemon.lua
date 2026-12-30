--- tests/unit/dictionary/test_dictionary_daemon.lua

--- ==============================================================================
--- MODULE: Dictionary Layer In The Daemon's Key Callbacks
--- DESCRIPTION:
--- Executes Main's actual character and control callbacks with the real
--- hotstring engine, the real dictionary layer and the shipped French
--- dictionary; only the output device, the focus guard and the metrics are
--- doubles. Pins that a correction is committed exactly like an
--- autocorrection hotstring (one injection, the end character replayed, the
--- Backspace undo), that a catalogue hotstring and a protected or excluded
--- window keep it silent, and that a completion is offered and taken with Tab.
--- ==============================================================================

local helpers = require("tests.helpers")
local DaemonCallbacks = require("tests.support.hotstrings.daemon_callbacks")
local Dictionary = require("dictionary.engine")
local Engine = require("hotstrings.engine.engine")

local LAYER = "dictionary.engine.dictionary_layer"
local TAB = require("platform.input.evdev_codes").KEY_TAB

-- The shipped dictionaries are read once for the whole file.
local _shared_engine = nil

local function is_end(ch) return ch == " " or ch == "," or ch == "." or ch == "'" end

--- Builds the daemon callbacks over a fresh engine and, unless asked not to,
--- a started dictionary layer.
--- @param options table { mappings, app, blocked, no_layer, words = the word engine shared with the phones }
--- @return table world { type(text), control(name), engine, injected, state, layer }
local function daemon(options)
	options = options or {}
	local state = { blocked = options.blocked == true, injected = {}, now = 1000 }
	local engine = Engine.new()
	engine:load_mappings(options.mappings or {})
	local injector = {
		_is_injecting = function() return false end,
		_begin_injection = function() end,
		_end_injection = function() return {} end,
		caret_steps = function(text) return utf8.len(text) end,
		inject = function(erase, text, private, replay)
			state.injected[#state.injected + 1] = { erase = erase, text = text, private = private, replay = replay }
			return { ok = true, cleanup_ok = true }
		end,
	}
	local character, control = DaemonCallbacks.new({
		engine = engine, injector = injector, now = function() return state.now end, app = options.app or "gedit",
		is_terminator = is_end, blocks_text = function() return state.blocked end,
	})
	local layer = helpers.load_module(LAYER)
	if not options.no_layer then
		local deferred = {}
		state.overlay = {
			show = function(candidates) state.shown = candidates; return true end,
			shows = function(candidates) return state.shown ~= nil and rawequal(state.shown, candidates) end,
			is_showing = function() return state.shown ~= nil end,
			hide = function() state.shown = nil; return true end,
		}
		layer.init({
			data_dir = require("core.fs.engine.paths").shared("dictionary/data"),
			dictionary = setmetatable({ new = function(opts)
				_shared_engine = _shared_engine or Dictionary.new(opts)
				return _shared_engine
			end }, { __index = Dictionary }),
			decode_toml = require("core.text.engine.toml_codec.codec").decode,
			settings = { current = function()
				return { correct = "auto", completion = true, learn_times = 2, languages = { "fr" }, disabled_apps = {} }
			end, refresh = function() return true end },
			typed_languages = function() return {} end,
			typed_language_lists = function() return {} end,
			defer = function(fn) deferred[#deferred + 1] = fn end,
			overlay = state.overlay, prediction = nil,
			translate = function() return "Tab" end,
			capture_text_owner = function() return { field = "owned" } end,
			blocks_text = function() return state.blocked end,
			inject = function(erase, text, target) return injector.inject(erase, text, false, nil, target) end,
			record_completion = function() end,
			caret_steps = function() error("no Backspace is counted here") end,
			engine = engine, dry_run = false,
			words = options.words or require("tests.lua.dictionary.words_double").silent(),
		})
		layer.apply_settings("test")
		for _, fn in ipairs(deferred) do fn() end
		helpers.assert_true(layer.is_ready(), "the layer must load its dictionaries on its own turn")
	end
	return {
		type = function(text)
			for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
				state.now = state.now + 50
				character(ch, 0)
			end
		end,
		control = function(name) state.now = state.now + 50; control(name, {}) end,
		engine = engine, injected = state.injected, state = state, layer = layer,
	}
end

helpers.describe("dictionary layer in the daemon callbacks", function()
	helpers.it("dictionary daemon corrects the finished word like an autocorrection hotstring", function()
		local world = daemon()
		world.type("tres ")
		helpers.assert_eq(world.injected, { { erase = 5, text = "très", private = false, replay = " " } })
		helpers.assert_eq(world.engine:current_buffer(), "très ", "the buffer reads what the field holds")
		world.layer._reset_for_tests()
	end)

	helpers.it("dictionary daemon gives back the typed word and its end character on one Backspace", function()
		local world = daemon()
		world.type("tres ")
		world.control("backspace")
		helpers.assert_eq(#world.injected, 2)
		-- The Backspace removed the replayed space; the undo erases « très » and types « tres  ».
		helpers.assert_eq(world.injected[2].erase, 4)
		helpers.assert_eq(world.injected[2].text, "tres ")
		helpers.assert_eq(world.engine:current_buffer(), "tres ")
		world.layer._reset_for_tests()
	end)

	helpers.it("dictionary daemon leaves the word to a catalogue hotstring that fired", function()
		local world = daemon({ mappings = { { trigger = "tres", replacement = "TRES" } } })
		world.type("tres ")
		helpers.assert_eq(#world.injected, 1)
		helpers.assert_eq(world.injected[1].text, "TRES", "the hotstring, never the dictionary")
		world.layer._reset_for_tests()
	end)

	helpers.it("dictionary daemon never corrects in a protected field or an excluded application", function()
		for _, options in ipairs({ { blocked = true }, { app = "kitty" } }) do
			local world = daemon(options)
			world.type("tres ")
			helpers.assert_eq(#world.injected, 0)
			world.layer._reset_for_tests()
		end
	end)

	helpers.it("dictionary daemon types normally before the layer has started", function()
		local world = daemon({ no_layer = true })
		world.type("tres ")
		helpers.assert_eq(#world.injected, 0)
		helpers.assert_eq(world.engine:current_buffer(), "tres ")
	end)

	helpers.it("dictionary daemon offers a completion while typing and Tab accepts it", function()
		local world = daemon()
		world.type("bonj")
		helpers.assert_eq(world.state.shown[1].to_type, "bonjour")
		helpers.assert_true(world.layer.handle_shortcut({ code = TAB, mods = {} }))
		helpers.assert_eq(world.injected, { { erase = 0, text = "our", private = false } })
		helpers.assert_eq(world.engine:current_buffer(), "bonjour")
		world.type(" ")
		helpers.assert_eq(#world.injected, 1, "an accepted word is a word: nothing to correct")
		world.layer._reset_for_tests()
	end)

	helpers.it("dictionary daemon withdraws the completion on an end character and a control key", function()
		local world = daemon()
		world.type("bonj")
		helpers.assert_true(world.state.shown ~= nil)
		world.control("left")
		helpers.assert_eq(world.state.shown, nil, "a control key withdraws it")
		world.type("o")
		world.type(" ")
		helpers.assert_eq(world.state.shown, nil, "an end character withdraws it")
		world.layer._reset_for_tests()
	end)
end)

helpers.describe("word engine shared with the phones in the daemon callbacks", function()
	helpers.it("dictionary daemon keeps the word typed once Backspace takes a correction of the word engine back", function()
		local kept = {}
		local words = require("tests.lua.dictionary.words_double").silent()
		words.is_ready = function() return true end
		words.correct = function(before)
			if before == "je sius" then return { text = "suis", erase = 4, kind = "edit", word = "sius" } end
			return nil
		end
		words.learn = function() return true end
		words.best_ending = function() return nil end
		words.keep = function(word) kept[#kept + 1] = word end
		local world = daemon({ words = words })
		world.type("je sius ")
		helpers.assert_eq(world.injected[#world.injected].text, "suis")
		helpers.assert_eq(kept, {}, "nothing is kept before the undo")
		world.control("backspace")
		helpers.assert_eq(world.injected[#world.injected].text, "sius ")
		helpers.assert_eq(kept, { "sius" })
		world.layer._reset_for_tests()
	end)
end)
