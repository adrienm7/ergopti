--- tests/unit/dictionary/test_dictionary_start_words.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Start (Linux) — The Ports Of The Word Engine
--- DESCRIPTION:
--- What the start hands the word engine is called here: the words offered by the
--- release that runs, the time before a failed download is asked for again, the
--- layout the daemon emulates and the letters of the system's own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local START = "dictionary.engine.daemon_start"
local VERSION = require("updater.engine.version")

for _, name in ipairs({ "dictionary.engine", "dictionary.engine.dictionary_settings", "hotstrings.engine.catalogue.language_settings",
	"hotstrings.engine.language_conflicts", "core.fs.adapters.file_system", "core.logger.engine.monotonic" }) do
	require(name)
end

--- Starts the layer, then runs body(given, world) with the ports the word engine received.
local function started(changes, body)
	local world = { timers = {}, keys = {}, emulation = {} }
	local given
	local daemon = { focus_guard = {}, injector = {}, keystats = {}, defer = function(fn) fn() end }
	Recorder.with_modules({
		[START] = false,
		["core.logger.engine.shim"] = Recorder.logger(),
		["updater.engine.version"] = { VERSION = "1.2.3", SOURCE = changes.source or VERSION.SOURCE_BUILD,
			SOURCE_BUILD = VERSION.SOURCE_BUILD },
		["core.events.timer_scheduler"] = { after = function(seconds, fn) world.timers[#world.timers + 1] = { seconds, fn } end },
		["layouts.adapters.keyboard_layout"] = { base_symbol = function(keycode) return world.keys[keycode] end },
		["layouts.engine.registry.emulation"] = { status = function() return world.emulation end },
		["dictionary.engine.word_downloads"] = { files = function(...) world.files = { ... }; return "files" end },
		["dictionary.engine.word_owner"] = { init = function(ports) given = ports end },
		["dictionary.engine.learned_start"] = { start = function() end },
		["dictionary.engine.dictionary_layer"] = { init = function() end, apply_settings = function() end },
	}, function()
		require(START).start(daemon)
		body(given, world, daemon)
	end)
end

helpers.describe("dictionary layer start (Linux): the ports of the word engine", function()
	helpers.it("offers the words of the release that runs, none in a build of the sources", function()
		for source, release in pairs({ [VERSION.SOURCE_BUILD] = "1.2.3", [VERSION.SOURCE_LOCAL] = false }) do
			started({ source = source }, function(given, world, daemon)
				local arrived = function() end
				helpers.assert_eq(given.files(arrived), "files")
				helpers.assert_true(#world.files[1].languages > 0, "the published words are listed")
				helpers.assert_eq(world.files[2] or false, release)
				helpers.assert_true(rawequal(world.files[3], daemon.defer) and rawequal(world.files[5], arrived))
				local retry = function() end
				world.files[4](retry)
				local delay = require("core.timing.engine.timings").ms("adapters", "word_files_retry_ms") / 1000
				helpers.assert_eq(world.timers[1][1], delay, "a failed download waits, in seconds")
				helpers.assert_true(rawequal(world.timers[1][2], retry))
			end)
		end
	end)

	helpers.it("starts without a tray", function()
		started({}, function(given) helpers.assert_nil(given.changed()) end)
	end)

	helpers.it("takes the keys of the layout it emulates, only while it does", function()
		started({}, function(given, world)
			for _, case in ipairs({ { { active = true, id = "ergopti" }, "ergopti" }, { { active = false, id = "ergopti" } },
				{ { active = true } }, { false } }) do
				world.emulation = case[1]
				helpers.assert_eq(given.keyboard(), case[2])
			end
		end)
	end)

	helpers.it("reads the letter each key of the system's layout types", function()
		started({}, function(given, world)
			-- 16 is where a QWERTY has its Q, 26 the key on the right of its P.
			world.keys = { [16] = { text = "a", dead = false }, [26] = { text = "^", dead = true } }
			helpers.assert_eq(given.key_text("KeyQ"), "a")
			helpers.assert_nil(given.key_text("BracketLeft"), "a dead key types no letter")
			helpers.assert_nil(given.key_text("KeyA"))
		end)
	end)
end)
