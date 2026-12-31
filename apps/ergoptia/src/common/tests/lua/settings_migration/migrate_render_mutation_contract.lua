--- common/tests/lua/settings_migration/migrate_render_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Plan And Rendering Contract
--- DESCRIPTION:
--- The bytes a migration writes: only changed records move, the version stamp
--- comes first, line endings and the byte-order mark survive, and a file that
--- would not read back as migrated is refused.
--- ==============================================================================

local Engine = require("settings.engine.migration.migrate")
local TomlCodec = require("core.text.engine.toml_codec")
local BOM = "\239\187\191"

--- A registry of one contract step holding ops.
local function registry_of(ops, versions)
	versions = versions or { current_version = 2, unstamped_version = 1 }
	local from = versions.current_version - 1
	return assert(Engine.validate_registry({ registry = versions, steps = {
		["v" .. from .. "_to_v" .. (from + 1)] = { from = from, to = from + 1, drivers = { "hs" }, reason = "Contract.", ops = ops } } }))
end

--- The byte assertions of one suite.
--- @param helpers table Driver test API.
--- @return function migrates
--- @return function rewrites
local function asserters(helpers)
	local function migrates(source, ops, expected)
		local plan = Engine.plan(source, registry_of(ops), "hs")
		helpers.assert_eq(plan.detail, nil)
		helpers.assert_eq(plan.outcome, "migrated")
		helpers.assert_eq(plan.candidate, expected)
		helpers.assert_eq(plan.version, 1)
		helpers.assert_eq(Engine.plain(plan.model), Engine.plain(assert(Engine.model_from_source(expected))))
	end

	--- The bytes record operations give, without a stamp.
	local function rewrites(source, ops, expected)
		local plan = Engine.plan_operations(source, ops)
		helpers.assert_eq(plan.detail, nil)
		helpers.assert_eq(plan.candidate, expected)
		helpers.assert_eq(plan.outcome, "migrated")
	end
	return migrates, rewrites
end

--- Where the version stamp goes.
local function stamp_vectors(helpers)
	local migrates = asserters(helpers)
	helpers.it("opens the file before its first table that remains", function()
		migrates("# top\n[a]\nb = 1\n", {}, "# top\n[_meta]\nschema_version = 2\n\n[a]\nb = 1\n")
		migrates("# top\n[a]\nb = 1\n# mid\n[z]\nx = 1\n", { { op = "delete", section = "a" } },
			"# top\n# mid\n[_meta]\nschema_version = 2\n\n[z]\nx = 1\n")
		migrates("root = 1\n[[list]]\nx = 1\n[a]\nb = 1\n", {},
			"root = 1\n[_meta]\nschema_version = 2\n\n[[list]]\nx = 1\n[a]\nb = 1\n")
	end)

	helpers.it("ends a file that has no table left", function()
		migrates("", {}, "[_meta]\nschema_version = 2\n")
		migrates("root = 1\n", {}, "root = 1\n\n[_meta]\nschema_version = 2\n")
		migrates("# top\n[a]\nb = 1\n", { { op = "delete", section = "a" } }, "# top\n\n[_meta]\nschema_version = 2\n")
	end)

	helpers.it("keeps the comment of the version alone: another changed value takes its own away", function()
		local one = { { op = "map_value", section = "a", key = "b", map = { { from = 1, to = 2 } } },
			{ op = "map_value", section = "a", key = "schema_version", map = { { from = 1, to = 2 } } },
			{ op = "map_value", section = "_meta", key = "kept", map = { { from = 1, to = 2 } } } }
		migrates("[_meta]\nschema_version = 1 # the version\nkept = 1 # one\n[a]\nb = 1 # one\nschema_version = 1 # one\n", one,
			"[_meta]\nschema_version = 2 # the version\nkept = 2\n[a]\nb = 2\nschema_version = 2\n")
	end)

	helpers.it("replaces the version in place, or joins a table that has none", function()
		migrates("[a]\nb = 1\n[_meta]\n\tschema_version = 1  # the version\nkept = 1\n", {},
			"[a]\nb = 1\n[_meta]\n\tschema_version = 2  # the version\nkept = 1\n")
		migrates("[_meta]\nkept = 1\n\n[a]\nb = 1\n", {}, "[_meta]\nkept = 1\nschema_version = 2\n\n[a]\nb = 1\n")
		migrates("[_meta]\n[a]\nb = 1\n", {}, "[_meta]\nschema_version = 2\n[a]\nb = 1\n")
	end)
