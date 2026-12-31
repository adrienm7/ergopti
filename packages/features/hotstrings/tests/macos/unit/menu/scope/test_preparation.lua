--- tests/unit/hotstrings/menu/scope/test_preparation.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope Preparation
--- DESCRIPTION:
--- What the scope refuses before anything changes, which groups a new collision
--- priority reloads, when the override store is held, and why a composed restore
--- skips the category.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.scope")

local function prepared(world)
	local answer, why = world.config.prepare_batch("config", {}, {})
	return answer, why
end

local function refused(world, expected)
	local answer, why = prepared(world)
	helpers.assert_eq(answer, false, expected)
	helpers.assert_true(tostring(why):find(expected, 1, true) ~= nil, tostring(why))
end

helpers.describe("a scope that cannot be prepared", function()
	local CASES = {
		{ "not read cleanly", function(w) w.snapshot = nil end },
		{ "disk refused", function(w) w.refuse.prepare = true end },
		{ "changed since it was loaded", function(w) w.file_source = { status = "ok", content = "new" } end },
		{ "changed since it was loaded", function(w) w.file_source = { status = "absent" } end },
		{ "not valid TOML", function(w)
			w.store.parse_override_content = function() error("bad table", 0) end
		end },
		{ "cannot address", function(w)
			w.changes = { { override = { "rolls" }, field = "color", value = "#000" } }
		end },
	}

	helpers.it("says why and prepares nothing", function()
		for _, case in ipairs(CASES) do
			World.run(function(world)
				case[2](world)
				refused(world, case[1])
				helpers.assert_eq(world.batch, nil, case[1])
			end)
		end
	end)

	helpers.it("accepts a source that is still absent", function()
		World.run(function(world)
			world.store.committed.source = { status = "absent" }
			world.file_source = { status = "absent" }
			helpers.assert_eq(prepared(world), "batch")
		end)
	end)

	helpers.it("finds each change in the table of its category, section or extension", function()
		World.run(function(world)
			world.changes = {
				{ override = { "rolls" }, field = "color", value = "c" },
				{ override = { "rolls" }, section = "Upper", field = "priority", value = 7 },
				{ override = { "ext", "pack" }, field = "color", value = "e" },
				{ override = { "rolls" }, field = "delay", value = 1.5 },
			}
			world.parsed = { rolls = { color = "c", delay = 1.5, sections = { upper = { priority = 7 } } },
				["ext.pack"] = { color = "e" } }
			helpers.assert_eq(prepared(world), "batch")
		end)
	end)

	helpers.it("refuses an unreadable or malformed preference file", function()
		World.run(function(world)
			world.content_status = "error"
			helpers.assert_eq(pcall(prepared, world), false)
			world.content_status, world.content = "ok", "[hotstrings"
			helpers.assert_eq(pcall(prepared, world), false)
			world.content_status, world.content = "absent", nil
			helpers.assert_eq(prepared(world), "batch")
		end)
	end)
end)

helpers.describe("the rows written to the preferences", function()
	helpers.it("delete what the scope does not own and the legacy category delays", function()
		World.run(function(world)
			world.keymap.add_group("rolls", { { name = "sfb" }, { name = "-" }, { name = "m", is_module_placeholder = true },
				{ name = "a.b" } })
			world.keymap.add_group("a.b", { { name = "c" } })
			world.keymap.list_groups = function() return world.keymap.groups end
			world.config.owned_paths()
			world.content = table.concat({ "[hotstrings]", "enabled = true", "delays = { rolls = 1.0, kept = 2.0 }",
				"[hotstrings.groups]", "gone = true", "[hotstrings.modules.rolls]", "m = true", "" }, "\n")
			local answer = world.config.prepare_batch("config", {
				{ section = "hotstrings.groups", key = "rolls", value = true },
				{ section = "hotstrings.modules.rolls", key = "sfb", value = false },
				{ section = "hotstrings.modules.rolls", key = "m", value = false },
				{ section = "hotstrings.groups", key = "gone", value = true },
				{ section = "hotstrings", key = "enabled", delete = true },
			}, {})
			helpers.assert_eq(answer, "batch")
			local rows = world.batch.rows
			local deleted, written = {}, {}
			for _, row in ipairs(rows) do
				local path = row.section .. "." .. row.key
				if row.delete then deleted[path] = true else written[path] = row.value end
			end
			helpers.assert_eq(written["hotstrings.groups.rolls"], true)
			helpers.assert_eq(written["hotstrings.modules.rolls.sfb"], false)
			helpers.assert_eq(deleted["hotstrings.modules.rolls.m"], true, "a placeholder is not owned")
			helpers.assert_eq(deleted["hotstrings.groups.gone"], true)
			helpers.assert_eq(deleted["hotstrings.enabled"], true)
			helpers.assert_eq(written["hotstrings.delays"], { kept = 2 }, "only the categories the file owns are removed")
			helpers.assert_eq(world.batch.path, "config")
			helpers.assert_eq(world.batch.source.status, "ok")
		end)
	end)

	helpers.it("maps each settings row to the flat preference it changes", function()
		World.run(function(world)
			local keys = world.ports.demotion_keys({ { section = "hotstrings", key = "enabled" },
				{ section = "hotstrings.nowhere", key = "nothing" } })
			helpers.assert_eq(keys, { keymap = true })
		end)
	end)
end)

