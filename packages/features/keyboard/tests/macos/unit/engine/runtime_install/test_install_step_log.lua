--- tests/unit/keyboard/engine/runtime_install/test_install_step_log.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Step Log
--- DESCRIPTION:
--- Pins keyboard/engine/runtime/install_step_log.lua, the live list the install
--- window shows in its log area.
---
--- ROOT CAUSE ENCODED: field report 2026-12-18: the install window showed only
--- « Téléchargement en cours — Préparation… » above a large empty black area,
--- so the user could not tell a slow step from a stuck one. Every step and
--- action must be a line with its state and duration, the download its bytes
--- and speed, and a failure its reason and the log path.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's names and folders come from the products manifest (the
-- generated app_dirs and repo_paths), so a rename needs no edit here.
local AppDirs = require("core.fs._generated.app_dirs")
local STEM = require("core.text._generated.repo_paths").products["app.file_stem"]
local SLUG = require("core.text._generated.repo_paths").products["app.slug"]

--- Fills a test text's {LOGS}, {CACHE}, {SUPPORT}, {CONFIG} (the macOS
--- folders), {STEM} and {SLUG} with the application's names.
--- @param text string
--- @return string
local function named(text)
	local values = {
		LOGS = AppDirs.macos.relative, CACHE = AppDirs.macos.cache_relative,
		SUPPORT = AppDirs.macos.support_relative, CONFIG = AppDirs.config.macos_relative,
		STEM = STEM, SLUG = SLUG,
	}
	return (text:gsub("{(%u+)}", values))
end

--- Words that echo their key and arguments, so the test reads every field.
local WORDS = {
	format = function(key, ...)
		local parts = { key }
		for _, value in ipairs({ ... }) do parts[#parts + 1] = tostring(value) end
		return table.concat(parts, "|")
	end,
	step_label = function(step) return "step:" .. step end,
	reason = function(reason) return "reason:" .. tostring(reason) end,
	log_path = function() return named("/Users/test/{LOGS}/today.log") end,
}

--- A fresh step log over a settable clock.
--- @return table log
--- @return table clock { now }
--- @return table Events
local function fresh()
	package.loaded["keyboard.engine.runtime.install_step_log"] = nil
	local StepLog = require("keyboard.engine.runtime.install_step_log")
	local clock = { now = 100 }
	return StepLog.new(function() return clock.now end), clock, require("keyboard.engine.runtime.install_progress").EVENT,
		StepLog
end

helpers.describe("remap engine install step log (install-step-log)", function()
	helpers.it("shows one running line with its download bytes and speed", function()
		local log, clock, Events, StepLog = fresh()
		log.apply({ kind = Events.STEP, step = "download", transfer = { path = "/tmp/a.partial", bytes = 40e6 } })
		clock.now = 104
		log.transfer(20e6)
		local lines = StepLog.render(log.lines(), clock.now, WORDS)
		helpers.assert_eq(#lines, 1)
		helpers.assert_eq(lines[1].state, "running")
		helpers.assert_eq(lines[1].text, "karabiner.install_progress.log.running|step:download|"
			.. "karabiner.install_progress.log.duration|4.0 — karabiner.install_progress.log.transfer|20.0|40.0|5.0")
	end)

	helpers.it("ends the running line with its duration when the next step starts", function()
		local log, clock, Events, StepLog = fresh()
		log.apply({ kind = Events.STEP, step = "download" })
		clock.now = 102.5
		log.apply({ kind = Events.STEP, step = "verify" })
		clock.now = 103
		log.apply({ kind = Events.DONE })
		local lines = StepLog.render(log.lines(), clock.now, WORDS)
		helpers.assert_eq({ lines[1].state, lines[2].state, lines[3].state }, { "done", "done", "done" })
		helpers.assert_eq(lines[1].text, "karabiner.install_progress.log.done|step:download|"
			.. "karabiner.install_progress.log.duration|2.5")
		helpers.assert_eq(lines[3].text, "karabiner.install_progress.done")
	end)

	helpers.it("marks the failing action red with its reason, then names the log", function()
		local log, clock, Events, StepLog = fresh()
		log.apply({ kind = Events.STEP, step = "install" })
		log.apply({ kind = Events.NOTE, note = "admin_password", outcome = "running" })
		clock.now = 110
		log.apply({ kind = Events.NOTE, note = "admin_password", outcome = "done" })
		log.apply({ kind = Events.NOTE, note = "files_copied", outcome = "running" })
		clock.now = 111
		log.apply({ kind = Events.FAILED, reason = "install_failed" })
		local lines = StepLog.render(log.lines(), clock.now, WORDS)
		helpers.assert_eq(#lines, 4)
		helpers.assert_eq(lines[2].text, "karabiner.install_progress.log.done|"
			.. "karabiner.install_progress.note.admin_password|karabiner.install_progress.log.duration|10.0")
		helpers.assert_eq(lines[3].state, "failed")
		helpers.assert_eq(lines[3].text, "karabiner.install_progress.log.failed|"
			.. "karabiner.install_progress.note.files_copied|karabiner.install_progress.log.duration|1.0|reason:install_failed")
		helpers.assert_eq(lines[4].text, named("karabiner.install_progress.log_hint|/Users/test/{LOGS}/today.log"))
		local running = 0
		for _, line in ipairs(lines) do if line.state == "running" then running = running + 1 end end
		helpers.assert_eq(running, 0, "nothing stays highlighted after a failure")
	end)

	helpers.it("names a canceled prompt as canceled, not failed", function()
		local log, clock, Events, StepLog = fresh()
		log.apply({ kind = Events.STEP, step = "install" })
		log.apply({ kind = Events.NOTE, note = "admin_password", outcome = "running" })
		log.apply({ kind = Events.CANCELLED })
		local lines = StepLog.render(log.lines(), clock.now, WORDS)
		helpers.assert_eq(lines[2].state, "cancelled")
	end)

	helpers.it("has every line text in every locale", function()
		local Progress = require("keyboard.engine.runtime.install_progress")
		local keys = { "log.running", "log.done", "log.failed", "log.cancelled", "log.transfer", "log.duration" }
		for _, note in pairs(Progress.NOTES) do keys[#keys + 1] = "note." .. note end
		for _, locale in ipairs({ "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no",
			"pl", "pt", "ru", "sv", "tr", "uk", "zh" }) do
			local text = assert(require("tests.support.source_file").read(helpers.driver_root()
				.. "../common/core/i18n/data/locales/" .. locale .. ".json"))
			for _, key in ipairs(keys) do
				helpers.assert_true(text:find('"karabiner.install_progress.' .. key .. '"', 1, true) ~= nil,
					locale .. " lacks " .. key)
			end
		end
	end)
end)