end


--- The bytes each changed record gives.
local function record_vectors(helpers)
	local migrates = asserters(helpers)
	local _, rewrites = asserters(helpers)
	local function set(section, key, value) return { op = "set_if_absent", section = section, key = key, value = value } end
	local function map(section, key, from, to)
		return { op = "map_value", section = section, key = key, map = { { from = from, to = to } } }
	end

	helpers.it("adds new keys in order after the last line of their section", function()
		rewrites("[a]\nlist = [\n\t1,\n\t2,\n]\n\n[b]\n# empty\n[c]\nx = 1\n",
			{ set("a", "z", 1), set("a", "k", "v"), set("b", "n", true), set("e", "q", 1), set("d", "p", 1) },
			"[a]\nlist = [\n\t1,\n\t2,\n]\nk = \"v\"\nz = 1\n\n[b]\nn = true\n# empty\n[c]\nx = 1\n\n[d]\np = 1\n\n[e]\nq = 1\n")
	end)

	helpers.it("replaces a record written on several lines by one line", function()
		rewrites("[a]\n  text = \"\"\"\nold\"\"\"\nb = 1\n", { map("a", "text", "old", "new") }, "[a]\n  text = \"new\"\nb = 1\n")
		rewrites("[a]\nb = [\n\t1,\n]\nc = 1\n", { { op = "rename", section = "a", key = "b", to_key = "d" } },
			"[a]\nc = 1\nd = [1]\n")
	end)

	helpers.it("keeps a file without a final line break as it ends", function()
		rewrites("[a]\nb = 1\nc = 2", { { op = "delete", section = "a", key = "b" } }, "[a]\nc = 2")
		rewrites("[a]\nb = 1", { map("a", "b", 1, 2) }, "[a]\nb = 2")
		rewrites("[a]\nb = 1", { set("a", "c", 2) }, "[a]\nb = 1\nc = 2\n")
		rewrites("[a]\nb = 1", { set("c", "d", 2) }, "[a]\nb = 1\n\n[c]\nd = 2\n")
		rewrites("[a]", { set("a", "c", 2) }, "[a]\nc = 2\n")
	end)

	helpers.it("writes new lines with the file's own line break", function()
		rewrites("[a]\r\nb = 1\r\nc = 2", { set("a", "d", 3), set("e", "f", 4) },
			"[a]\r\nb = 1\r\nc = 2\r\nd = 3\r\n\r\n[e]\r\nf = 4\r\n")
		migrates("[a]\r\nb = 1\r\n", {}, "[_meta]\r\nschema_version = 2\r\n\r\n[a]\r\nb = 1\r\n")
		rewrites("[a]\nb = 1\r\n", { set("a", "c", 2) }, "[a]\nb = 1\r\nc = 2\n")
		rewrites("[a]\r\nb = 1\r\nc = 2\n", { { op = "delete", section = "a", key = "b" } }, "[a]\r\nc = 2\n")
	end)

	helpers.it("keeps the byte-order mark first and once", function()
		migrates(BOM .. "[a]\nb = 1\n", {}, BOM .. "[_meta]\nschema_version = 2\n\n[a]\nb = 1\n")
		rewrites(BOM .. "[a]\nb = 1\n[c]\nx = 1\n", { { op = "delete", section = "a" } }, BOM .. "[c]\nx = 1\n")
		rewrites(BOM .. "[a]\nb = 1\n", { map("a", "b", 1, 2) }, BOM .. "[a]\nb = 2\n")
		migrates(BOM .. "[a]\n", {}, BOM .. "[_meta]\nschema_version = 2\n\n[a]\n")
		-- The same bytes inside a value are text.
		rewrites(BOM .. "[a]\nb = 1\nc = \"\"\"\n" .. BOM .. "x\"\"\"\n", { map("a", "b", 1, 2) },
			BOM .. "[a]\nb = 2\nc = \"\"\"\n" .. BOM .. "x\"\"\"\n")
	end)

	helpers.it("refuses to drop a table holding what the text cannot address", function()
		local refusal = "section [a] holds entries the migration cannot rewrite"
		local ops = { { op = "delete", section = "a", key = "b" } }
		local source = "[a]\nb = 1\n\"quoted\" = 2\n"
		helpers.assert_eq(Engine.plan_operations(source, ops), { outcome = "failed", detail = refusal })
		local move = { { op = "move_section", section = "a", to_section = "m" } }
		helpers.assert_eq(Engine.plan(source, registry_of(move), "hs"), { outcome = "failed", version = 1, detail = refusal })
		rewrites("[\"x y\"]\nq = 1\n[a]\nb = 1\n", ops, "[\"x y\"]\nq = 1\n")
		-- The same entry elsewhere, or a table that keeps a key, does not matter.
		rewrites("[a]\nb = 1\n[c]\n\"quoted\" = 2\n", ops, "[c]\n\"quoted\" = 2\n")
		rewrites("[a]\nb = 1\nk = 3\n\"quoted\" = 2\n", ops, "[a]\nk = 3\n\"quoted\" = 2\n")
	end)
