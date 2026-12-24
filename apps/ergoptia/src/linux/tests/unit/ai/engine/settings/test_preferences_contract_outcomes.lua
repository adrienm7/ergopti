--- tests/unit/ai/engine/settings/test_preferences_contract_outcomes.lua

--- ==============================================================================
--- MODULE: AI Preferences Contract Outcomes
--- DESCRIPTION:
--- Drives ai.engine.preferences through fake file, stat and clock ports and
--- asserts what reaches the writer, what each reader returns and when the file
--- is read again. The manifest and the TOML decoder stay real.
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("menu.engine.manifest_reader")
local Writer = require("core.text.engine.toml_codec.writer")
local Outdated = require("settings.engine.migration.outdated")
local Timings = require("core.timing.engine.timings")
local Logger = require("core.logger.engine.shim")
require("core.text.engine.toml_codec")
require("core.text.engine.table_util")

local PATH = "/fake/config.toml"
local QUIET = Timings.ms("llm", "config_change_token_quiet_ms")
local NAN, HUGE = 0 / 0, math.huge
local STAMP_SEC = 1000
local STAMP_MS = STAMP_SEC * 1000

local function stat_image()
	return { type = "file", dev = 1, ino = 2, size = 3, mode = 4,
		mtime = { sec = STAMP_SEC, nsec = 0 }, ctime = { sec = STAMP_SEC, nsec = 0 } }
end

