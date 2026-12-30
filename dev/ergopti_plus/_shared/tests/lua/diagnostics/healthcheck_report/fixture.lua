--- _shared/tests/lua/diagnostics/healthcheck_report/fixture.lua

--- ==============================================================================
--- MODULE: Diagnostics Action Runner Fixture
--- DESCRIPTION:
--- The snapshot, the recording runner and the receipt assertions the action
--- runner contracts share.
--- ==============================================================================

local Runner = require("diagnostics.engine.healthcheck.report")

-- Set by the builder below, before any helper runs.
local helpers, DOCUMENTS

local function make_snapshot()
	return { schema_version = 2, driver = "linux", generated_at = "2026-01-02T03:04:05Z",
		sections = { versions = { ergopti_version = "1.2.3" }, paths = { diagnostics_dir = "/d" } } }
end

local I18N = "core.i18n.engine.i18n"

--- Runs body with the translator answering the key itself.
local function with_i18n(body)
	local previous = package.loaded[I18N]
	package.loaded[I18N] = { get = function(key) return "t:" .. key end }
	local ok, err = pcall(body)
	package.loaded[I18N] = previous
	if not ok then error(err, 0) end
end

--- A runner over recording effects. options: effects (overrides), ports.
local function harness(options)
	options = options or {}
	local record = { calls = {}, log = {}, results = {}, launches = {}, cancelled = {}, current = true, module_current = true }
	local function call(...) record.calls[#record.calls + 1] = { ... } end
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "error" }) do
		logger[level] = function(tag, fmt, ...) record.log[#record.log + 1] = { level, tag, string.format(fmt, ...) } end
	end
	local function launcher(kind)
		return function(target, done, current)
			call(kind, target)
			local launch = { kind = kind, done = done, current = current }
			record.launches[#record.launches + 1] = launch
			return { cancel = function() record.cancelled[#record.cancelled + 1] = kind end }
		end
	end
	local effects = {
		copy = function(text) call("copy", text); return true end,
		save = function(dir, name, text) call("save", dir, name, text); return dir .. "/" .. name end,
		make_dir = function(path) call("make_dir", path); return true end,
		exists = function(path) call("exists", path); return true end,
		notify = function(...) call("notify", ...) end,
		reveal = launcher("reveal"), open = launcher("open"), open_url = launcher("open_url"), extra = launcher("extra"),
	}
	for name, fn in pairs(options.effects or {}) do effects[name] = fn end
	local ports = {
		logger = logger, log = "tag", effects_with = function(overrides) record.overrides = overrides; return effects end,
		url_effects = { open_settings = "extra" }, module_current = function() return record.module_current end,
		perform_requires_loaded_owner = false, reveal_outcome = function() return false end,
	}
	for name, value in pairs(options.ports or {}) do ports[name] = value end
	record.runner = Runner.new(ports)
	record.effects = effects
	record.owner = { current = function() return record.current end,
		complete = function(result) record.results[#record.results + 1] = result end }
	function record.perform(action, paths, snapshot)
		return record.runner.perform(action, paths or { diagnostics_dir = "/d" }, DOCUMENTS, {}, nil, snapshot, record.owner)
	end
	return record
end

local function names(record)
	local out = {}
	for index, entry in ipairs(record.calls) do out[index] = entry[1] end
	return out
end

--- The last logged sentence, without any traceback.
local function sentence(record, index)
	return (record.log[index or #record.log][3]:gsub("\nstack traceback.*$", ""))
end

--- Asserts how a sentence ends.
local function ends_with(text, ending) helpers.assert_eq(text:sub(-#ending), ending) end

local function failed(record, message)
	helpers.assert_eq(record.results, { { ok = false } })
	local last = record.log[#record.log]
	helpers.assert_eq(last[1], "error")
	helpers.assert_contains(last[3], message)
end

--- Builds the fixture over a driver's test helpers and its shared tree.
return function(contract_helpers, shared_root)
	helpers = contract_helpers
	local SHARED = shared_root .. "/"
	DOCUMENTS = require("diagnostics.engine.healthcheck.snapshot").load_config(function(rel) return SHARED .. rel end)
	return { DOCUMENTS = DOCUMENTS, make_snapshot = make_snapshot, with_i18n = with_i18n, harness = harness,
		names = names, sentence = sentence, ends_with = ends_with, failed = failed }
end
