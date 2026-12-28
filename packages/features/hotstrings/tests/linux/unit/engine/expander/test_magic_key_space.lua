--- tests/unit/hotstrings/engine/expander/test_magic_key_space.lua

--- ==============================================================================
--- MODULE: Magic Key Space In The Running Daemon
--- DESCRIPTION:
--- Types on the booted daemon with the real hotstring engine, the real rule and the
--- shipped characters: each case checks what the application shows once a hotstring
--- fired by the magic key gets its space (hotstrings.magic_key_space_enabled). The
--- shared cases are the ones macOS, Windows and the phone keyboard replay.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local TypographySettings = require("hotstrings.engine.dynamic.typography.typography_settings")
local TypographyResult = require("hotstrings.engine.dynamic.typography.typography_result")
local Layer = require("hotstrings.engine.dynamic.typography.layer")

local ENTER = 28
local NNBSP = "\226\128\175"
local MAPPINGS = {
	World.mapping("fb★", "Facebook"), World.mapping("op★", "("), World.mapping("yt!", "YouTube"),
	World.mapping("fin★", "Fin", { final_result = true }), World.mapping("go★", "go{Left}", { has_key_tokens = true }),
	World.mapping("se★", "secret", { is_private = true }), { trigger = "gm", replacement = "Gmail" },
}
-- The applications of the shared cases' fields.
local APPS = { text = "gedit", code = "code", terminal = "gnome-terminal" }

--- Reads a shared file as the typography layer does.
local function read_shared(path)
	local handle = assert(io.open(require("core.fs.engine.paths").shared(path), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Lets the daemon use the real typography, on or off.
local function use_typography(on, language)
	Layer._reset_for_tests()
	Layer.init({ platform = "linux", read_shared = read_shared })
	assert(Layer.configure({ active = on, apostrophe = true, quotes = true, spaces = true, ellipsis = true,
		dashes = true, language = "fr" }))
	local settings = { language = language }
	package.loaded["hotstrings.engine.dynamic.typography.layer"] = Layer
	package.loaded["hotstrings.engine.dynamic.typography.typography_result"] = TypographyResult
	package.loaded["hotstrings.engine.dynamic.typography.typography_settings"] = setmetatable({
		current = function() return settings end, start_or_report = function() end, refresh = function() return true end,
	}, { __index = TypographySettings })
end

--- Runs a case on a fresh daemon.
--- @param options table { off, mode, blocked, typography, language, app, mappings, repeats }
--- @param body function(world)
local function on_daemon(options, body)
	World.ready({
		mappings = options.mappings or MAPPINGS, mode = options.mode, blocked = options.blocked,
		repeat_enabled = options.repeats, foreground = { appId = options.app or "gedit", windowTitle = "notes" },
		prepare = function(world)
			Optional.with({ "lifecycle" })(world)
			use_typography(options.typography == true, options.language or "fr")
		end,
	}, function(world)
		assert(require("hotstrings.engine.word_reset").adopt_configuration({
			hotstrings = { magic_key_space_enabled = options.off ~= true } }))
		body(world)
	end)
end

--- What a text shows on a fresh daemon.
local function typed(text, options)
	local shown
	on_daemon(options or {}, function(world)
		world.type(text)
		shown = world.screen
	end)
	return shown
end

--- The keys of the shared cases, each answering the text before the caret.
local function keys(world)
	local function after(run)
		return function(...)
			run(...)
			return world.screen
		end
	end
	return {
		text = after(function() end), type = after(world.type), backspace = after(world.backspace),
		space = after(function() world.type(" ") end),
		-- The hook shows a press to the daemon before it lets the key through.
		enter = after(function()
			world.cb.onConsume({ code = ENTER, key = "enter", mods = {} })
			world.key("\n", ENTER)
		end),
		left = after(function() world.erase_screen(1); world.control("left") end),
		right = after(function(moved) world.screen = world.screen .. moved; world.control("right") end),
	}
end

require("tests.lua.hotstrings.matcher.automatic_space_contract")(helpers, require("core.text.engine.json"),
	require("core.fs.engine.paths").shared(""), function(options, body)
		on_daemon({
			off = not options.enabled, language = options.french and "fr" or "en", app = APPS[options.field],
			repeats = options.replacement == nil,
			mappings = options.replacement
				and { World.mapping(options.trigger, options.replacement, { is_word = true }) } or {},
		}, function(world) body(keys(world)) end)
	end)

helpers.describe("the space after a magic-key expansion", function()
	helpers.it("is read by the matcher and follows a final hotstring too", function()
		on_daemon({}, function(world)
			world.type("fb★")
			helpers.assert_eq(world.engine:current_buffer(), "Facebook ")
			world.type(",")
			helpers.assert_eq(world.engine:current_buffer(), "Facebook,")
		end)
		helpers.assert_eq(typed("fin★"), "Fin ")
		helpers.assert_eq(typed("fin★,"), "Fin,")
	end)

	helpers.it("changes nothing when it is off", function()
		on_daemon({ off = true }, function(world)
			world.type("fb★,")
			helpers.assert_eq(world.screen, "Facebook,")
			helpers.assert_eq(#world.injected, 1, "one burst, the expansion's")
			helpers.assert_eq(world.injected[1].replay, nil)
		end)
	end)

	helpers.it("comes neither after another key's hotstring nor after an output that presses a key", function()
		helpers.assert_eq(typed("yt!"), "YouTube")
		helpers.assert_eq(typed("gm "), "Gmail ")
		on_daemon({}, function(world)
			world.type("go★")
			helpers.assert_eq(world.injected[1].replay, nil)
		end)
	end)

	helpers.it("comes neither in a field nobody could read nor where the application is unknown", function()
		helpers.assert_eq(typed("fb★", { mode = "window" }), "Facebook")
		helpers.assert_eq(typed("fb★", { app = "" }), "Facebook")
	end)

	helpers.it("is counted as the driver's own character, apart from the text the hotstring typed", function()
		on_daemon({}, function(world)
			world.type("fb★,")
			local recorded = world.called("keys.record_hotstring")
			helpers.assert_eq(#recorded, 1, "taking the space back is no hotstring use")
			helpers.assert_eq(recorded[1][3], "Facebook")
			helpers.assert_eq(recorded[1][8], " ")
		end)
	end)

	helpers.it("is taken back after a pause", function()
		on_daemon({}, function(world)
			world.type("fb★")
			world.now = world.now + 5000
			world.type(",")
			helpers.assert_eq(world.screen, "Facebook,")
		end)
	end)

	helpers.it("gives the typography of the sign without the space", function()
		helpers.assert_eq(typed("fb★'", { typography = true }), "Facebook’")
		helpers.assert_eq(typed("fb★!", { typography = true }), "Facebook" .. NNBSP .. "!")
	end)
end)

helpers.describe("the space after a magic-key expansion: Backspace", function()
	helpers.it("undoes the expansion once the space is gone, and the magic key expands it again", function()
		on_daemon({}, function(world)
			world.type("fb★")
			world.backspace()
			helpers.assert_eq(world.engine:current_buffer(), "Facebook")
			world.backspace()
			helpers.assert_eq(world.screen, "fb")
			world.type("★")
			helpers.assert_eq(world.screen, "Facebook ")
		end)
	end)

	helpers.it("deletes one character when the second one comes late", function()
		on_daemon({}, function(world)
			world.type("fb★")
			world.backspace()
			world.now = world.now + 1000
			world.backspace()
			helpers.assert_eq(world.screen, "Faceboo")
		end)
	end)
end)
