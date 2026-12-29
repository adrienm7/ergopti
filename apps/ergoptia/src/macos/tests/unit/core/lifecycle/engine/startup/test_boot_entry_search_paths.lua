--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_search_paths.lua

--- ==============================================================================
--- MODULE: Boot Search Path Tests
--- DESCRIPTION:
--- Where the entry point looks for its shared modules, its boot guard, its
--- settings base and the bundled trackpad module, whatever name Hammerspoon
--- loaded it under and whatever the host exposes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local TOUCH = "hs._asm.undocumented.touchdevice"

--- The two templates the entry point puts before the others for one shared root.
local function templates(shared) return shared .. "/?.lua;" .. shared .. "/?/init.lua;" end

helpers.describe("the shared tree", function()
	for _, case in ipairs({
		{ name = "beside an absolute entry", chunk = "@/tree/macos/init.lua", shared = "/tree/_shared" },
		{ name = "from the current folder for a relative entry", chunk = "@macos/init.lua",
			shared = "/cwd/_shared" },
		{ name = "beside a relative entry when the host has no current folder", chunk = "@tree/macos/init.lua",
			fs = {}, shared = "tree/_shared" },
		{ name = "beside a relative entry when the host has no file system", chunk = "@tree/macos/init.lua",
			fs = false, shared = "tree/_shared" },
	}) do
		helpers.it("is searched first " .. case.name, function()
			local world = World.boot({ chunk_name = case.chunk, package_path = "/other/?.lua",
				hs = case.fs ~= nil and { fs = case.fs } or nil })
			helpers.assert_eq(world.env.package.path, templates(case.shared) .. "/other/?.lua")
		end)
	end

	helpers.it("is added once, even under a folder name with magic characters", function()
		local shared = "/Ergopti-Plus (1.2)/_shared"
		local path = shared .. "/?.lua;/other/?.lua"
		local world = World.booted({ chunk_name = "@/Ergopti-Plus (1.2)/macos/init.lua", package_path = path })
		helpers.assert_eq(world.env.package.path, path)
	end)
end)

helpers.describe("what the entry point loads by path", function()
	for _, case in ipairs({
		{ chunk = "@/tree/macos/init.lua", guard = "/tree/macos/core/lifecycle/engine/boot_guard.lua",
			base = "/tree/macos/" },
		{ chunk = "/tree/macos/init.lua", guard = "/tree/macos/core/lifecycle/engine/boot_guard.lua",
			base = "/tree/macos/" },
		{ chunk = "@init.lua", guard = "./core/lifecycle/engine/boot_guard.lua", base = "./" },
	}) do
		helpers.it("is its guard and its settings base, for " .. case.chunk, function()
			local world = World.booted({ chunk_name = case.chunk })
			helpers.assert_eq(world:calls("loadfile")[1][1], case.guard)
			helpers.assert_eq(world:calls("settings.engine.paths.init")[1][1], case.base)
		end)
	end
end)

helpers.describe("the bundled trackpad module", function()
	--- The searcher the entry point inserted, over a loadlib that answers `found`.
	local function searcher(found)
		local world = World.booted({ chunk_name = "@/tree/macos/init.lua" })
		local asked = {}
		world.env.package.loadlib = function(path, symbol)
			asked[#asked + 1] = { path, symbol }
			return found[symbol]
		end
		return world.env.package.searchers[2], asked
	end
	local LIBRARY = "/tree/macos/vendor/hs_asm/undocumented/touchdevice/internal.so"
	local SYMBOL = "luaopen_hs__asm_undocumented_touchdevice_internal"

	helpers.it("is opened by the first symbol the library has", function()
		local function opener() return "module" end
		local search, asked = searcher({ [SYMBOL] = opener })
		helpers.assert_true(search(TOUCH .. ".internal") == opener)
		helpers.assert_eq(asked, { { LIBRARY, SYMBOL } })
	end)

	helpers.it("is asked for again when the first symbol is absent, then said missing", function()
		local answers = 0
		local world = World.booted({ chunk_name = "@/tree/macos/init.lua" })
		local function opener() return "module" end
		world.env.package.loadlib = function()
			answers = answers + 1
			return answers == 2 and opener or nil
		end
		helpers.assert_true(world.env.package.searchers[2](TOUCH .. ".internal") == opener)
		local search = searcher({})
		helpers.assert_eq(search(TOUCH .. ".internal"), "\n\tno file '" .. LIBRARY .. "' (custom searcher)")
	end)

	helpers.it("costs nothing to a host without module searchers", function()
		local world = World.booted({ no_searchers = true })
		helpers.assert_nil(world.env.package.searchers)
		helpers.assert_true(world:called("menu.ui.start"))
	end)
end)
