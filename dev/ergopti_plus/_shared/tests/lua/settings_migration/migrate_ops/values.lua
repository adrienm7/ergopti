--- _shared/tests/lua/settings_migration/migrate_ops/values.lua

--- ==============================================================================
--- MODULE: Migration Value Op Vectors
--- DESCRIPTION:
--- The ops that map, wrap, rebuild, encode, delete and set values.
--- ==============================================================================

--- The map_value and wrap_value ops.
local function map_vectors(helpers, kit)
	local rewrites, keeps = kit.rewrites, kit.keeps

	helpers.describe("migration op: map_value and wrap_value", function()
		helpers.it("replaces the value by the first entry of its type and value", function()
			local ops = { { op = "map_value", section = "a", key = "b", map = {
				{ from = "1", to = "text" }, { from = 1, to = "number" }, { from = 1, to = "later" }, { from = true, to = 0 } } } }
			rewrites("[a]\nb = 1\n", ops, "[a]\nb = \"number\"\n")
			rewrites("[a]\n  b = \"1\"\n", ops, "[a]\n  b = \"text\"\n")
			rewrites("[a]\nb = true\n", ops, "[a]\nb = 0\n")
			keeps("[a]\nb = 2\n", ops)
			keeps("[a]\nb = [1]\n", ops)
			keeps("[a]\nc = 1\n", ops)
			keeps("[c]\nb = 1\n", ops)
		end)

		helpers.it("turns a bare switch into its own row", function()
			local ops = { { op = "wrap_value", section = "a", key = "b", to_key = "enabled" } }
			rewrites("[a]\nb = true\nx = 1\n", ops, "[a]\nx = 1\n\n[a.b]\nenabled = true\n")
			rewrites("[a]\nb = 'on'\n", ops, "[a.b]\nenabled = 'on'\n")
			rewrites("[a]\nb = 0\n", ops, "[a.b]\nenabled = 0\n")
			keeps("[a]\nb = [1]\n", ops)
			keeps("[a]\nb = { enabled = true }\n", ops)
			keeps("[a]\nx = 1\n", ops)
			keeps("[c]\nb = 1\n", ops)
		end)
	end)
end

--- The rebuild_map op.
local function rebuild_vectors(helpers, kit)
	local Engine = require("settings.engine.migration.migrate")
	local rewrites, keeps, registry_of = kit.rewrites, kit.keeps, kit.registry_of

	helpers.describe("migration op: rebuild_map", function()
		local ops = { { op = "rebuild_map", section = "a", key = "m" } }
		helpers.it("joins nested tables into one map with its tokens", function()
			rewrites("[a]\nx = 1\n[a.m]\nfirefox = 0x1F\n[a.m.com.apple]\nSafari = []\nMail = [\n\t1,\n\t2\n]\n", ops,
				"[a]\nx = 1\nm = { \"com.apple.Mail\" = [1, 2], \"com.apple.Safari\" = [], firefox = 0x1F }\n")
			rewrites("[a.m.com]\nb = 'x'\n", ops, "[a]\nm = { \"com.b\" = 'x' }\n")
		end)

		helpers.it("encodes a member an earlier op gave", function()
			rewrites("[a.m.com]\nb = 'x'\n", { { op = "map_value", section = "a.m.com", key = "b", map = { { from = "x", to = "y" } } },
				ops[1] }, "[a]\nm = { \"com.b\" = \"y\" }\n")
		end)

		helpers.it("leaves a map that is already one table or one value", function()
			keeps("[a.m]\nfirefox = 1\n", ops)
			keeps("[a]\nm = { com = { b = 1 } }\n", ops)
			keeps("[a.mx.com]\nb = 1\n", ops)
			-- A value and tables under one name cannot be written, only held.
			local model = { sections = { a = { m = { value = 1 } }, ["a.m.com"] = { b = { value = 2 } } } }
			Engine.apply_steps(model, registry_of(ops), "hs", 1)
			helpers.assert_eq(Engine.plain(model), { _meta = { schema_version = 2 }, a = { m = 1 }, ["a.m.com"] = { b = 2 } })
		end)

		helpers.it("leaves the whole map when one member cannot be carried", function()
			for _, member in ipairs({ "x.y = 1", "x = { y = 1 }", "x = [[1]]", "x = [{ y = 1 }]", "\"x y\" = 1" }) do
				keeps("[a.m]\nfirefox = 1\n[a.m.com]\n" .. member .. "\n", ops)
				keeps("[a.m]\n" .. member .. "\n[a.m.com]\nfirefox = 1\n", ops)
			end
			keeps("[a.m.com]\nb = 1\n[[a.m.list]]\nx = 1\n", ops)
			-- What the text cannot address elsewhere does not matter.
			rewrites("[a.m.com]\nb = 1\n[[a.mx]]\nx = 1\n[a]\n\"q\" = 1\n", ops,
				"[[a.mx]]\nx = 1\n[a]\n\"q\" = 1\nm = { \"com.b\" = 1 }\n")
		end)

		helpers.it("rebuilds tables of the declared fields as one map of rows", function()
			local fields = { { op = "rebuild_map", section = "a", key = "m", member_fields = { "image", "x" } } }
			rewrites("[a]\nk = 1\n[a.m]\n[a.m.com.game]\nx = 0x5\nimage = 'a.png'\n[a.m.steam]\nx = 2\n", fields,
				"[a]\nk = 1\nm = { \"com.game\" = { image = 'a.png', x = 0x5 }, steam = { x = 2 } }\n")
			rewrites("[a.m.steam]\nx = 2\n", fields, "[a]\nm = { steam = { x = 2 } }\n")
			keeps("[a.m]\nstray = 1\n[a.m.steam]\nx = 2\n", fields)
			keeps("[a.m.other]\nx = 1\n[a.m.steam]\nx = 2\ncolour = 1\n", fields)
			keeps("[a.m.steam]\nx = [2]\n", fields)
			keeps("[a.m]\nx = 1\n", fields)
		end)
	end)
