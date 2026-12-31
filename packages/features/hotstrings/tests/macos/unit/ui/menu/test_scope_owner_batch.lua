--- hotstrings/tests/macos/unit/ui/menu/test_scope_owner_batch.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope — Prepared Batch and Ownership
--- DESCRIPTION:
--- The catalogue paths the scope owns, the plan it asks for, the rows it
--- writes, and when it holds and releases the override store.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.scope")

local function raises(run, expected)
	local ok, err = pcall(run)
	helpers.assert_eq(ok, false, expected)
	helpers.assert_true(tostring(err):find(expected, 1, true) ~= nil, tostring(err))
end

local function inventory(world, groups)
	for _, name in ipairs(groups) do
		world.keymap.inventory[name] = { sections = { "b", "a" }, metadata = {} }
	end
end

helpers.describe("hotstrings scope: construction", function()
	helpers.it("says which ports it is missing and hands its own to the owner", function()
		World.run(function(world)
			raises(function() require("hotstrings.ui.menu.scope").new(nil) end, "hotstrings scope options are required")
			helpers.assert_eq({ world.ports.path, world.ports.scope, world.ports.demotion_feature },
				{ "config", "hotstrings", "hotstrings" })
		end)
	end)

	helpers.it("owns only the identities a canonical path can name, in order", function()
		World.run(function(world)
			for _, name in ipairs({ "zeta", "mutated", "alpha", "", ".hidden", "a.b" }) do
				world.keymap.add_group(name, { { name = "s" } })
			end
			local owned = world.config.owned_paths()
			local groups = {}
			for _, path in ipairs(owned) do
				local name = path:match("^hotstrings%.groups%.(.*)$")
				if name then groups[#groups + 1] = name end
			end
			helpers.assert_eq(groups, { "alpha", "mutated", "zeta" })
		end)
	end)
end)

helpers.describe("hotstrings scope: the plan", function()
	helpers.it("asks for the groups in order whatever order the engine lists them in", function()
		World.run(function(world)
			inventory(world, { "alpha", "beta", "mid", "zeta" })
			-- The engine's table is walked by pairs(); a descending walk is one a
			-- comparison that is not strict cannot sort.
			local listed = { "zeta", "mid", "beta", "alpha" }
			setmetatable(world.keymap.inventory, { __pairs = function(entries)
				local index = 0
				return function()
					index = index + 1
					local name = listed[index]
					if name then return name, entries[name] end
				end, entries, nil
			end })
			World.prepare(world)
			local ids = {}
			for _, group in ipairs(world.request.groups) do ids[#ids + 1] = group.id end
			helpers.assert_eq(ids, { "alpha", "beta", "mid", "zeta" })
		end)
	end)

	helpers.it("asks for every group in order with its inherited delays", function()
		World.run(function(world)
			inventory(world, { "zeta", "personal", "alpha", "mid" })
			World.prepare(world)
			local ids = {}
			for _, group in ipairs(world.request.groups) do ids[#ids + 1] = group.id end
			helpers.assert_eq(ids, { "alpha", "mid", "personal", "zeta" })
			helpers.assert_eq(world.request.groups[1].sections, { "a", "b" })
			helpers.assert_eq(world.request.inherited("alpha", "a"), 0.5)
			helpers.assert_eq(world.request.extra, { { override = { "dynamichotstrings" }, fields = { "delay" } } })
		end)
	end)

	helpers.it("asks both modes before a composed restore", function()
		World.run(function(world)
			local modes = {}
			local plan = package.loaded["hotstrings.engine.scope_overrides"].plan
			package.loaded["hotstrings.engine.scope_overrides"].plan = function(request)
				modes[#modes + 1] = request.mode
				return plan(request)
			end
			helpers.assert_eq(world.owner.unavailable(), nil)
			helpers.assert_eq(modes, { "clear", "recommended" })
		end)
	end)

	helpers.it("refuses a registry without a delay inventory", function()
		World.run(function(world)
			world.keymap.hotstring_delay_inventory = function() return nil end
			raises(function() World.prepare(world) end, "hotstring delay inventory is unavailable")
		end)
	end)

	helpers.it("reads back the candidate it prepared, delays as offsets of the base", function()
		World.run(function(world)
			local parsed_from = {}
			world.store.parse_override_content = function(content)
				parsed_from[#parsed_from + 1] = content
				return { rolls = { delay = 1 } }
			end
			world.store.effective_delay = function(target, base) return target.delay + base end
			local Manifest = require("menu.engine.manifest_reader")
			local base = Manifest.default_for(require("settings._generated.keys").KEY.HOTSTRINGS_EXPANSION_DELAY)
			world.changes = { { override = { "rolls" }, field = "delay", value = 1 + base } }
			world.candidate = "rows"
			World.prepare(world)
			world.candidate = nil
			World.prepare(world)
			helpers.assert_eq(parsed_from, { "rows", "" })
		end)
	end)
end)

helpers.describe("hotstrings scope: the prepared batch", function()
	local function written(world, path)
		for _, row in ipairs(world.batch.rows) do
			if (row.section .. "." .. row.key) == path then return row end
		end
		return nil
	end

	helpers.it("accepts a personal file identity and removes stored built-in delimiters", function()
		World.run(function(world)
			world.content = "[hotstrings.terminator_states]\nspace = false\nslash = true\n[hotstrings.delays]\nautocorrection = 1\nrolls = 1\n"
			world.config.owned_paths()
			World.prepare(world, { { section = "hotstrings.modules.personal-file:61", key = "s", value = false } })
			local row = written(world, "hotstrings.terminator_states.space")
			helpers.assert_eq(row ~= nil and row.delete, true)
			for _, path in ipairs({ "hotstrings.terminator_states.slash", "hotstrings.delays.autocorrection",
				"hotstrings.delays.rolls" }) do
				helpers.assert_eq(written(world, path) ~= nil, true, path)
			end
		end)
	end)

	helpers.it("says why a row or the stored file cannot be written", function()
		World.run(function(world)
			world.config.owned_paths()
			raises(function() World.prepare(world, { { section = "a b", key = "k" } }) end,
				"scope row has an invalid table path")
			world.content_status = "error"
			raises(function() World.prepare(world) end, "hotstring preferences are unreadable")
		end)
		World.run(function(world)
			world.refuse.prepare = true
			local answer, why = world.config.prepare_batch("config", {}, {})
			helpers.assert_eq(answer, false)
			helpers.assert_eq(why, "override file: disk refused")
		end)
	end)
end)

helpers.describe("hotstrings scope: who holds the override store", function()
	helpers.it("keeps it while a revert stays pending and releases it on the retry", function()
		World.run(function(world)
			world.pending = true
			world.scope.revert()
			helpers.assert_eq(world.released, 0)
			helpers.assert_eq(world.scope.retry_restore(), true)
			helpers.assert_eq(world.released, 1)
		end)
	end)

	helpers.it("raises when the store refuses its release", function()
		World.run(function(world)
			world.refuse.release = true
			raises(function() world.scope.apply("hotstrings", "clear") end, "hotstring override release refused")
		end)
	end)
end)
