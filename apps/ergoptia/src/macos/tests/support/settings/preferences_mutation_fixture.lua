--- tests/support/settings/preferences_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Preferences Over An In-Memory Disk
--- DESCRIPTION:
--- Runs the real preferences owner, its real manifest, codec and writer over a
--- disk held in a table, and records every log line it writes.
---
--- FEATURES & RATIONALE:
--- 1. The disk mirrors the file-system adapter: classified reads, conditional
---    publication and its admitted variant, each with the adapter's arguments.
--- 2. Each run gets its own preferences module, logger, outdated-entry ledger
---    and hotstring catalogue, so no case sees another case's state.
--- ==============================================================================

local helpers = require("tests.helpers")
local M = {}

M.MODULE = "settings.engine.preferences.preferences"
M.PATH = "/virtual/preferences_mutation/config.toml"
-- A save always writes these two empty tables: their owners hold nothing.
M.EMPTY = "\n[hotstrings]\nmodules = {  }\n\n[shortcuts]\nkeys = {  }\n"

--- Modules a run reloads, in no particular order.
local OWNED = {
	M.MODULE, "core.fs.adapters.file_system", "core.logger.engine.logger", "core.logger.engine.shim",
	"hotstrings.engine.matcher.choice_catalogue",
	"core.events.timer_scheduler", "gestures.engine.actions", "hotstrings.engine.expander",
	"hotstrings.engine.catalogue.personal_hotstrings", "hotstrings.engine.magic_key_display",
	"metrics.engine.privacy.text_cipher", "diagnostics.adapters.metadata_command_stats",
	"settings.engine.preferences.personal_file_adoption", "settings.engine.paths",
	"keyboard.engine.layers.script_chord_catalogue", "layouts.engine.registry.emulation",
}

--- Builds a logger that keeps each formatted line with its level.
--- @param lines table Receives `{ level, scope, text }` records.
--- @return table logger
local function recording_logger(lines)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(scope, template, ...)
			lines[#lines + 1] = { level = level, scope = scope,
				text = select("#", ...) > 0 and string.format(template, ...) or template }
			if lines.observer then lines.observer(lines[#lines]) end
		end
	end
	return logger
end

--- Builds the file-system adapter over a disk table.
--- @param run table The run owning `disk`, `reads`, `writes` and the refusals.
--- @return table adapter
local function memory_file_system(run)
	local adapter = {}
	function adapter.read_with_status(path, on_error)
		run.reads[#run.reads + 1] = { path = path, on_error = on_error }
		if run.on_read then run.on_read(path, #run.reads) end
		if run.unreadable then return nil, "error", "permission denied" end
		if run.disk[path] == nil then return nil, "absent" end
		return run.disk[path], "ok"
	end
	local function publish(path, content, expected, on_error)
		if run.on_write then run.on_write(path, content) end
		local status = run.disk[path] == nil and "absent" or "ok"
		if run.refuse_write then return false, run.refuse_write, run.receipt end
		if status ~= expected.status or (status == "ok" and run.disk[path] ~= expected.content) then
			return false, "source changed"
		end
		run.writes[#run.writes + 1] = { path = path, content = content, on_error = on_error }
		run.disk[path] = content
		return true, nil, run.receipt
	end
	function adapter.write() error("a conditional publication is required") end
	adapter.write_if_unchanged = publish
	function adapter.write_if_unchanged_admitted(path, content, expected, on_error, admission)
		run.admissions = (run.admissions or 0) + 1
		if run.before_admission then run.before_admission() end
		if admission() ~= true then return false, "publication admission refused" end
		return publish(path, content, expected, on_error)
	end
	return adapter
end

--- Runs a body against a fresh preferences owner.
--- @param source string|nil config.toml bytes, nil for an absent file.
--- @param body function Receives (preferences, run).
--- @param prepare function|nil Receives (run) before preferences is loaded.
function M.with(source, body, prepare)
	helpers.with_stub_scope(OWNED, function()
		local run = { disk = { [M.PATH] = source }, reads = {}, writes = {}, lines = {}, path = M.PATH }
		local logger = recording_logger(run.lines)
		package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
		-- Several modules hold the ledger, so it is emptied rather than replaced.
		require("settings.engine.migration.outdated").reset_for_tests()
		run.file_system = memory_file_system(run)
		package.loaded["core.fs.adapters.file_system"] = run.file_system
		if prepare then prepare(run) end
		body(helpers.load_with_stubs(M.MODULE, run.hs), run)
	end)
end

--- Asserts that a call raises an error whose text holds a fragment.
--- @param call function
--- @param fragment string
function M.raises(call, fragment)
	helpers.assert_contains(tostring(helpers.assert_throws(call, "expected an error holding: " .. fragment)), fragment)
end

--- Asserts that a call raises an error that names the calling line, not the callee's.
--- @param call function Calls the owner without a tail call.
--- @param fragment string
function M.blames_caller(call, fragment)
	local message = tostring(helpers.assert_throws(call, "expected an error holding: " .. fragment))
	helpers.assert_contains(message, "_mutation.lua:")
	helpers.assert_contains(message, fragment)
end

--- Decodes the file of a run.
--- @param run table
--- @return table document
function M.decoded(run)
	return require("core.text.engine.toml_codec").decode(run.disk[M.PATH])
end

--- The recorded lines of one level.
--- @param run table
--- @param level string
--- @return table texts
function M.texts(run, level)
	local texts = {}
	for _, line in ipairs(run.lines) do
		if line.level == level then texts[#texts + 1] = line.text end
	end
	return texts
end

--- The outdated entries reported so far, as path -> reason.
--- @param run table
--- @return table reasons
function M.outdated(run)
	local reasons = {}
	for _, line in ipairs(run.lines) do
		local path, reason = line.text:match("^Outdated configuration entry '(.-)' ignored %((.*)%); ")
		if path then reasons[path] = reason end
	end
	return reasons
end

--- Loads one source and returns the flat values with what was reported.
--- @param source string config.toml bytes.
--- @param prepare function|nil See M.with.
--- @return table values
--- @return table reasons
function M.load(source, prepare)
	local values, reasons
	M.with(source, function(preferences, run)
		local loaded, status = preferences.load(run.path)
		helpers.assert_eq(status, "ok", "the source loads")
		values, reasons = loaded, M.outdated(run)
	end, prepare)
	return values, reasons
end

return M
