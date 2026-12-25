--- _shared/tests/lua/settings_migration/migrate_rebuild_map_comments_contract.lua

--- ==============================================================================
--- MODULE: Rebuilt Map Of Commented Members Contract
--- DESCRIPTION:
--- A map split into nested tables becomes one inline table on one line. A comment
--- after a member would swallow the rest of that line, so the members move without
--- it, keeping the exact text of their values.
--- ==============================================================================

return function(helpers)
	local Engine = require("settings.engine.migration.migrate")
	local Codec = require("core.text.engine.toml_codec")

	--- The decoded document a rebuild of [a.map] gives, and its bytes.
	local function rebuilt(source, fields)
		local plan = Engine.plan_operations(source,
			{ { op = "rebuild_map", section = "a", key = "map", member_fields = fields } })
		helpers.assert_eq({ plan.outcome, plan.detail }, { "migrated" })
		return Codec.decode(plan.candidate), plan.candidate
	end

	helpers.describe("rebuilt map of commented members (rebuild-map-comments)", function()
		helpers.it("migrates a commented member with the shipped registry", function()
			local shared = require("core.fs.engine.paths").shared("")
			local registry = assert(Engine.load_registry(shared:gsub("/$", "") .. "/" .. Engine.REGISTRY_PATH))
			local plan = Engine.plan('[_meta]\nschema_version = 20\n[layout.game_keys_apps.com.valve]\ncs2 = "letters" # my game\n',
				registry, "hs", { companions = { ["tap_hold.toml"] = { status = "absent" } } })
			helpers.assert_eq({ plan.outcome, plan.detail }, { "migrated" })
			helpers.assert_eq(Codec.decode(plan.candidate).layout.game_keys_apps, { ["com.valve.cs2"] = "letters" })
		end)

		helpers.it("keeps every member and the exact text of its value", function()
			local document, text = rebuilt(
				"[a.map.com.x]\none = 1_000 # first\ntwo = 'a # b' # second\nthree = [ 1, 2 ]# third\nfour = \"q\\\"#\"\n")
			helpers.assert_eq(document, { a = { map = { ["com.x.one"] = 1000, ["com.x.two"] = "a # b",
				["com.x.three"] = { 1, 2 }, ["com.x.four"] = 'q"#' } } })
			helpers.assert_contains(text, '"com.x.one" = 1_000, ')
			helpers.assert_contains(text, "\"com.x.two\" = 'a # b' }")
			helpers.assert_contains(text, '"com.x.three" = [ 1, 2 ], ')
		end)

		helpers.it("keeps every field of a commented member record", function()
			local document = rebuilt("[a.map.com.x]\nkey = 'y' # chat\nmode = 2 # other\n[a.map.z]\nkey = 'u'\n", { "key", "mode" })
			helpers.assert_eq(document, { a = { map = { ["com.x"] = { key = "y", mode = 2 }, z = { key = "u" } } } })
		end)
	end)
end