--- Loads a private copy of the owner over fake ports and restores every one.
--- @param options table|nil content, stat, no_luv.
--- @param body function body(preferences, world)
local function with_preferences(options, body)
	options = options or {}
	local world = { content = options.content, status = options.content and "ok" or "absent",
		stat = options.stat, reads = 0, writes = {}, reports = {}, errors = {}, refused_paths = {},
		now = { sec = 0, usec = 0 } }
	local saved = {}
	local saved_preload = package.preload.luv
	for _, name in ipairs({ "ai.engine.preferences", "settings.engine.paths", "luv" }) do
		saved[name] = package.loaded[name]
	end
	local originals = { read = Writer.read_classified, refusal = Writer.write_refusal,
		write = Writer.batch_write, report = Outdated.report, error = Logger.error }
	Writer.read_classified = function(path)
		world.reads = world.reads + 1
		world.read_path = path
		local content, status, detail = world.content, world.status, world.detail
		if world.during_read then world.during_read() end
		if status ~= "ok" then content = nil end
		return content, status, detail
	end
	Writer.write_refusal = function(path)
		world.refused_paths[#world.refused_paths + 1] = path
		return world.refusal
	end
	Writer.batch_write = function(path, operations, adapter, expected, on_error, admission, on_notice)
		world.writes[#world.writes + 1] = { path = path, operations = operations, adapter = adapter,
			expected = expected, admission = admission, on_notice = on_notice }
		if world.write_raises then error("disk full") end
		if world.write_result == nil then return true end
		return world.write_result, world.write_detail
	end
	Outdated.report = function(segments, detail)
		world.reports[#world.reports + 1] = { segments = segments, detail = detail }
	end
	Logger.error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end
	local ok, err = pcall(function()
		package.loaded["settings.engine.paths"] = { config = function(name)
			assert(name == "config.toml", "unexpected configuration file " .. tostring(name))
			return PATH
		end }
		if options.no_luv then
			package.loaded.luv = nil
			package.preload.luv = function() error("no luv on this host") end
		else
			package.loaded.luv = {
				fs_lstat = function(path)
					assert(path == PATH, "stat of another file")
					if not world.stat then return nil end
					local copy = {}
					for key, value in pairs(world.stat) do
						copy[key] = type(value) == "table" and { sec = value.sec, nsec = value.nsec } or value
					end
					return copy
				end,
				gettimeofday = function() return world.now.sec, world.now.usec end,
			}
		end
		package.loaded["ai.engine.preferences"] = nil
		local preferences = require("ai.engine.preferences")
		package.loaded.luv = saved.luv
		body(preferences, world)
	end)
	Writer.read_classified, Writer.write_refusal = originals.read, originals.refusal
	Writer.batch_write, Outdated.report, Logger.error = originals.write, originals.report, originals.error
	package.preload.luv = saved_preload
	for _, name in ipairs({ "ai.engine.preferences", "settings.engine.paths", "luv" }) do
		package.loaded[name] = saved[name]
	end
	if not ok then error(err, 0) end
end

local function owner(pending)
	local token = { busy = pending == true }
	function token.pending() return token.busy end
	return token
end

local function temperature(value) return "[llm.generation]\ntemperature = " .. value .. "\n" end

helpers.describe("AI preference admission and ownership", function()
	helpers.it("admits only without an owner and without a write refusal of config.toml", function()
		with_preferences(nil, function(preferences, world)
			helpers.assert_eq(preferences.admit(), true)
			helpers.assert_eq(world.refused_paths[1], PATH)
			world.refusal = "newer schema"
			helpers.assert_eq(preferences.admit(), false)
			world.refusal = nil
			local first = owner()
			helpers.assert_eq(preferences.acquire(first), true)
			helpers.assert_eq(preferences.admit(), false)
			helpers.assert_eq(preferences.release(first), true)
			helpers.assert_eq(preferences.admit(), true)
		end)
	end)

	helpers.it("gives one table owner the claim and refuses every other", function()
		with_preferences(nil, function(preferences)
			helpers.assert_eq(preferences.acquire(nil), false)
			helpers.assert_eq(preferences.acquire("owner"), false)
			helpers.assert_eq(preferences.admit(), true)
			local first, second = owner(), owner()
			helpers.assert_eq(preferences.acquire(first), true)
			helpers.assert_eq(preferences.acquire(second), false)
			helpers.assert_eq(preferences.release(second), false)
			helpers.assert_eq(preferences.admit(), false)
			helpers.assert_eq(preferences.release(first), true)
		end)
	end)

	helpers.it("keeps the claim while the owner still has compensation pending", function()
		with_preferences(nil, function(preferences)
			local first = owner(true)
			preferences.acquire(first)
			helpers.assert_eq(preferences.release(first), false)
			helpers.assert_eq(preferences.admit(), false)
			first.busy = false
			helpers.assert_eq(preferences.release(first), true)
			helpers.assert_eq(preferences.admit(), true)
		end)
	end)

	helpers.it("holds a revision current only unowned and unchanged", function()
		with_preferences({ content = temperature(0.5) }, function(preferences)
			local revision = preferences.generation()
			helpers.assert_eq(preferences.is_current_revision(revision), true)
			helpers.assert_eq(preferences.is_current_revision(revision - 1), false)
			local first = owner()
			preferences.acquire(first)
			helpers.assert_eq(preferences.is_current_revision(revision), false)
			helpers.assert_eq(preferences.is_current_revision(revision + 1), false)
			preferences.release(first)
			helpers.assert_eq(preferences.is_current_revision(revision), false)
			helpers.assert_eq(preferences.is_current_revision(revision + 1), true)
		end)
	end)
end)

helpers.describe("AI preference reads", function()
	helpers.it("refuses a path that no AI feature declares, in every reader", function()
		with_preferences(nil, function(preferences)
			for _, path in ipairs({ "llm.nope", "script.locale", 7 }) do
				for _, call in ipairs({
					function() preferences.get(path) end,
					function() preferences.get_with_status(path) end,
					function() preferences.get_many({ path }) end,
					function() preferences.mark_config_read({}, path, function() end) end,
					function() preferences.delete(path) end,
				}) do
					local ok, err = pcall(call)
					helpers.assert_eq(ok, false)
					helpers.assert_contains(tostring(err), "unknown AI preference")
				end
			end
		end)
	end)

	helpers.it("tells absence, a stored value and a crossed scalar apart", function()
		with_preferences(nil, function(preferences, world)
			local path = "llm.generation.temperature"
			for _, vector in ipairs({
				{ content = false, status = "absent" },
				{ content = "[llm]\nenabled = true\n", status = "absent" },
				{ content = "[llm.generation]\nmax_words = 4\n", status = "absent" },
				{ content = temperature(0.5), status = "ok", value = 0.5 },
				{ content = temperature('"hot"'), status = "invalid", report = path },
				{ content = "[llm]\ngeneration = 3\n", status = "invalid", report = "llm.generation" },
			}) do
				world.content = vector.content or nil
				world.status = vector.content and "ok" or "absent"
				world.reports = {}
				local value, status = preferences.get_with_status(path)
				helpers.assert_eq(status, vector.status)
				helpers.assert_eq(value, vector.value)
				helpers.assert_eq(preferences.get(path, "fallback"), vector.value or "fallback")
				if vector.report then
					helpers.assert_eq(world.reports[1].segments, vector.report)
				else
					helpers.assert_eq(#world.reports, 0)
				end
			end
		end)
	end)

	helpers.it("reads a case variant of an enum in its manifest spelling", function()
		with_preferences({ content = '[llm]\nagent_mode = "ACTION"\n' }, function(preferences)
			helpers.assert_eq(preferences.get("llm.agent_mode"), "action")
		end)
	end)

	helpers.it("returns detached tables from every reader", function()
		local content = '[llm.trigger]\ndisabled_apps = ["firefox"]\n'
		with_preferences({ content = content }, function(preferences)
			local path = "llm.trigger.disabled_apps"
			preferences.get(path)[1] = "edited"
			helpers.assert_eq(preferences.get(path)[1], "firefox")
			preferences.get_with_status(path)[1] = "edited"
			helpers.assert_eq(preferences.get(path)[1], "firefox")
			preferences.get_many({ path })[path][1] = "edited"
			helpers.assert_eq(preferences.get(path)[1], "firefox")
		end)
	end)

	helpers.it("resolves a batch from one source, with defaults and its revision", function()
		local content = "[llm.display]\nshow_info_bar = false\n"
		with_preferences({ content = content }, function(preferences, world)
			local values, source, revision = preferences.get_many({ "llm.display.show_info_bar",
				"llm.generation.max_words" })
			helpers.assert_eq(values["llm.display.show_info_bar"], false)
			helpers.assert_eq(values["llm.generation.max_words"], Manifest.default_for("llm.generation.max_words"))
			helpers.assert_eq(source.status, "ok")
			helpers.assert_eq(source.content, content)
			helpers.assert_eq(revision, preferences.generation())
			helpers.assert_eq(preferences.is_current_revision(revision), true)
			world.content = temperature(0.5)
			local _, _, after = preferences.get_many({})
			helpers.assert_eq(after, revision + 1)
		end)
	end)

	helpers.it("marks only the leaf its reader and its owner rule accept", function()
		with_preferences(nil, function(preferences, world)
			local path = "llm.generation.temperature"
			local function marked(value, accepts)
				local seen
				world.reports = {}
				preferences.mark_config_read({ llm = { generation = { temperature = value } } }, path,
					function(...) seen = table.concat({ ... }, "/") end, accepts)
				return seen
			end
			helpers.assert_eq(marked(0.5), "llm/generation/temperature")
			helpers.assert_eq(marked(0.5, function(value) return value == 0.5 end), "llm/generation/temperature")
			helpers.assert_eq(#world.reports, 0)
			helpers.assert_eq(marked(nil), nil)
			helpers.assert_eq(#world.reports, 0)
			helpers.assert_eq(marked(0.5, function() return false end), nil)
			helpers.assert_eq(world.reports[1].segments, path)
			helpers.assert_eq(world.reports[1].detail, Outdated.REFUSED)
			helpers.assert_eq(marked("hot"), nil)
		end)
	end)
end)

helpers.describe("AI preference writes", function()
	local VALID = {
		{ "llm.agent_mode", "action" },
		{ "llm.enabled", true },
		{ "llm.generation.temperature", -2.5 },
		{ "llm.trigger.disabled_apps", { "firefox", "kitty" } },
		{ "llm.trigger.disabled_apps", { 1, 2 } },
		{ "llm.trigger.disabled_apps", { true, false } },
		{ "llm.trigger.disabled_apps", {} },
	}
	local INVALID = {
		{ "llm.agent_mode", "sometimes" },
		{ "llm.enabled", "true" },
		{ "llm.generation.temperature", "0.5" },
		{ "llm.generation.temperature", NAN },
		{ "llm.generation.temperature", HUGE },
		{ "llm.generation.temperature", -HUGE },
		{ "llm.trigger.disabled_apps", "firefox" },
		{ "llm.trigger.disabled_apps", { "a", [5] = "b" } },
		{ "llm.trigger.disabled_apps", { "a", "b", [1.5] = "c" } },
		{ "llm.trigger.disabled_apps", { "a", [0] = "b" } },
		{ "llm.trigger.disabled_apps", { "a", name = "b" } },
		{ "llm.trigger.disabled_apps", { {} } },
		{ "llm.trigger.disabled_apps", { "a", 2 } },
		{ "llm.trigger.disabled_apps", { 1, NAN } },
		{ "llm.trigger.disabled_apps", { HUGE } },
		{ "llm.trigger.disabled_apps", { -HUGE } },
		{ "script.locale", "fr" },
	}

	helpers.it("sends each accepted value to the writer as its sparse operation", function()
		for _, vector in ipairs(VALID) do
			with_preferences(nil, function(preferences, world)
				helpers.assert_eq(preferences.set(vector[1], vector[2]), true, vector[1])
				helpers.assert_eq(#world.writes, 1)
				helpers.assert_eq(world.writes[1].path, PATH)
				helpers.assert_eq(world.writes[1].operations, { Manifest.sparse_operation(vector[1], vector[2]) })
			end)
		end
	end)

	helpers.it("writes nothing and logs the refusal for each rejected value", function()
		for index, vector in ipairs(INVALID) do
			with_preferences(nil, function(preferences, world)
				helpers.assert_eq(preferences.set(vector[1], vector[2]), false, "invalid vector " .. index)
				helpers.assert_eq(#world.writes, 0, "invalid vector " .. index)
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_contains(world.errors[1], "not persisted")
			end)
		end
	end)

	helpers.it("guards the write with the source it observed or the caller's snapshot", function()
		local content = temperature(0.5)
		with_preferences({ content = content }, function(preferences, world)
			preferences.set("llm.enabled", true)
			helpers.assert_eq(world.writes[1].expected, { status = "ok", content = content })
			helpers.assert_eq(world.writes[1].admission, nil)
			helpers.assert_eq(world.writes[1].on_notice, nil)
			local snapshot = { status = "ok", content = "older" }
			local function admission() return true end
			local function notice() end
			preferences.set_many({ ["llm.enabled"] = true }, snapshot, admission)
			helpers.assert_eq(world.writes[2].expected == snapshot, true)
			helpers.assert_eq(world.writes[2].admission == admission, true)
			preferences.set_many_with_notice({ ["llm.enabled"] = true }, snapshot, admission, notice)
			helpers.assert_eq(world.writes[3].expected == snapshot, true)
			helpers.assert_eq(world.writes[3].admission == admission, true)
			helpers.assert_eq(world.writes[3].on_notice == notice, true)
			helpers.assert_eq(preferences.set_with_notice("llm.enabled", true, notice), true)
			helpers.assert_eq(world.writes[4].on_notice == notice, true)
			helpers.assert_eq(world.writes[4].operations, { Manifest.sparse_operation("llm.enabled", true) })
		end)
	end)

	helpers.it("refuses a malformed batch before the writer", function()
		with_preferences(nil, function(preferences, world)
			local values = { ["llm.enabled"] = true }
			helpers.assert_eq(preferences.set_many(values, "stale"), false)
			helpers.assert_eq(preferences.set_many(values, nil, "not a function"), false)
			helpers.assert_eq(preferences.set_many("llm.enabled"), false)
			helpers.assert_contains(world.errors[#world.errors], "requires a table")
			world.refusal = "newer schema"
			helpers.assert_eq(preferences.set_many(values), false)
			world.refusal = nil
			preferences.acquire(owner())
			helpers.assert_eq(preferences.set_many(values), false)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

	helpers.it("retires the revision only for a committed write", function()
		with_preferences({ content = temperature(0.5) }, function(preferences, world)
			local revision = preferences.generation()
			world.write_result, world.write_detail = false, "source changed"
			helpers.assert_eq(preferences.set("llm.enabled", true), false)
			helpers.assert_contains(world.errors[1], "source changed")
			helpers.assert_eq(preferences.is_current_revision(revision), true)
			world.write_result, world.write_raises = nil, true
			helpers.assert_eq(preferences.set("llm.enabled", true), false)
			helpers.assert_contains(world.errors[2], "disk full")
			helpers.assert_eq(preferences.is_current_revision(revision), true)
			world.write_raises = false
			helpers.assert_eq(preferences.set("llm.enabled", true), true)
			helpers.assert_eq(preferences.is_current_revision(revision), false)
			helpers.assert_eq(preferences.is_current_revision(revision + 1), true)
		end)
	end)

	helpers.it("deletes an override by publishing the neutral value", function()
		with_preferences(nil, function(preferences, world)
			helpers.assert_eq(preferences.delete("llm.generation.max_words"), true)
			helpers.assert_eq(world.writes[1].operations, { Manifest.sparse_operation(
				"llm.generation.max_words", Manifest.default_for("llm.generation.max_words")) })
		end)
	end)
end)

helpers.describe("AI preference source observation", function()
	local path = "llm.generation.temperature"

	--- A file read once while it had already been quiet for long enough.
	local function quiet_world(body, options)
		options = options or { content = temperature(0.5), stat = stat_image() }
		with_preferences(options, function(preferences, world)
			preferences._set_clock_for_test(function() return world.clock or (STAMP_MS + QUIET) end)
			body(preferences, world)
		end)
	end

	helpers.it("reuses a settled read while no token field moves", function()
		quiet_world(function(preferences, world)
			local revision = preferences.generation()
			helpers.assert_eq(preferences.get(path), 0.5)
			local _, source = preferences.get_many({})
			helpers.assert_eq(world.reads, 1)
			helpers.assert_eq(source, { status = "ok", content = temperature(0.5) })
			source.content = "edited"
			local _, again = preferences.get_many({})
			helpers.assert_eq(again.content, temperature(0.5))
			helpers.assert_eq(preferences.generation(), revision)
		end)
	end)

	for _, field in ipairs({ "type", "dev", "ino", "size", "mode", "mtime.sec", "mtime.nsec", "ctime.sec", "ctime.nsec" }) do
		helpers.it("reads again when " .. field .. " alone moves", function()
			quiet_world(function(preferences, world)
				helpers.assert_eq(preferences.get(path), 0.5)
				world.content = temperature(0.7)
				local group, key = field:match("^(%a+)%.(%a+)$")
				if group then world.stat[group][key] = world.stat[group][key] - 1
				elseif field == "type" then world.stat.type = "link"
				else world.stat[field] = world.stat[field] + 1 end
				helpers.assert_eq(preferences.get(path), 0.7)
				helpers.assert_eq(world.reads, 2)
			end)
		end)
	end

	helpers.it("trusts a read only once both stamps are quiet, to the millisecond", function()
		for _, stamp in ipairs({ "mtime", "ctime" }) do
			local image = stat_image()
			image[stamp] = { sec = STAMP_SEC + 1, nsec = 500 * 1000 * 1000 }
			local edge = (STAMP_SEC + 1) * 1000 + 500 + QUIET
			quiet_world(function(preferences, world)
				world.clock = edge - 1
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 2, stamp .. " is still recent")
				world.clock = edge
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 3, stamp .. " settled, so the last call is served")
			end, { content = temperature(0.5), stat = image })
		end
	end)

	helpers.it("measures the quiet time on the system clock in milliseconds", function()
		for _, restore in ipairs({ false, true }) do
			with_preferences({ content = temperature(0.5), stat = stat_image() }, function(preferences, world)
				if restore then
					preferences._set_clock_for_test(function() return 0 end)
					preferences._set_clock_for_test(nil)
				end
				local function at(milliseconds)
					world.now = { sec = STAMP_SEC + math.floor(milliseconds / 1000), usec = (milliseconds % 1000) * 1000 }
				end
				at(QUIET - 1)
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 2)
				at(QUIET)
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 3)
			end)
		end
	end)

	helpers.it("forgets the settled read when the clock is replaced", function()
		quiet_world(function(preferences, world)
			preferences.get(path)
			preferences._set_clock_for_test(function() return STAMP_MS + QUIET end)
			preferences.get(path)
			helpers.assert_eq(world.reads, 2)
		end)
	end)

	helpers.it("does not trust a read during which the file moved", function()
		quiet_world(function(preferences, world)
			world.during_read = function() world.stat.ino = 9 end
			preferences.get(path)
			world.during_read = nil
			world.stat.ino = 2
			preferences.get(path)
			helpers.assert_eq(world.reads, 2)
		end)
	end)

	helpers.it("never serves a read that found no file from a token", function()
		quiet_world(function(preferences, world)
			preferences.get(path)
			preferences.get(path)
			helpers.assert_eq(world.reads, 2)
		end, { stat = stat_image() })
	end)

	helpers.it("reads an absent file, and a host without luv, on every call", function()
		for _, options in ipairs({ {}, { no_luv = true } }) do
			with_preferences(options, function(preferences, world)
				local value, status = preferences.get_with_status(path)
				helpers.assert_eq(value, nil)
				helpers.assert_eq(status, "absent")
				world.content, world.status = temperature(0.7), "ok"
				helpers.assert_eq(preferences.get(path), 0.7)
				helpers.assert_eq(world.reads, 2)
				helpers.assert_eq(world.read_path, PATH)
			end)
		end
	end)

	helpers.it("advances the revision once per changed source", function()
		with_preferences({ content = temperature(0.5) }, function(preferences, world)
			local first = preferences.generation()
			helpers.assert_eq(preferences.generation(), first)
			world.content = temperature(0.7)
			helpers.assert_eq(preferences.generation(), first + 1)
			helpers.assert_eq(preferences.get(path), 0.7)
		end)
	end)

	helpers.it("refuses an unreadable or malformed file instead of reading defaults", function()
		with_preferences({ content = temperature(0.5) }, function(preferences, world)
			world.status, world.detail = "error", "permission denied"
			local ok, err = pcall(preferences.get, path)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "unreadable: permission denied")
			world.status, world.content = "ok", "[llm\n"
			ok, err = pcall(preferences.get, path)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "malformed TOML")
		end)
	end)
end)

helpers.describe("AI preference detached image", function()
	local path = "llm.generation.temperature"
	local function image(content) return { status = "ok", content = content } end

	helpers.it("shows the candidate to readers only while its owner's callback runs", function()
		with_preferences({ content = temperature(0.5) }, function(preferences, world)
			local first, seen, source = owner(), nil, image(temperature(0.9))
			preferences.acquire(first)
			helpers.assert_eq(preferences.with_configuration(first, source, function()
				seen = preferences.get(path)
				local _, shown = preferences.get_many({})
				helpers.assert_eq(shown == source, true)
				return true
			end), true)
			helpers.assert_eq(seen, 0.9)
			helpers.assert_eq(world.reads, 0)
			helpers.assert_eq(preferences.get(path), 0.5)
		end)
	end)

	helpers.it("applies only on a literal true from the callback", function()
		with_preferences(nil, function(preferences)
			local first = owner()
			preferences.acquire(first)
			for _, result in ipairs({ 1, "yes", false }) do
				helpers.assert_eq(preferences.with_configuration(first, image(""), function() return result end), false)
			end
			helpers.assert_eq(preferences.with_configuration(first, { status = "absent" }, function() return true end), true)
		end)
	end)

	helpers.it("refuses a stranger and a nested image without running the callback", function()
		with_preferences(nil, function(preferences)
			local first, runs = owner(), 0
			local function count() runs = runs + 1; return true end
			helpers.assert_eq(preferences.with_configuration(first, image(""), count), false)
			preferences.acquire(first)
			helpers.assert_eq(preferences.with_configuration(owner(), image(""), count), false)
			helpers.assert_eq(runs, 0)
			preferences.with_configuration(first, image(""), function()
				helpers.assert_eq(preferences.with_configuration(first, image(""), count), false)
				return true
			end)
			helpers.assert_eq(runs, 0)
		end)
	end)

	helpers.it("rethrows a reader's own error and drops the image", function()
		with_preferences({ content = temperature(0.5) }, function(preferences)
			local first, failure = owner(), { "reader failed" }
			preferences.acquire(first)
			local ok, err = pcall(preferences.with_configuration, first, image(temperature(0.9)),
				function() error(failure) end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err == failure, true)
			helpers.assert_eq(preferences.get(path), 0.5)
		end)
	end)

	helpers.it("rejects a malformed candidate and reports its outdated leaves", function()
		with_preferences(nil, function(preferences, world)
			local first, runs = owner(), 0
			preferences.acquire(first)
			local ok, err = pcall(preferences.with_configuration, first, image("[llm\n"),
				function() runs = runs + 1 end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "malformed TOML")
			helpers.assert_eq(runs, 0)
			preferences.with_configuration(first, image(temperature('"hot"')), function() return true end)
			helpers.assert_eq(world.reports[1].segments, path)
		end)
	end)
end)
