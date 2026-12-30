--- _shared/tests/lua/settings_migration/migrate_ops/moves.lua

--- ==============================================================================
--- MODULE: Migration Move And Copy Op Vectors
--- DESCRIPTION:
--- The ops that rename, copy and move keys and sections.
--- ==============================================================================

--- The rename op.
local function rename_vectors(helpers, kit)
	local rewrites, keeps = kit.rewrites, kit.keeps

	helpers.describe("migration op: rename", function()
		helpers.it("renames in place, keeps the written token with its comment and appends after the section's last row", function()
			rewrites("[a]\nold = 1_000 # one\nother = 2\n\n[z]\nx = 1\n",
				{ { op = "rename", section = "a", key = "old", to_key = "new" } },
				"[a]\nother = 2\nnew = 1_000 # one\n\n[z]\nx = 1\n")
		end)

		helpers.it("moves to another section under the same or a new name", function()
			rewrites("[a]\nb = 'raw'\nkeep = 1\n\n[c]\nx = 1\n",
				{ { op = "rename", section = "a", key = "b", to_section = "c" } },
				"[a]\nkeep = 1\n\n[c]\nx = 1\nb = 'raw'\n")
			rewrites("[a]\nb = true\nkeep = 1\n",
				{ { op = "rename", section = "a", key = "b", to_section = "c.d", to_key = "e" } },
				"[a]\nkeep = 1\n\n[c.d]\ne = true\n")
		end)

		helpers.it("drops the section it empties", function()
			rewrites("[a]\nb = 1\n[z]\nx = 1\n", { { op = "rename", section = "a", key = "b", to_section = "c" } },
				"[z]\nx = 1\n\n[c]\nb = 1\n")
		end)

		helpers.it("drops the empty tables it names even when there is nothing to move", function()
			local ops = { { op = "rename", section = "a", key = "b", to_section = "c" },
				{ op = "delete", section = "z", key = "y" } }
			rewrites("[a]\n[c]\n[d]\n[z]\nx = 1\ny = 2\n", ops, "[d]\n[z]\nx = 1\n")
		end)

		helpers.it("lets an occupied destination win and says what it dropped", function()
			local ok, Logger = pcall(require, "core.logger.engine.logger")
			if not ok or type(Logger) ~= "table" then Logger = require("core.logger.engine.shim") end
			local original, lines = Logger.info, {}
			Logger.info = function(module, text, ...) lines[#lines + 1] = { module, string.format(text, ...) } end
			local called, detail = pcall(rewrites, "[a]\nold = 1\nnew = 2\n",
				{ { op = "rename", section = "a", key = "old", to_key = "new" } }, "[a]\nnew = 2\n")
			Logger.info = original
			if not called then error(detail, 0) end
			helpers.assert_eq(lines, { { "config_migrate", "[a] new already holds a value; the old [a] old is dropped." } })
		end)

		helpers.it("says it through the shared logger when the driver's logger module holds none", function()
			local replaced_line
			local replaced = { ["settings.engine.migration.migrate"] = false, ["core.logger.engine.logger"] = true,
				["core.logger.engine.shim"] = { info = function(_, text, ...) replaced_line = string.format(text, ...) end } }
			local kept = {}
			for name, value in pairs(replaced) do kept[name], package.loaded[name] = package.loaded[name], value or nil end
			local called, plan = pcall(function()
				return require("settings.engine.migration.migrate").plan_operations("[a]\nold = 1\nnew = 2\n",
					{ { op = "rename", section = "a", key = "old", to_key = "new" } })
			end)
			for name in pairs(replaced) do package.loaded[name] = kept[name] end
			helpers.assert_eq({ called, called and plan.candidate or plan, replaced_line },
				{ true, "[a]\nnew = 2\n", "[a] new already holds a value; the old [a] old is dropped." })
		end)

		helpers.it("ignores an absent key or section", function()
			keeps("[a]\nx = 1\n", { { op = "rename", section = "a", key = "b", to_key = "c" } })
			keeps("[a]\nx = 1\n", { { op = "rename", section = "b", key = "x", to_section = "a" } })
		end)
	end)
end

--- The copy_if_absent op.
local function copy_vectors(helpers, kit)
	local rewrites, keeps = kit.rewrites, kit.keeps

	helpers.describe("migration op: copy_if_absent", function()
		helpers.it("copies the written token and keeps the source", function()
			rewrites("[a]\nb = 0x1F\n", { { op = "copy_if_absent", section = "a", key = "b", to_key = "c" } },
				"[a]\nb = 0x1F\nc = 0x1F\n")
			rewrites("[a]\nb = 1\n\n[c]\nx = 1\n", { { op = "copy_if_absent", section = "a", key = "b", to_section = "c" } },
				"[a]\nb = 1\n\n[c]\nx = 1\nb = 1\n")
			rewrites("[a]\nb = 1\n", { { op = "copy_if_absent", section = "a", key = "b", to_section = "c.d", to_key = "e" } },
				"[a]\nb = 1\n\n[c.d]\ne = 1\n")
		end)

		helpers.it("never replaces a value, an ancestor value or a child table", function()
			local ops = { { op = "copy_if_absent", section = "s", key = "v", to_section = "x.y.z", to_key = "k" } }
			keeps("[s]\nv = 1\n[x.y.z]\nk = 2\n", ops)
			keeps("[s]\nv = 1\n[x.y]\nz = { q = 1 }\n", ops)
			keeps("[s]\nv = 1\n[x]\ny = { z = { q = 1 } }\n", ops)
			keeps("[s]\nv = 1\n[x.y.z.k]\nq = 1\n", ops)
			keeps("[s]\nv = 1\n[x.y.z.k.deeper]\nq = 1\n", ops)
			-- Neighbours that only share the start of a name are free.
			rewrites("[s]\nv = 1\n[x.y.z.k2]\nq = 1\n[x.y.z]\nk2b = 1\n", ops,
				"[s]\nv = 1\n[x.y.z.k2]\nq = 1\n[x.y.z]\nk2b = 1\nk = 1\n")
		end)

		helpers.it("ignores an absent source", function()
			keeps("[a]\nx = 1\n", { { op = "copy_if_absent", section = "a", key = "b", to_key = "c" } })
			keeps("[a]\nx = 1\n", { { op = "copy_if_absent", section = "b", key = "x", to_section = "c" } })
		end)
	end)
end

--- The rename_prefix op.
local function prefix_vectors(helpers, kit)
	local Engine = require("settings.engine.migration.migrate")
	local rewrites, keeps, registry_of, raised = kit.rewrites, kit.keeps, kit.registry_of, kit.raised

	helpers.describe("migration op: rename_prefix", function()
		local ops = { { op = "rename_prefix", section = "a", prefix = "old_", to_prefix = "new_" } }
		helpers.it("renames every key that starts with the prefix and keeps the remainder", function()
			rewrites("[a]\nold_b = 1\nx_old_c = 2\nold_a = 0x3\nold_ = 4\n[b]\nold_b = 5\n", ops,
				"[a]\nx_old_c = 2\nnew_ = 4\nnew_a = 0x3\nnew_b = 1\n[b]\nold_b = 5\n")
			keeps("[a]\nx = 1\n", ops)
			keeps("[b]\nold_b = 1\n", ops)
		end)

		helpers.it("refuses the whole rename when one key would land on an occupied place", function()
			for _, taken in ipairs({ "new_b = 2\n", "[a.new_b]\nx = 1\n" }) do
				local source = "[a]\nold_a = 1\nold_b = 1\n" .. taken
				local plan = Engine.plan_operations(source, ops)
				helpers.assert_eq(plan, { outcome = "invalid",
					detail = "Prefix rename refused: [a] old_b would land on the occupied new_b" })
				local detail, left = raised(source, ops)
				helpers.assert_eq(detail, "Prefix rename refused: [a] old_b would land on the occupied new_b")
				helpers.assert_eq(left, Engine.plain(Engine.model_from_source(source)))
				local whole = Engine.plan(source, registry_of(ops), "hs")
				helpers.assert_eq(whole, { outcome = "invalid", version = 1,
					detail = "Prefix rename refused: [a] old_b would land on the occupied new_b" })
			end
		end)
	end)
end

--- The move_section and merge_into ops.
local function section_vectors(helpers, kit)
	local rewrites, keeps = kit.rewrites, kit.keeps

	helpers.describe("migration op: move_section and merge_into", function()
		helpers.it("moves a section with everything below it, and no neighbour", function()
			rewrites("[a]\nx = 1\ny = 2\n[a.b.c]\nz = 3\n[ab]\nw = 4\n", { { op = "move_section", section = "a", to_section = "m.n" } },
				"[ab]\nw = 4\n\n[m.n]\nx = 1\ny = 2\n\n[m.n.b.c]\nz = 3\n")
		end)

		helpers.it("lets the destination's own values win", function()
			rewrites("[a]\nx = 1\ny = 2\n[m]\nx = 9\n", { { op = "move_section", section = "a", to_section = "m" } },
				"[m]\nx = 9\ny = 2\n")
			rewrites("[a]\nx = 1\ny = 2\n[m]\nx = 9\n", { { op = "merge_into", section = "a", to_section = "m" } },
				"[m]\nx = 9\ny = 2\n")
		end)

		helpers.it("merges one section and leaves its children in place", function()
			rewrites("[a]\nx = 1\n[a.b]\nz = 3\n", { { op = "merge_into", section = "a", to_section = "m" } },
				"[a.b]\nz = 3\n\n[m]\nx = 1\n")
		end)

		helpers.it("drops the empty tables it names", function()
			for _, kind in ipairs({ "move_section", "merge_into" }) do
				rewrites("[a]\n[m]\n[z]\nx = 1\ny = 2\n", { { op = kind, section = "a", to_section = "m" },
					{ op = "delete", section = "z", key = "y" } }, "[z]\nx = 1\n")
				keeps("[z]\nx = 1\n", { { op = kind, section = "a", to_section = "m" } })
			end
		end)
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local kit = require("tests.lua.settings_migration.migrate_ops.kit")(helpers)
	rename_vectors(helpers, kit)
	copy_vectors(helpers, kit)
	prefix_vectors(helpers, kit)
	section_vectors(helpers, kit)
end
