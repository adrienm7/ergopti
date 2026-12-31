--- tests/unit/hotstrings/engine/expander/test_quiet_typing.lua

--- ==============================================================================
--- MODULE: Quiet Typing In The Running Daemon
--- DESCRIPTION:
--- The shared vectors, then « leave my text alone » on the booted daemon: what is
--- typed stays as it is, what the magic key asks for still expands, the user is
--- told of each change, and everything comes back once it is off.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local TypographySettings = require("hotstrings.engine.dynamic.typography.typography_settings")
local TypographyResult = require("hotstrings.engine.dynamic.typography.typography_result")
local Layer = require("hotstrings.engine.dynamic.typography.layer")

require("tests.lua.hotstrings.matcher.quiet_typing_contract")(helpers)

local MAPPINGS = { World.mapping("fb★", "Facebook"), World.mapping("yt!", "YouTube") }
-- Each text, then what it shows while the features run and while they are quiet.
local TEXTS = {
	{ "yt!", "YouTube", "yt!", "a hotstring without the magic key" },
	{ "12+30=", "12+30=42", "12+30=", "a sum" },
	{ "l'ami", "l’ami", "l'ami", "an apostrophe" },
	{ "fb★", "Facebook ", "Facebook", "the magic key asks, and no space is added" },
}

--- Reads a shared file as the typography layer does.
local function read_shared(path)
	local handle = assert(io.open(require("core.fs.engine.paths").shared(path), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Runs a case on a fresh daemon with the real typography.
local function on_daemon(body)
	World.ready({
		mappings = MAPPINGS, foreground = { appId = "gedit", windowTitle = "notes" },
		prepare = function(world)
			Optional.with({ "lifecycle", "notifier" })(world)
			Layer._reset_for_tests()
			Layer.init({ platform = "linux", read_shared = read_shared })
			assert(Layer.configure({ active = true, apostrophe = true, quotes = true, spaces = true, ellipsis = true,
				dashes = true, language = "fr" }))
			package.loaded["hotstrings.engine.dynamic.typography.layer"] = Layer
			package.loaded["hotstrings.engine.dynamic.typography.typography_result"] = TypographyResult
			package.loaded["hotstrings.engine.dynamic.typography.typography_settings"] = setmetatable({
				current = function() return { language = "fr" } end, start_or_report = function() end,
				refresh = function() return true end,
			}, { __index = TypographySettings })
		end,
	}, function(world)
		assert(require("hotstrings.engine.word_reset").adopt_configuration({
			hotstrings = { magic_key_space_enabled = true, typed_sums_enabled = true } }))
		body(world, require("hotstrings.engine.matcher.quiet_typing"))
	end)
end

helpers.describe("leave my text alone in the daemon", function()
	for _, case in ipairs(TEXTS) do
		helpers.it("(leave-text-alone) " .. case[4], function()
			on_daemon(function(world)
				world.type(case[1])
				helpers.assert_eq(world.screen, case[2])
			end)
			on_daemon(function(world, Quiet)
				helpers.assert_eq(Quiet.toggle(), true)
				world.type(case[1])
				helpers.assert_eq(world.screen, case[3])
			end)
			on_daemon(function(world, Quiet)
				helpers.assert_eq(Quiet.is_on(), false, "a new start forgets the switch")
				Quiet.toggle()
				Quiet.toggle()
				world.type(case[1])
				helpers.assert_eq(world.screen, case[2])
			end)
		end)
	end

	helpers.it("(leave-text-alone) turns over with its action, which succeeds both ways", function()
		on_daemon(function(_, Quiet)
			local turn = require("shortcuts.engine.actions.own_features").handlers(function() return false end).leave_text_alone
			helpers.assert_eq({ turn(), Quiet.is_on() }, { true, true })
			helpers.assert_eq({ turn(), Quiet.is_on() }, { true, false })
		end)
	end)

	helpers.it("(leave-text-alone) tells the user of each change", function()
		on_daemon(function(world, Quiet)
			local texts = require("core.i18n.engine.i18n")
			Quiet.toggle()
			Quiet.toggle()
			local options = { level = "info", transient = true }
			helpers.assert_eq(world.called("notifier.send"), {
				{ texts.get("notify.leave_text_alone_on"), options }, { texts.get("notify.leave_text_alone_off"), options } })
		end)
	end)
end)