end

--- The encode_value op.
local function encode_vectors(helpers, kit)
	local rewrites, keeps = kit.rewrites, kit.keeps

	helpers.describe("migration op: encode_value", function()
		local ops = { { op = "encode_value", section = "a", key = "list", to_section = "c", to_key = "text",
			encoding = "user_profile_registry" } }
		-- base64 of [{"id":"x"}]
		local ENVELOPE = "v1:W3siaWQiOiJ4In1d"

		helpers.it("stores an array of tables as its envelope", function()
			rewrites("[a]\nlist = [{ id = \"x\" }]\n", ops, "[c]\ntext = \"" .. ENVELOPE .. "\"\n")
			rewrites("[a]\nk = 1\nlist = [{ id = \"x\" }]\n[c]\nz = 1\n", ops,
				"[a]\nk = 1\n[c]\nz = 1\ntext = \"" .. ENVELOPE .. "\"\n")
		end)

		helpers.it("keeps what it cannot or must not encode", function()
			for _, value in ipairs({ "[]", "\"text\"", "1", "{ id = \"x\" }", "[1, 2]", "[{ id = \"x\" }, 1]" }) do
				keeps("[a]\nlist = " .. value .. "\n", ops)
			end
			keeps("[a]\nlist = [{ id = \"x\" }]\n[c]\ntext = \"mine\"\n", ops)
			keeps("[a]\nk = 1\n", ops)
			keeps("[b]\nlist = [{ id = \"x\" }]\n", ops)
		end)

		helpers.it("keeps the source when the envelope is refused", function()
			local Codec = require("ai.engine.settings.profile_registry_codec")
			local encode = Codec.encode
			for _, refusal in ipairs({ function() error("unencodable") end, function() return nil end }) do
				Codec.encode = refusal
				local ok, detail = pcall(keeps, "[a]\nlist = [{ id = \"x\" }]\n", ops)
				Codec.encode = encode
				if not ok then error(detail, 0) end
			end
		end)
	end)
end

