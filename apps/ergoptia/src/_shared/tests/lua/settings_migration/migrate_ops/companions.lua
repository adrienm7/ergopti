--- _shared/tests/lua/settings_migration/migrate_ops/companions.lua

--- ==============================================================================
--- MODULE: Migration Companion And Variant Op Vectors
--- DESCRIPTION:
--- The ops that read a companion file or move the Ergopti variant switch.
--- ==============================================================================

--- The import_companion op.
local function companion_vectors(helpers, kit)
	local Engine = require("settings.engine.migration.migrate")
	local registry_of, applied, raised = kit.registry_of, kit.applied, kit.raised

	helpers.describe("migration op: import_companion", function()
		local whole = { op = "import_companion", file = "other.toml", section = "s", to_section = "a" }
		local one = { op = "import_companion", file = "other.toml", section = "s", key = "k", to_section = "a" }
		local function handing(companion) return { companions = { ["other.toml"] = companion } } end
		local COMPANION = "[s]\nk = [1]\nn = 2\n[s.t]\nm = 3\n[sx]\nk = 9\n"
		local TREE = "[s.h]\nk = 1\n[s.c]\nk = 1\n[s.f]\nk = 1\n[s.a]\nk = 1\n[s.g]\nk = 1\n[s.b]\nk = 1\n[s.e]\nk = 1\n[s.d]\nk = 1\n"

		helpers.it("copies one key or a whole section where the file holds none", function()
			local context = handing({ status = "ok", content = COMPANION })
			helpers.assert_eq(applied("[z]\nx = 1\n", { one }, context), { a = { k = { 1 } }, z = { x = 1 } })
			helpers.assert_eq(applied("[a]\nn = 0\n", { whole }, context), { a = { k = { 1 }, n = 0 }, ["a.t"] = { m = 3 } })
			helpers.assert_eq(applied("[a]\nk = 0\n", { one }, context), { a = { k = 0 } })
			for _, content in ipairs({ "[s]\nn = 2\n", "[z]\nk = 2\n" }) do
				helpers.assert_eq(applied("", { one }, handing({ status = "ok", content = content })), {})
			end
			helpers.assert_eq(applied("[a]\nk = 0\n", { whole }, handing({ status = "absent" })), { a = { k = 0 } })
		end)

		helpers.it("raises when the companion was not handed or cannot be used", function()
			local function ends_with(detail, text)
				helpers.assert_eq(tostring(detail):sub(-#text), text)
			end
			local missing = "config_migrate: the migration needs the companion other.toml, which the driver did not hand"
			for _, context in ipairs({ false, "text", {}, { companions = "text" }, { companions = {} }, handing("text") }) do
				ends_with(raised("[a]\nk = 0\n", { one }, context), missing)
			end
			ends_with(raised("", { one }), missing)
			for _, companion in ipairs({ { status = "error", content = "" }, { status = "ok" }, { content = "" } }) do
				ends_with(raised("", { one }, handing(companion)), "config_migrate: the companion other.toml could not be read")
			end
			ends_with(raised("", { one }, handing({ status = "ok", content = "[s\n" })),
				"config_migrate: the companion other.toml is unusable: the file is not valid TOML")
			-- The place it names is the engine's, not the driver's call.
			for _, companion in ipairs({ false, { status = "error" }, { status = "ok", content = "[s\n" } }) do
				local ok, detail = pcall(Engine.companion_leaves, registry_of({ one }), "hs", 1, handing(companion or nil))
				helpers.assert_eq(ok, false)
				helpers.assert_true(detail:match("migrate%.lua:%d+: config_migrate: ") ~= nil, detail)
			end
		end)

		helpers.it("lists the leaves the steps of one driver took from each companion", function()
			local registry = assert(Engine.validate_registry({ registry = { current_version = 4, unstamped_version = 1 }, steps = {
				v1_to_v2 = { from = 1, to = 2, drivers = { "hs" }, reason = "Contract.",
					ops = { { op = "import_companion", file = "old.toml", section = "s", to_section = "a" } } },
				v2_to_v3 = { from = 2, to = 3, drivers = { "hs" }, reason = "Contract.",
					ops = { one, { op = "delete", section = "z" }, whole, { op = "import_companion", file = "third.toml",
						section = "s", key = "k", to_section = "a" } } },
				v3_to_v4 = { from = 3, to = 4, drivers = { "linux" }, reason = "Contract.",
					ops = { { op = "import_companion", file = "old.toml", section = "s", to_section = "a" } } },
			} }))
			local context = { companions = { ["other.toml"] = { status = "ok", content = COMPANION },
				["third.toml"] = { status = "absent" } } }
			helpers.assert_eq(Engine.companion_leaves(registry, "hs", 2, context), {
				["other.toml"] = { { section = "s", key = "k" }, { section = "s", key = "k" }, { section = "s", key = "n" },
					{ section = "s.t", key = "m" } },
				["third.toml"] = {},
			})
			helpers.assert_eq(Engine.companion_leaves(registry, "linux", 2, { companions = { ["old.toml"] = { status = "absent" } } }),
				{ ["old.toml"] = {} })
			helpers.assert_eq(Engine.companion_leaves(registry, "hs", 3, {}), {})
			local sections = {}
			for _, leaf in ipairs(Engine.companion_leaves(registry_of({ whole }), "hs", 1,
				handing({ status = "ok", content = TREE }))["other.toml"]) do sections[#sections + 1] = leaf.section end
			helpers.assert_eq(sections, { "s.a", "s.b", "s.c", "s.d", "s.e", "s.f", "s.g", "s.h" })
		end)
	end)
end

--- The move_ergopti_variant op.
local function variant_vectors(helpers, kit)
	local Engine = require("settings.engine.migration.migrate")
	local rewrites, keeps, registry_of = kit.rewrites, kit.keeps, kit.registry_of

	helpers.describe("migration op: move_ergopti_variant", function()
		local function op(section)
			return { op = "move_ergopti_variant", section = section or "l", key = "plus", to_key = "variant", base_key = "base",
				alt_gr_key = "alt", source_key = "source", false_variant = "plain", true_variant = "plus", neutral_variant = "none" }
		end
		local PREFIX = "Ergopti variant migration refused: "
		local function refuses(source, reason, section)
			helpers.assert_eq(Engine.plan_operations(source, { op(section) }), { outcome = "invalid", detail = PREFIX .. reason })
			local plan = Engine.plan(source, registry_of({ op(section) }), "hs")
			helpers.assert_eq(plan, { outcome = "invalid", version = 1, detail = PREFIX .. reason })
		end

		helpers.it("turns the switch into the variant it chose", function()
			rewrites("[l]\nplus = true\nbase = false\nalt = true\nsource = \"fr_azerty2\"\n", { op() },
				"[l]\nbase = false\nalt = true\nsource = \"fr_azerty2\"\nvariant = \"plus\"\n")
			rewrites("[l]\nplus = false\nsource = \"\"\n", { op() }, "[l]\nsource = \"\"\nvariant = \"plain\"\n")
			rewrites("[l]\nplus = true\nvariant = \"plus\"\n", { op() }, "[l]\nvariant = \"plus\"\n")
			rewrites("[p.l]\nplus = true\n", { op("p.l") }, "[p.l]\nvariant = \"plus\"\n")
		end)

		helpers.it("leaves a file without the switch alone", function()
			for _, source in ipairs({ "", "[z]\nx = 1\n", "[l]\nbase = true\n", "[l]\nvariant = \"none\"\n",
				"[l]\nvariant = \"plain\"\n", "[l]\nsource = \"a\"\n" }) do keeps(source, { op() }) end
		end)

		helpers.it("refuses a participant of the wrong type or an unknown choice", function()
			refuses("[l]\nplus = 1\n", "the historical variant is not an exact TOML boolean")
			refuses("[l]\nbase = 1\n", "an independent layer gate is not an exact TOML boolean")
			refuses("[l]\nalt = \"true\"\n", "an independent layer gate is not an exact TOML boolean")
			for _, value in ipairs({ "1", "\"Fr\"", "\"9a\"", "\"a-b\"", "\"a b\"" }) do
				refuses("[l]\nsource = " .. value .. "\n", "the registry source intent is malformed")
			end
			for _, value in ipairs({ "1", "\"other\"" }) do
				refuses("[l]\nvariant = " .. value .. "\n", "the new variant is not a recognized exact choice")
			end
			for _, value in ipairs({ "\"plain\"", "\"none\"" }) do
				refuses("[l]\nplus = true\nvariant = " .. value .. "\n", "recognized old and new variants conflict")
			end
			refuses("[l]\nplus = false\nvariant = \"plus\"\n", "recognized old and new variants conflict")
		end)

		helpers.it("refuses a participant the text holds in another shape", function()
			refuses("l = 5\n", "joint source has an occupied ancestor")
			refuses("[p]\nl = \"x\"\n", "joint source has an occupied ancestor", "p.l")
			refuses("l = { plus = true }\n", "joint source ownership disagrees")
			refuses("[l]\n\"plus\" = true\n", "joint source ownership disagrees")
			refuses("[l.variant]\nx = 1\n", "joint source ownership disagrees")
			refuses("[l]\nplus = nan\n", "joint source types disagree")
			refuses("[p]\nl = { other = 1 }\n", "joint source is not an addressable physical leaf", "p.l")
			refuses("[[l]]\nplus = true\n", "joint source is not an addressable physical leaf")
			refuses("[[l]]\n", "joint source has an opaque table namespace")
			refuses("[[p]]\n", "joint source has an opaque table namespace", "p.l")
			-- A quoted entry of the section may hold a participant's name.
			local quoted = Engine.plan_operations("[l]\n\"quoted\" = 1\n", { op() })
			helpers.assert_eq(quoted.outcome, "invalid")
			helpers.assert_eq(quoted.detail:sub(1, #PREFIX), PREFIX)
			-- Neither a neighbour nor a table below is the section itself.
			rewrites("[[lx]]\n[l]\nplus = true\n[[l.below]]\n", { op() }, "[[lx]]\n[l]\nvariant = \"plus\"\n[[l.below]]\n")
		end)

		helpers.it("refuses a namespace below a participant before it consumes the switch", function()
			for _, field in ipairs({ "plus", "variant", "base", "alt", "source" }) do
				local model = { sections = { l = { other = { value = 1 } }, ["l." .. field] = { x = { value = 1 } } } }
				local ok, detail = pcall(Engine.apply_steps, model, registry_of({ op() }), "hs", 1)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(detail, PREFIX .. "an intent participant has an occupied namespace")
				helpers.assert_eq(Engine.plain(model), { l = { other = 1 }, ["l." .. field] = { x = 1 } })
			end
		end)
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local kit = require("tests.lua.settings_migration.migrate_ops.kit")(helpers)
	companion_vectors(helpers, kit)
	variant_vectors(helpers, kit)
end