end


--- Versions, respellings and variants.
local function outcome_versions(helpers)
	local migrates = asserters(helpers)
	helpers.it("names the version and stops when there is nothing to migrate", function()
		local registry = registry_of({}, { current_version = 4, unstamped_version = 1, oldest_version = 3 })
		local function plan(stamp) return Engine.plan("[_meta]\nschema_version = " .. stamp .. "\n", registry, "hs") end
		helpers.assert_eq(plan("5"), { outcome = "newer", version = 5 })
		helpers.assert_eq(plan("4"), { outcome = "current", version = 4 })
		helpers.assert_eq(plan("2"), { outcome = "unsupported", version = 2 })
		helpers.assert_eq(plan("3").outcome, "migrated")
		helpers.assert_eq(plan("0"), { outcome = "invalid", version = 0 })
		helpers.assert_eq(plan("\"4\""), { outcome = "invalid", version = "4" })
		helpers.assert_eq(Engine.plan("[a]\nb = 1\n", registry, "hs"), { outcome = "current", version = 4 })
		helpers.assert_eq(Engine.plan("[_meta]\nkept = 1\n", registry, "hs"), { outcome = "current", version = 4 })
		helpers.assert_eq(Engine.plan("[a\n", registry, "hs"), { outcome = "failed", detail = "the file is not valid TOML" })
	end)

	helpers.it("gives a hand-edited spelling its plain headers first", function()
		migrates("[a]\nb.old = 1\nk = 2\n", { { op = "rename", section = "a.b", key = "old", to_key = "new" } },
			"[_meta]\nschema_version = 2\n\n[a]\nk = 2\n\n[a.b]\nnew = 1\n")
		local plan = Engine.plan("[[list]]\nx = 1\n[\"list\".sub]\ny = 1\n",
			registry_of({ { op = "delete", section = "list.sub", key = "y" } }), "hs")
		helpers.assert_eq(plan, { outcome = "failed", version = 1,
			detail = "the hand-edited table [list.sub] cannot be respelled" })
	end)

	helpers.it("checks a variant only in the steps this driver still runs", function()
		local variant = { op = "move_ergopti_variant", section = "l", key = "plus", to_key = "variant", base_key = "base",
			alt_gr_key = "alt", source_key = "source", false_variant = "plain", true_variant = "plus" }
		local registry = assert(Engine.validate_registry({ registry = { current_version = 3, unstamped_version = 1 }, steps = {
			v1_to_v2 = { from = 1, to = 2, drivers = { "hs" }, reason = "Contract.", ops = { variant } },
			v2_to_v3 = { from = 2, to = 3, drivers = { "linux" }, reason = "Contract.", ops = { variant } } } }))
		local source = "l = { plus = true }\n"
		helpers.assert_eq(Engine.plan(source, registry, "hs").outcome, "invalid")
		helpers.assert_eq(Engine.plan(source, registry, "linux").outcome, "invalid")
		helpers.assert_eq(Engine.plan(source, registry, "ahk").outcome, "migrated")
		local stamped = source .. "[_meta]\nschema_version = 2\n"
		helpers.assert_eq(Engine.plan(stamped, registry, "hs").outcome, "migrated")
		helpers.assert_eq(Engine.plan(stamped, registry, "linux").outcome, "invalid")
	end)
end


