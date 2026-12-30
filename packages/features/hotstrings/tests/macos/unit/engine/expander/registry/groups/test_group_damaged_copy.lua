--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_damaged_copy.lua

--- ==============================================================================
--- MODULE: A Broken File Never Costs a Shipped Category (macOS)
--- DESCRIPTION:
--- The user's copy of a shipped category, an extension pack and a file an
--- extension binds are files this build did not check. One damaged line costs
--- only itself, and a file nothing can be read from leaves the shipped category.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.hotstrings.worlds.damaged_file_world")
local with_registry, row, source, write = World.with_registry, World.row, World.source, World.write

local BAD = '"secretword" = "bad \\q"'
local UNREADABLE = "\0\1 not a hotstring file \\q\n[[[\n"

--- Runs `body(registry, root, triggers)` with a shipped catalogue holding rolls.toml.
local function with_catalogue(body)
	local root = os.tmpname()
	os.remove(root)
	assert(os.execute("mkdir -p '" .. root .. "/shipped' '" .. root .. "/user'"))
	write(root .. "/shipped/rolls.toml", source(row("zzshipped")))
	local ok, problem = pcall(with_registry, function(Registry, state)
		local Paths = require("core.fs.engine.paths")
		local shared = Paths.shared
		Paths.shared = function(rel)
			if rel == "hotstrings/data/catalogue" then return root .. "/shipped" end
			return shared(rel)
		end
		body(Registry, root .. "/user/", function()
			local out = {}
			for _, mapping in ipairs(state.mappings) do
				if mapping.trigger:find("^zz") then out[#out + 1] = mapping.trigger end
			end
			table.sort(out)
			return table.concat(out, ",")
		end)
		Paths.shared = shared
	end)
	os.execute("rm -rf '" .. root .. "'")
	if not ok then error(problem, 0) end
end

helpers.describe("a broken copy of a shipped category (damaged-copy-load)", function()
	helpers.it("keeps the user's other hotstrings beside a damaged line", function()
		with_catalogue(function(Registry, user, triggers)
			write(user .. "rolls.toml", source(row("zzfirst"), BAD, row("zzlast")))
			helpers.assert_eq(Registry.load_toml("rolls", user .. "rolls.toml"), true)
			helpers.assert_eq(triggers(), "zzfirst,zzlast")
		end)
	end)

	helpers.it("uses the shipped category when nothing of the copy can be read", function()
		with_catalogue(function(Registry, user, triggers)
			write(user .. "rolls.toml", UNREADABLE)
			helpers.assert_eq(Registry.load_toml("rolls", user .. "rolls.toml"), true)
			helpers.assert_eq(triggers(), "zzshipped")
		end)
	end)

	helpers.it("keeps the category when the file an extension binds is broken", function()
		with_catalogue(function(Registry, user, triggers)
			write(user .. "bound.toml", UNREADABLE)
			write(user .. "rolls.toml", source(row("zzfirst")))
			helpers.assert_eq(Registry.load_toml("rolls", user .. "rolls.toml",
				{ { path = user .. "bound.toml", sections = { "a" } } }), true)
			helpers.assert_eq(triggers(), "zzfirst")
		end)
	end)
end)
