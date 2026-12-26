--- tests/unit/ai/engine/settings/test_preferences_contract_outcomes.lua

--- ==============================================================================
--- MODULE: AI Preferences Contract Outcomes
--- DESCRIPTION:
--- Drives ai.engine.preferences through fake file, stat and clock ports and
--- asserts what reaches the writer and what each reader returns. The manifest and
--- the TOML decoder stay real.
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("menu.engine.manifest_reader")
local Outdated = require("settings.engine.migration.outdated")
local World = require("tests.support.settings.preferences_contract_world")

local PATH = World.PATH
local NAN = World.NAN
local HUGE = World.HUGE
local with_preferences = World.with_preferences
local owner = World.owner
local temperature = World.temperature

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
end)

helpers.describe("AI preference reads: batches", function()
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

helpers.describe("AI preference writes", function()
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
end)

helpers.describe("AI preference writes: revisions", function()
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