--- Refusals against engine faults.
local function outcome_faults(helpers)
	helpers.it("raises what is no refusal, naming the place once", function()
		local import = { op = "import_companion", file = "other.toml", section = "s", to_section = "a" }
		local ok, detail = pcall(Engine.plan, "", registry_of({ import }), "hs")
		helpers.assert_eq(ok, false)
		local reason, places = detail:gsub("^.-migrate%.lua:%d+: ", "")
		helpers.assert_eq(places, 1)
		helpers.assert_eq(reason, "config_migrate: the migration needs the companion other.toml, which the driver did not hand")
	end)

	helpers.it("raises an engine fault as it is, never as a refusal", function()
		local TableUtil = require("core.text.engine.table_util")
		local rename = { op = "rename_prefix", section = "a", prefix = "old_", to_prefix = "new_" }
		local variant = { op = "move_ergopti_variant", section = "a", key = "plus", to_key = "variant", base_key = "base",
			alt_gr_key = "alt", source_key = "source", false_variant = "plain", true_variant = "plus" }
		local sorted, decode, reads = TableUtil.sorted_keys, TomlCodec.decode, 0
		TableUtil.sorted_keys = function() error("fault", 0) end
		local ok, detail = pcall(Engine.plan_operations, "[a]\nold_b = 1\n", { rename })
		TableUtil.sorted_keys = sorted
		helpers.assert_eq({ ok, detail }, { false, "fault" })
		TomlCodec.decode = function(source)
			reads = reads + 1
			if reads > 1 then error("fault", 0) end
			return decode(source)
		end
		ok, detail = pcall(Engine.plan_operations, "[a]\nplus = true\n", { variant })
		TomlCodec.decode = decode
		helpers.assert_eq({ ok, detail }, { false, "fault" })
	end)

	helpers.it("refuses a file that would not read back as migrated", function()
		local original = TomlCodec.encode_value
		for _, wrong in ipairs({ "\"other\"", "[" }) do
			TomlCodec.encode_value = function() return wrong end
			local ok, plan, records = pcall(function()
				local ops = { { op = "set_if_absent", section = "a", key = "b", value = "meant" } }
				return Engine.plan("[_meta]\nschema_version = 1\n", registry_of(ops), "hs"), Engine.plan_operations("[c]\nx = 1\n", ops)
			end)
			TomlCodec.encode_value = original
			helpers.assert_eq(ok, true)
			helpers.assert_eq(plan, { outcome = "failed", version = 1,
				detail = "the rewritten file would not read back as the migrated configuration" })
			helpers.assert_eq(records, { outcome = "failed",
				detail = "independent record operations do not read back as their candidate model" })
		end
	end)
end


--- Inputs that only a guard keeps from raising or from being migrated wrongly.
local function guard_vectors(helpers)
	helpers.it("migrates a file whose lines end with a lone carriage return", function()
		-- The decoder reads such a line as the line scanner does.
		local plan = Engine.plan("[s]\rx = 1\n", registry_of({}), "hs")
		helpers.assert_eq(plan.outcome, "migrated")
		helpers.assert_eq(plan.model.sections.s.x.value, 1)
	end)

	helpers.it("refuses a variant whose namespace an earlier op of the step filled", function()
		local rename = { op = "rename", section = "y", key = "v", to_section = "x", to_key = "l" }
		local variant = { op = "move_ergopti_variant", section = "x.l", key = "plus", to_key = "variant",
			base_key = "base", alt_gr_key = "alt", source_key = "source", false_variant = "plain", true_variant = "plus" }
		local plan = Engine.plan("[x]\nk = 1\n[x.l]\nplus = true\n[y]\nv = 1\n", registry_of({ rename, variant }), "hs")
		helpers.assert_eq(plan, { outcome = "invalid", version = 1,
			detail = "Ergopti variant migration refused: an intent participant has an occupied namespace" })
	end)

	helpers.it("leaves a chord that exists only as a deeper table", function()
		local chord = { op = "move_chord_action", section = "s", key = "k", to_section = "t", action = "open",
			conditional_key = "cmd_k", disabled_action = "none", platform = "macos" }
		local source = "[s.k.sub]\nx = 1\n"
		local plan = Engine.plan(source, registry_of({ chord }), "hs")
		helpers.assert_eq(plan.detail, nil)
		helpers.assert_eq(plan.candidate, "[_meta]\nschema_version = 2\n\n" .. source)
	end)

	helpers.it("fails a respelling that gives no readable file", function()
		local Respell = require("settings.engine.migration.respell")
		local respell = Respell.respell
		Respell.respell = function() return "[a\n" end
		local ok, plan = pcall(Engine.plan, "[a]\nb = 1\n", registry_of({}), "hs")
		Respell.respell = respell
		helpers.assert_eq(ok, true)
		helpers.assert_eq(plan, { outcome = "failed", version = 1, detail = "the file is not valid TOML" })
	end)

	helpers.it("lets go of a validated registry its caller dropped", function()
		local held = setmetatable({ registry_of({}) }, { __mode = "v" })
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(held[1])
	end)
