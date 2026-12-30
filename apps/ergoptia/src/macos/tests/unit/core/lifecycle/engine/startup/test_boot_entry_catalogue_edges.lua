--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_catalogue_edges.lua

--- ==============================================================================
--- MODULE: Boot Catalogue Edge Tests
--- DESCRIPTION:
--- The hotstring index that cannot be decoded, a folder that is not resolved, the
--- parse cache that is absent, and what the language packs hand to the live
--- extension applier and to the cleanup's catalogue.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local CACHE = "core.fs.adapters.toml_cache"
local CODEC = "core.text.engine.toml_codec.codec"
local EXPANDER = "hotstrings.engine.expander"
local LANGUAGES = "hotstrings.engine.languages"
local LIVE = "hotstrings.engine.catalogue.extension_live"
local PACKS = "hotstrings.engine.catalogue.extension_packs"
local PATHS = "settings.engine.paths"
local PUBLISHER = "hotstrings.engine.matcher.choice_catalogue"
local OWN = "/cfg/HotstringsDirPath/"
local BUNDLED = helpers.driver_root() .. "../common/hotstrings/data/catalogue/"

helpers.describe("the hotstring index", function()
	helpers.it("is read whole, then closed", function()
		local read
		local world = World.booted({ files = { [OWN .. "_index.toml"] = "the index" },
			modules = { [CODEC] = { decode = function(raw)
				read = raw
				return {}
			end } } })
		helpers.assert_eq(read, "the index")
		helpers.assert_eq(world:calls("io.close")[1][1], OWN .. "_index.toml")
	end)

	for _, broken in ipairs({ { name = "raises", decode = function() error("bad") end },
		{ name = "answers no table", decode = function() return "text" end } }) do
		helpers.it("names no language when its decoder " .. broken.name, function()
			local world = World.booted({ files = { [OWN .. "_index.toml"] = "i" },
				modules = { [CODEC] = { decode = broken.decode } } })
			helpers.assert_eq(world:called(LANGUAGES .. ".packs"), false)
			helpers.assert_true(world:called("menu.ui.start"))
		end)
	end
end)

helpers.describe("an index with an entry that is no name", function()
	helpers.it("loads the categories around it", function()
		local world = World.booted({ dirs = { [OWN] = { "b.toml", "a.toml" } },
			files = { [OWN .. "_index.toml"] = "i" },
			modules = { [CODEC] = { decode = function() return { menu = { categories_order = { "b", 0 / 0, "a" } } } end } } })
		helpers.assert_true(world:called("menu.ui.start"))
		local loads = world:calls("hotstrings.engine.common_hotstrings_boot.load")
		helpers.assert_eq({ loads[1][2], loads[2][2] }, { "b", "a" })
	end)
end)

helpers.describe("a folder that is not there", function()
	helpers.it("is never listed, which would log an error", function()
		local world = World.booted({ dirs = { [BUNDLED] = { "a.toml" } } })
		for _, args in ipairs(world:calls("core.fs.engine.dir.entries")) do
			helpers.assert_true(args[1] ~= OWN, "the missing folder was listed")
		end
	end)
end)

helpers.describe("a folder that is not resolved", function()
	helpers.it("leaves the bundled catalogue in use", function()
		local world = World.booted({ dirs = { [BUNDLED] = { "a.toml" } }, modules = { [PATHS] = {
			get = function(key) return key ~= "HotstringsDirPath" and "/cfg/" .. key .. "/" or nil end } } })
		helpers.assert_eq(world:calls("hotstrings.engine.common_hotstrings_boot.load")[1][3], BUNDLED .. "a.toml")
	end)
end)

helpers.describe("the parse cache", function()
	for _, case in ipairs({
		{ name = "that does not load", options = { refuse = { [CACHE] = true } } },
		{ name = "that loads as something else", options = { preload_raw = { [CACHE] = true } } },
		{ name = "that counts nothing", options = { modules = { [CACHE] = { stats = World.ABSENT } } } },
	}) do
		helpers.it("costs only its own line, " .. case.name, function()
			local world = World.booted(case.options)
			helpers.assert_nil(world:logged("info", "TOML snapshot cache"))
			helpers.assert_true(world:called("menu.ui.start"))
			helpers.assert_eq(#world.exits, 0)
		end)
	end
end)

helpers.describe("the language packs", function()
	--- Boots over a user copy `fr_own` and three bundled packs, two of them routed.
	local function boot()
		local seen = {}
		local loaded = require(PUBLISHER).loaded
		seen.world = World.booted({ dirs = { [OWN] = { "a.toml" } },
			files = { [OWN .. "_index.toml"] = "i", [OWN .. "fr/own.toml"] = "x",
				[BUNDLED .. "fr/plain.toml"] = "x", [BUNDLED .. "fr/routed.toml"] = "x",
				[BUNDLED .. "fr/replaced.toml"] = "x" },
			modules = {
				[LANGUAGES] = { packs = function()
					return { { id = "fr", categories = { "own", "plain", "routed", "replaced" } } }
				end },
				[EXPANDER] = { get_sections = function() return { { name = "one" } } end },
				[LIVE] = { init = function(ports) seen.live = ports return true end },
				[PUBLISHER] = { loaded = loaded, publish = function(judge) seen.judge = judge return true end },
				[PACKS] = {
					route = function(name, own)
						if name == "fr_replaced" then return "/ext/replaced.toml" end
						return own, name == "fr_routed" and { "s" } or nil
					end,
					unbundled_routes = function(carried) seen.carried = carried return {} end,
				},
			} })
		return seen
	end

	helpers.it("are carried categories, so no extension file is loaded beside them", function()
		helpers.assert_eq(boot().carried,
			{ a = true, fr_own = true, fr_plain = true, fr_routed = true, fr_replaced = true })
	end)

	helpers.it("give a live extension change each pack's own file back", function()
		local live = boot().live
		helpers.assert_eq({ live.bundled_source("fr_plain") }, { BUNDLED .. "fr/plain.toml", false })
		helpers.assert_eq({ live.bundled_source("fr_own") }, { OWN .. "fr/own.toml", true })
	end)

	helpers.it("are judged by section only where this build's own file is in use", function()
		local judge = boot().judge
		helpers.assert_eq(judge("fr_plain"), { sections = { one = true } })
		for _, id in ipairs({ "fr_own", "fr_routed", "fr_replaced" }) do helpers.assert_eq(judge(id), {}, id) end
	end)
end)
