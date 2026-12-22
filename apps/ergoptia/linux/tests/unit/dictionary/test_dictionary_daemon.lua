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
--- @param options table { mappings, app, blocked, no_layer }
--- @return table world { type(text), control(name), engine, injected, state, layer }
local function daemon(options)
	options = options or {}
	local state = { blocked = options.blocked == true, injected = {}, now = 1000 }
	local engine = Engine.new()
	engine:load_mappings(options.mappings or {})
	local destination = { field = "owned" }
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
	local noop = function() end
	local guard = {
		text_automation = function() return true, "field" end,
		blocks_text = function() return state.blocked end,
		current_context = function() return nil end,
		capture_text_owner = function() return destination end,
		invalidate = noop,
	}
	local environment = DaemonCallbacks.environment(state, engine, {
		injector = injector, secure_focus_guard = guard,
		WordReset = { observe_key = function() return false end, apply_typed_newline = noop,
			cascade_max_arrows = function() return 1 end, backspace_restore_enabled = function() return true end,
			backspace_restore_window_ms = function() return 500 end,
			apply_control = function() return "edited" end },
		terminators_mod = { is_terminator = is_end, terminator_is_consumed = function() return false end },
		_cached_app_id = options.app or "gedit",
	})
	local character, control = DaemonCallbacks.load(environment)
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
				return { autocorrect = true, completion = true, languages = { "fr" }, disabled_apps = {} }
			end, refresh = function() return true end },
			typed_languages = function() return {} end,
			typed_language_lists = function() return {} end,
			defer = function(fn) deferred[#deferred + 1] = fn end,
			overlay = state.overlay, prediction = nil,
			translate = function() return "Tab" end,
			capture_text_owner = guard.capture_text_owner,
			blocks_text = guard.blocks_text,
			inject = function(erase, text, target) return injector.inject(erase, text, false, nil, target) end,
			record_completion = function() end,
			engine = engine, dry_run = false,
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
