--- tests/unit/hotstrings/engine/common/guards/test_damaged_copy_load.lua

--- ==============================================================================
--- MODULE: A Broken File Never Costs a Shipped Category (Linux)
--- DESCRIPTION:
--- The user's copy of a shipped category and an extension pack are files this
--- build did not check. One damaged line costs only itself, and a copy nothing
--- can be read from leaves the shipped category in its place.
--- ==============================================================================

local helpers = require("tests.helpers")

local Paths = require("core.fs.engine.paths")
local CATALOGUE = "hotstrings/data/catalogue"
local RELOADED = { "hotstrings.engine.loader", "hotstrings.engine.catalogue.readable_source", "hotstrings.engine.catalogue.damaged_files" }
local NOTIFIER = "platform.focus.application_notifier"

local function row(trigger) return '"' .. trigger .. '" = { output = "y" }' end

local function source(...)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]", table.concat({ ... }, "\n"), "" }, "\n")
end

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
end

--- Runs `body(load, user_root)` with a shipped catalogue holding rolls.toml.
local function with_catalogue(body)
	local root = os.tmpname()
	os.remove(root)
	assert(os.execute("mkdir -p '" .. root .. "/shipped' '" .. root .. "/user'"))
	write(root .. "/shipped/rolls.toml", source(row("zzshipped")))
	local previous, shared = {}, Paths.shared
	for _, module in ipairs({ NOTIFIER, RELOADED[1], RELOADED[2], RELOADED[3] }) do
		previous[module], package.loaded[module] = package.loaded[module], nil
	end
	package.loaded[NOTIFIER] = { send = function() return true end }
	Paths.shared = function(rel)
		if rel == CATALOGUE then return root .. "/shipped" end
		return shared(rel)
	end
	local ok, problem = pcall(function()
		local Loader = require("hotstrings.engine.loader")
		body(function(name, content)
			write(root .. "/user/" .. name, content)
			return Loader.load_catalogue({ root .. "/user/" .. name })
		end, root)
	end)
	Paths.shared = shared
	for _, module in ipairs({ NOTIFIER, RELOADED[1], RELOADED[2], RELOADED[3] }) do package.loaded[module] = previous[module] end
	os.execute("rm -rf '" .. root .. "'")
	if not ok then error(problem, 0) end
end

local function triggers(catalogue)
	local out = {}
	for _, mapping in ipairs(catalogue.mappings) do out[#out + 1] = mapping.trigger end
	return table.concat(out, ",")
end

local BAD = '"secretword" = "bad \\q"'

helpers.describe("a broken copy of a shipped category (damaged-copy-load)", function()
	helpers.it("keeps the user's other hotstrings beside a damaged line", function()
		with_catalogue(function(load)
			local catalogue = load("rolls.toml", source(row("zzfirst"), BAD, row("zzlast")))
			helpers.assert_eq(catalogue.committed, true)
			helpers.assert_eq(triggers(catalogue), "zzfirst,zzlast")
		end)
	end)

	helpers.it("uses the shipped category when nothing of the copy can be read", function()
		with_catalogue(function(load)
			local catalogue = load("rolls.toml", "\0\1 not a hotstring file \\q\n[[[\n")
			helpers.assert_eq(catalogue.committed, true)
			helpers.assert_eq(triggers(catalogue), "zzshipped")
		end)
	end)

	helpers.it("keeps a damaged extension pack's other hotstrings", function()
		with_catalogue(function(load)
			local catalogue = load("phrases.toml", source(row("zzfirst"), BAD, row("zzlast")))
			helpers.assert_eq(triggers(catalogue), "zzfirst,zzlast")
		end)
	end)

	helpers.it("still refuses a bound file that is missing", function()
		with_catalogue(function(_, root)
			local catalogue = require("hotstrings.engine.loader").load_catalogue({
				{ path = root .. "/user/gone.toml", category = "rolls", only_sections = { "a" } },
			})
			helpers.assert_eq(catalogue.committed, false)
			helpers.assert_eq(#catalogue.mappings, 0)
		end)
	end)

	helpers.it("leaves to the damaged copy the bound section it declares", function()
		with_catalogue(function(load, root)
			load("rolls.toml", source(row("zzfirst"), BAD))
			local Config = require("hotstrings.engine.catalogue.config")
			local own = root .. "/user/rolls.toml"
			local routed = Config.route_bound_sources({ own }, { { id = "e", bound_files = {
				{ path = root .. "/bound.toml", stem = "bound", binding = { category = "rolls", sections = { "a" } } },
			} } }, { [own] = true })
			helpers.assert_eq(#routed, 1, "the extension must not load its section over the user's")
		end)
	end)
end)