end


--- What the model holds and why there is none.
local function model_vectors(helpers)
	helpers.it("keeps values by section and key, and names the tables it cannot address", function()
		local model, scan = Engine.model_from_source(
			"root = 1\n[a]\nb = 1\nc = [2]\n[a.d]\n[[e.f]]\nx = 1\n[g]\n\"quoted\" = 1\nh = { i = 1 }\n[[\"j\"]]\n[[k]]\n")
		local values = {}
		for section, entries in pairs(model.sections) do
			values[section] = {}
			for key, entry in pairs(entries) do values[section][key] = entry.value end
		end
		helpers.assert_eq(values, { a = { b = 1, c = { 2 } }, ["a.d"] = {}, g = { h = { i = 1 } } })
		helpers.assert_eq(model.opaque_sections, { ["e.f"] = true, g = true, k = true })
		helpers.assert_eq(#scan.records, 6)
		helpers.assert_eq(Engine.plain(model), { a = { b = 1, c = { 2 } }, g = { h = { i = 1 } } })
	end)

	helpers.it("says why there is no model", function()
		for source, reason in pairs({ [5] = "no source", ["[a\n"] = "the file is not valid TOML" }) do
			local model, detail = Engine.model_from_source(source)
			helpers.assert_nil(model)
			helpers.assert_eq(detail, reason)
		end
		local Scanner = require("settings.engine.migration.unused_keys")
		local scan_records = Scanner.scan_records
		Scanner.scan_records = function() return nil, "unterminated TOML assignment" end
		local ok, model, detail = pcall(Engine.model_from_source, "[a]\nb = 1\n")
		Scanner.scan_records = scan_records
		helpers.assert_eq(ok, true)
		helpers.assert_nil(model)
		helpers.assert_eq(detail, "unterminated TOML assignment")
	end)
end


--- The name of the backup.
local function backup_vectors(helpers)
	helpers.it("stands beside the file under the version the migration reaches", function()
		for _, case in ipairs({
			{ "/x/config.toml", 3, "/x/config.pre-v3-S.toml" }, { "config.toml", 3, "config.pre-v3-S.toml" },
			{ "/x.d/config", 3, "/x.d/config.pre-v3-S" }, { "/x/a.b.toml", 12, "/x/a.b.pre-v12-S.toml" },
			{ "/x/.toml", 3, "/x/.toml.pre-v3-S" }, { "/x/config.toml", 1.5, "/x/config.pre-v1.5-S.toml" },
			{ "/x/config.toml", "next", "/x/config.pre-vnext-S.toml" }, { "/x/config.toml", 6 / 2, "/x/config.pre-v3-S.toml" },
			{ "/x/", 3, "/x/.pre-v3-S" }, { "/x.d/", 3, "/x.d/.pre-v3-S" },
		}) do
			helpers.assert_eq(Engine.backup_path(case[1], case[2], "S"), case[3])
		end
	end)
end


--- The message of a refused file.
local function notice_vectors(helpers)
	helpers.it("names one for a newer file and one for a file too old", function()
		local key = Engine.read_only_notice_key
		helpers.assert_eq(key({ read_only = true, status = "newer" }), "config.read_only.newer_schema")
		helpers.assert_eq(key({ read_only = true, status = "unsupported" }), "config.read_only.older_schema")
		for _, result in ipairs({ false, "newer", {}, { status = "newer" }, { read_only = false, status = "newer" },
			{ read_only = 1, status = "newer" }, { read_only = true, status = "failed" }, { read_only = true, status = "invalid" } }) do
			helpers.assert_nil(key(result))
		end
	end)
end


--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("migration rendering: the version stamp", function()
		stamp_vectors(helpers)
	end)

	helpers.describe("migration rendering: records", function()
		record_vectors(helpers)
	end)

	helpers.describe("migration plan: outcomes", function()
		outcome_versions(helpers)
		outcome_faults(helpers)
	end)

	helpers.describe("migration plan: what its guards keep out", function()
		guard_vectors(helpers)
	end)

	helpers.describe("migration model: what the text can address", function()
		model_vectors(helpers)
	end)

	helpers.describe("migration backup: its name", function()
		backup_vectors(helpers)
	end)

	helpers.describe("migration notices: the message a refused file earns", function()
		notice_vectors(helpers)
	end)
end