--- The delete and delete_when ops.
local function delete_vectors(helpers, kit)
	local rewrites, keeps = kit.rewrites, kit.keeps

	helpers.describe("migration op: delete and delete_when", function()
		helpers.it("deletes a key, or a section with everything below it", function()
			rewrites("[a]\nb = [\n\t1,\n]\nc = 2\n", { { op = "delete", section = "a", key = "b" } }, "[a]\nc = 2\n")
			rewrites("[a]\nb = 1\n[z]\nx = 1\n", { { op = "delete", section = "a", key = "b" } }, "[z]\nx = 1\n")
			rewrites("[a]\nb = 1\n[a.c]\nd = 1\n[ab]\nx = 1\n", { { op = "delete", section = "a" } }, "[ab]\nx = 1\n")
			keeps("[a]\nb = 1\n", { { op = "delete", section = "c", key = "b" }, { op = "delete", section = "a", key = "c" } })
		end)

		helpers.it("deletes beside a witness holding exactly the value", function()
			local function ops(value) return { { op = "delete_when", section = "a", key = "b", when_key = "w", when_value = value } } end
			rewrites("[a]\nb = 1\nw = false\n", ops(false), "[a]\nw = false\n")
			rewrites("[a]\nb = 1\nw = \"1\"\n", ops("1"), "[a]\nw = \"1\"\n")
			keeps("[a]\nb = 1\nw = true\n", ops(false))
			keeps("[a]\nb = 1\nw = 1\n", ops("1"))
			keeps("[a]\nb = 1\nw = [1]\n", ops(1))
			keeps("[a]\nb = 1\n", ops(false))
			keeps("[a]\nw = false\n", ops(false))
			keeps("[c]\nb = 1\nw = false\n", ops(false))
		end)
	end)
end

--- The set_if_absent ops.
local function set_vectors(helpers, kit)
	local rewrites, keeps, applied = kit.rewrites, kit.keeps, kit.applied

	helpers.describe("migration op: set_if_absent and set_if_absent_when", function()
		helpers.it("writes a value only where the key is absent", function()
			local ops = { { op = "set_if_absent", section = "a", key = "b", value = { 1, "x" } } }
			rewrites("[a]\nc = 1\n", ops, "[a]\nc = 1\nb = [1, \"x\"]\n")
			rewrites("[z]\nc = 1\n", ops, "[z]\nc = 1\n\n[a]\nb = [1, \"x\"]\n")
			keeps("[a]\nb = false\n", ops)
		end)

		helpers.it("writes when its conditions hold in the file and in a companion", function()
			local ops = { { op = "set_if_absent_when", section = "a", key = "b", value = "new", when = {
				{ section = "c", key = "d", value = 1 }, { file = "other.toml", section = "e", key = "f", value = true } } } }
			local context = { companions = { ["other.toml"] = { status = "ok", content = "[e]\nf = true\n" } } }
			helpers.assert_eq(applied("[c]\nd = 1\n", ops, context), { a = { b = "new" }, c = { d = 1 } })
			helpers.assert_eq(applied("[a]\nz = 0\n[c]\nd = 1\n", ops, context), { a = { b = "new", z = 0 }, c = { d = 1 } })
			helpers.assert_eq(applied("[c]\nd = 2\n", ops, context), { c = { d = 2 } })
			helpers.assert_eq(applied("[c]\nd = 1\n[a]\nb = \"mine\"\n", ops, context), { a = { b = "mine" }, c = { d = 1 } })
			helpers.assert_eq(applied("[c]\nd = 1\n[a.b]\nx = 1\n", ops, context), { ["a.b"] = { x = 1 }, c = { d = 1 } })
			context.companions["other.toml"].content = "[e]\nf = false\n"
			helpers.assert_eq(applied("[c]\nd = 1\n", ops, context), { c = { d = 1 } })
			-- A malformed companion holds nothing, as the driver reads it.
			context.companions["other.toml"].content = "[e\n"
			helpers.assert_eq(applied("[c]\nd = 1\n", ops, context), { c = { d = 1 } })
		end)
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local kit = require("tests.lua.settings_migration.migrate_ops.kit")(helpers)
	map_vectors(helpers, kit)
	rebuild_vectors(helpers, kit)
	encode_vectors(helpers, kit)
	delete_vectors(helpers, kit)
	set_vectors(helpers, kit)
end