helpers.describe("what the scope names", function()
	helpers.it("lists the real groups and sections, sorted", function()
		World.run(function(world)
			world.keymap.add_group("rolls", { { name = "sfb" }, { name = "-" }, { name = "m", is_module_placeholder = true } })
			world.keymap.add_group("autocorrection", { { name = "a" } })
			local paths = {}
			for _, path in ipairs(world.config.owned_paths()) do
				if path:find("^hotstrings%.groups%.") or path:find("^hotstrings%.modules%.") then paths[#paths + 1] = path end
			end
			local listed = table.concat(paths, " ")
			helpers.assert_true(listed:find("hotstrings.modules.rolls.sfb", 1, true) ~= nil, listed)
			helpers.assert_eq(listed:find("rolls.-", 1, true), nil, listed)
			helpers.assert_eq(listed:find("rolls.m", 1, true), nil, listed)
			helpers.assert_true(listed:find("modules.autocorrection.a", 1, true)
				< listed:find("modules.rolls.sfb", 1, true), listed)
		end)
	end)

	helpers.it("measures delays from the base delay the mode leaves", function()
		local Manifest = require("menu.engine.manifest_reader")
		local KEY = require("settings._generated.keys").KEY.HOTSTRINGS_EXPANSION_DELAY
		for mode, expected in pairs({ recommended = Manifest.recommended_for(KEY), clear = Manifest.default_for(KEY) }) do
			World.run(function(world)
				world.scope.apply("hotstrings", mode)
				prepared(world)
				helpers.assert_eq(world.base, expected, mode)
			end)
		end
	end)
end)

-- The groups an apply reloads when the overrides go from `before` to `after`.
local function reloads(before, after, listed)
	local seen = {}
	World.run(function(world)
		for _, name in ipairs({ "rolls", "autocorrection" }) do world.keymap.add_group(name, {}) end
		world.keymap.inventory = { rolls = { sections = {}, metadata = {} },
			autocorrection = { sections = {}, metadata = {} } }
		if listed then
			-- The engine's own walk order, which the reload order must not follow.
			setmetatable(world.keymap.inventory, { __pairs = function(entries)
				local index = 0
				return function()
					index = index + 1
					local name = listed[index]
					if name then return name, entries[name] end
				end, entries, nil
			end })
		end
		world.store.committed.overrides = before
		world.parsed = after
		World.prepare(world)
		world.ports.runtime.apply({}, {})
		for _, call in ipairs(world.keymap.log) do
			if call[1] == "disable_group" then seen[#seen + 1] = call[2] end
		end
	end)
	return seen
end

helpers.describe("a new collision priority", function()
	helpers.it("reloads the groups it concerns, in name order", function()
		helpers.assert_eq(reloads({}, {}), {})
		helpers.assert_eq(reloads({ rolls = { priority = 1 } }, { rolls = { priority = 2 } }), { "rolls" })
		helpers.assert_eq(reloads({}, { rolls = { priority = 2 }, autocorrection = { priority = 3 } }),
			{ "autocorrection", "rolls" })
		helpers.assert_eq(reloads({}, { rolls = { priority = 2 }, autocorrection = { priority = 3 } },
			{ "rolls", "autocorrection" }), { "autocorrection", "rolls" })
		helpers.assert_eq(reloads({ rolls = { sections = { a = { priority = 1 } } } }, {}), { "rolls" })
		helpers.assert_eq(reloads({}, { rolls = { sections = { a = { priority = 1 } } } }), { "rolls" })
		helpers.assert_eq(reloads({ rolls = { sections = { a = { priority = 1 } } } },
			{ rolls = { sections = { a = { priority = 1 }, b = {} } } }), {})
	end)

	helpers.it("leaves a switched-off group unloaded", function()
		World.run(function(world)
			world.keymap.add_group("rolls", {}, false)
			world.keymap.inventory = { rolls = { sections = {}, metadata = {} } }
			world.parsed = { rolls = { priority = 2 } }
			World.prepare(world)
			helpers.assert_eq(world.ports.runtime.apply({}, {}), true)
			helpers.assert_eq(world.keymap.count("disable_group"), 0)
		end)
	end)

	helpers.it("answers false when the reload is refused", function()
		World.run(function(world)
			world.keymap.add_group("rolls", {})
			world.keymap.inventory = { rolls = { sections = {}, metadata = {} } }
			world.parsed = { rolls = { priority = 2 } }
			World.prepare(world)
			world.keymap.refuse.disable_group = true
			helpers.assert_eq(world.ports.runtime.apply({}, {}), false)
		end)
	end)

	helpers.it("plans the registered groups by their override tables", function()
		World.run(function(world)
			local Extensions = require("hotstrings.engine.extensions")
			local pack = Extensions.category_key("pack", "one")
			world.keymap.inventory = { rolls = { sections = { "b", "a" }, metadata = {} },
				personal = { sections = {}, metadata = {} }, [pack] = { sections = {}, metadata = {} },
				["Bad Name"] = { sections = {}, metadata = {} } }
			World.prepare(world)
			local groups = {}
			for _, group in ipairs(world.request.groups) do groups[#groups + 1] = group end
			helpers.assert_eq(#groups, 3, "a name no override table can hold is left out")
			local by_id = {}
			for _, group in ipairs(groups) do by_id[group.id] = group end
			helpers.assert_eq(by_id.rolls.override, { "rolls" })
			helpers.assert_eq(by_id.rolls.sections, { "a", "b" })
			helpers.assert_eq({ by_id.rolls.bundled, by_id.personal.bundled, by_id[pack].bundled }, { true, false, false })
			helpers.assert_eq(by_id.personal.personal, true)
			helpers.assert_eq(by_id[pack].override, { "ext", "pack" })
			helpers.assert_true(groups[1].id < groups[2].id and groups[2].id < groups[3].id)
			helpers.assert_eq(world.request.mode, nil)
		end)
	end)
end)

helpers.describe("the hold on the override store", function()
	helpers.it("refuses to apply or revert while another owner holds it", function()
		World.run(function(world)
			world.refuse.acquire = true
			local committed, why = world.scope.apply("hotstrings", "clear")
			helpers.assert_eq({ committed, why }, { false, "hotstring overrides are held" })
			committed, why = world.scope.revert()
			helpers.assert_eq({ committed, why }, { false, "hotstring overrides are held" })
			helpers.assert_eq(world.released, 0)
		end)
	end)

	helpers.it("lets go after a settled apply or revert", function()
		World.run(function(world)
			helpers.assert_eq(world.scope.apply("hotstrings", "clear"), true)
			helpers.assert_eq(world.released, 1)
			helpers.assert_eq(world.scope.revert(), true)
			helpers.assert_eq(world.released, 2)
		end)
	end)

	helpers.it("keeps it while the transaction is unsettled, until the retry settles", function()
		World.run(function(world)
			world.pending, world.refuse.commit = true, true
			helpers.assert_eq(world.scope.apply("hotstrings", "clear"), false)
			helpers.assert_eq(world.released, 0)
			local answer, why = world.scope.revert()
			helpers.assert_eq({ answer, why }, { false, "the hotstrings scope is still held" })
			world.refuse.retry = true
			helpers.assert_eq(world.scope.retry_restore(), false)
			helpers.assert_eq(world.released, 0)
			world.refuse.retry = false
			helpers.assert_eq(world.scope.retry_restore(), true)
			helpers.assert_eq(world.released, 1)
			helpers.assert_eq(world.scope.retry_restore(), true)
			helpers.assert_eq(world.released, 1, "nothing left to let go")
		end)
	end)

	helpers.it("fails loudly when the store refuses to take it back", function()
		World.run(function(world)
			world.refuse.release = true
			helpers.assert_eq(pcall(world.scope.apply, "hotstrings", "clear"), false)
		end)
	end)
end)

helpers.describe("why a composed restore skips the hotstrings", function()
	helpers.it("answers nothing when it can serve, or while an inverse is retained", function()
		World.run(function(world)
			helpers.assert_eq(world.owner.unavailable(), nil)
			world.snapshot, world.pending = nil, true
			helpers.assert_eq(world.owner.unavailable(), nil)
		end)
	end)

	helpers.it("names an unread file, a refusal or a failure", function()
		World.run(function(world)
			world.snapshot = nil
			helpers.assert_eq(world.owner.unavailable(), "the hotstring override file was not read cleanly")
		end)
		World.run(function(world)
			world.refuse.prepare = true
			helpers.assert_eq(world.owner.unavailable(), "disk refused")
		end)
		World.run(function(world)
			world.store.delay_projection = function() error("no corpus", 0) end
			helpers.assert_eq(world.owner.unavailable(), "no corpus")
		end)
	end)
end)

helpers.describe("the owners the scope needs", function()
	helpers.it("refuses to start without one of them", function()
		local breaks = { function(o) o.keymap = nil end, function(o) o.state = nil end, function(o) o.config = nil end,
			function(o) o.keymap.list_groups = nil end, function(o) o.keymap.set_dictionary_settings = nil end,
			function(o) o.keymap.get_terminator_defs = nil end, function(o) o.keymap.get_base_delay = nil end,
			function(o) o.dynamic.set_trigger_char = nil end, function(o) o.keymap.DELAY_KEY_TO_CATEGORY = nil end,
			function(o) o.config.scope_snapshot = nil end, function(o) o.start_engine = nil end }
		for index, break_it in ipairs(breaks) do
			World.run(function(world)
				break_it(world.options)
				local ok, err = pcall(require("hotstrings.ui.menu.scope").new, world.options)
				helpers.assert_eq(ok, false, "owner " .. index)
				helpers.assert_true(tostring(err):find("hotstrings scope", 1, true) ~= nil, tostring(err))
			end)
		end
	end)
end)
