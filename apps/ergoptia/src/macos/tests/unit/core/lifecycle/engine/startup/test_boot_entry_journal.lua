--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_journal.lua

--- ==============================================================================
--- MODULE: What A Boot Leaves In Its Log
--- DESCRIPTION:
--- A boot that stops halfway is read from its log and its synchronous journal:
--- the facts they hold, the owner they are filed under, and the timing marks a
--- slow start is explained by.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local BOOT = "core.logger.engine.boot_profiler"
local ENVIRONMENT = "core.lifecycle.engine.launcher_environment"
local GATE = "keyboard.adapters.event_tap_gate"
local JOURNAL = "core.logger.adapters.boot_journal"
local PHASES = "metrics.engine.perf.phase_stats"
local OWN = "/cfg/HotstringsDirPath/"

--- The lines the journal received, each under its level.
local function journaled(world)
	local lines = {}
	for _, args in ipairs(world:calls(JOURNAL .. ".append")) do lines[args[2]] = args[1] end
	return lines
end

helpers.describe("the boot journal", function()
	helpers.it("holds the facts a stopped boot is explained by", function()
		local lines = journaled(World.booted({ env = { ERGOPTI_REMAP_GUARDIAN_STATUS = "ready" } }))
		for _, fact in ipairs({
			"Launcher environment keys present: PID; missing: none.",
			"Config dir resolved: /cfg/ (local).",
			"Native logger handshake committed: the launcher worker owns /Users/probe/Logs.",
			"First eventtap armed: the script-control panic-button tap is enabled.",
			"Remap guardian status reported by the launcher: ready.",
		}) do helpers.assert_eq(lines[fact], "INFO", fact) end
	end)

	helpers.it("names what is absent", function()
		local lines = journaled(World.booted({ modules = {
			[ENVIRONMENT] = { presence = function() return {}, { "PID" } end },
			[GATE] = { is_open = function() return false end },
			[JOURNAL] = { record_native_scripting_state = function() return false end },
		} }))
		for _, fact in ipairs({
			"Launcher environment keys present: none; missing: PID.",
			"Native scripting server witness publication unacknowledged.",
			"The script-control panic-button tap waits for the Accessibility permission.",
			"Remap guardian status reported by the launcher: absent.",
		}) do helpers.assert_eq(lines[fact], "INFO", fact) end
	end)

	helpers.it("ends the trail of the reload this boot follows, before anything else can stop it", function()
		local world = World.booted()
		helpers.assert_eq(#world:calls("diagnostics.adapters.reload_breadcrumb.record_boot"), 1)
		helpers.assert_true(world:position("diagnostics.adapters.reload_breadcrumb.record_boot")
			< world:position("settings.engine.paths.init"))
	end)
end)

helpers.describe("the boot log", function()
	--- The lines the entry point logs, in order, and whether each comes from it.
	local function said(world, wanted)
		local found = {}
		for _, line in ipairs(world.logs) do
			if wanted[line.text] then
				helpers.assert_eq(line.name, "init", line.text)
				helpers.assert_eq(line.level, wanted[line.text], line.text)
				found[#found + 1] = line.text
			end
		end
		return found
	end

	helpers.it("names each step under the entry point, to the last line", function()
		local banner = ("═"):rep(60)
		local steps = {
			"Accessibility permission is granted; arming input owners.", "Starting shortcuts module…",
			"Starting script control engine…", "Main modules initialized successfully.",
			"Starting dynamic hotstrings module…", "Loading common TOML hotstring files…",
			"Loading TOML file: a…", "Loading language TOML file: fr_b…", "Starting user interface components…",
			"User interface initialized successfully.", banner, "✅ Hammerspoon boot SUCCESSFUL.", banner,
		}
		local levels = {}
		for _, text in ipairs(steps) do
			levels[text] = (text:find("^Starting") or text:find("^Loading")) and "debug" or "info"
		end
		local world = World.booted({ dirs = { [OWN] = { "a.toml" } },
			files = { [OWN .. "_index.toml"] = "i", [OWN .. "fr/b.toml"] = "x" },
			modules = { ["hotstrings.engine.languages"] = {
				packs = function() return { { id = "fr", categories = { "b" } } } end } } })
		helpers.assert_eq(said(world, levels), steps)
	end)

	helpers.it("measures the loads and the sort in milliseconds", function()
		local clock = 1000
		local timer = { doAfter = function(_, fn) return { fn = fn, stop = function() end } end,
			secondsSinceEpoch = function()
				clock = clock + 2
				return clock
			end }
		local world = World.booted({ hs = { timer = timer } })
		helpers.assert_true(world:logged("info",
			"Loaded 0 TOML hotstring file(s) and 0 language file(s) in 2000.0ms.") ~= nil)
		helpers.assert_true(world:logged("info", "Final mapping sort completed in 2000.0ms.") ~= nil)
	end)

	helpers.it("names the slowest file, the first of two equals, and none without a file", function()
		helpers.assert_true(World.booted():logged("evidence",
			"Common hotstring load: 0 file(s), slowest 'none' 0.0 ms.") ~= nil)
		for _, ms in ipairs({ 0.5, 2 }) do
			local world = World.booted({ dirs = { [OWN] = { "a.toml", "b.toml" } },
				modules = { [PHASES] = { stop = function() return ms end } } })
			helpers.assert_true(world:logged("evidence",
				("Common hotstring load: 2 file(s), slowest 'a' %.1f ms."):format(ms)) ~= nil)
		end
	end)
end)

helpers.describe("the boot timing", function()
	helpers.it("starts before the modules, and marks each part of the hotstring load", function()
		local world = World.booted()
		helpers.assert_eq(world:order({ BOOT .. ".begin", BOOT .. ".trace_requires", BOOT .. ".stage" }),
			{ BOOT .. ".begin", BOOT .. ".trace_requires", BOOT .. ".stage" })
		local parts = {}
		for _, args in ipairs(world:calls(BOOT .. ".sub")) do parts[#parts + 1] = args[1] end
		helpers.assert_eq(parts, { "personal hotstrings", "extension packs", "dynamic hotstrings",
			"common hotstring files", "language hotstring files", "choice catalogue and cache stats" })
	end)

	helpers.it("ends the first-run stage when the wizard takes over", function()
		local world = World.booted({ modules = { ["onboarding.ui"] = { should_run = function() return true end } } })
		local marks = world:calls(BOOT .. ".mark")
		helpers.assert_eq(marks[#marks][1], "First-launch guard (onboarding check)")
	end)

	helpers.it("paces the collector before the modules fill the heap", function()
		local world = World.booted()
		helpers.assert_true(world:position("core.lifecycle.engine.collector_pacing.apply")
			< world:position("core.logger.engine.logger.initialize_privacy"))
	end)
end)
