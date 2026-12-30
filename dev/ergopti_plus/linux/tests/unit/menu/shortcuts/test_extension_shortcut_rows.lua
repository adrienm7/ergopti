--- tests/unit/menu/shortcuts/test_extension_shortcut_rows.lua

--- ==============================================================================
--- MODULE: Extension Shortcut Rows — Unit Tests (Linux)
--- DESCRIPTION:
--- One submenu per installed extension that ships shortcuts/menu.lua: the file
--- runs with the names it is promised, its failure is shown as a row, and what
--- cannot be read never costs the user the rest of the submenu.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T = World.T


local ERROR_TITLE = T("common.error_title")

--- Runs a body with extensions installed in one temporary root.
--- @param packs table Folder name to { name = manifest name or nil, menu = source or nil, manifest = its whole text }.
--- @param options table|nil World options.
--- @param body function
local function with_packs(packs, options, body)
	local lfs = require("lfs")
	local root = os.tmpname()
	assert(os.remove(root))
	assert(lfs.mkdir(root))
	local made = { root }
	local function write(path, bytes)
		local file = assert(io.open(path, "wb"))
		assert(file:write(bytes))
		assert(file:close())
		made[#made + 1] = path
	end
	for folder, pack in pairs(packs) do
		for _, path in ipairs({ root .. "/" .. folder, root .. "/" .. folder .. "/shortcuts" }) do
			assert(lfs.mkdir(path))
			made[#made + 1] = path
		end
		write(root .. "/" .. folder .. "/manifest.toml",
			pack.manifest or pack.name and '[extension]\nname = "' .. pack.name .. '"\n' or "")
		if pack.menu then write(root .. "/" .. folder .. "/shortcuts/menu.lua", pack.menu) end
	end
	options = options or {}
	local setup = options.setup
	options.setup = function(w, modules)
		modules["core.fs.engine.paths"].extension_roots = function() return { root } end
		if setup then setup(w, modules) end
	end
	local ok, detail = pcall(World.open, options, body)
	for index = #made, 1, -1 do os.remove(made[index]) end
	if not ok then error(detail, 0) end
end

--- Replaces what the scanner finds.
local function scanning(scan)
	return { setup = function(_, modules) modules["hotstrings.engine.extensions"] = { scan = scan } end }
end

helpers.describe("extension shortcut rows (Linux)", function()
	helpers.it("draw the entries each extension adds, under its name", function()
		with_packs({ alpha = { name = "Alpha", menu = [[
			add_item({ title = "One", fn = function() _G.shared = "seen"; return "ran" end })
			add_item("not a row")
			add_item({ title = "-" })
			add_item({ title = string.upper(ext_name) .. " " .. t("a.key") .. tostring(_G.add_item == add_item), fn = function() end })
		]] }, silent = { name = "Silent", menu = "local nothing = 1" }, bare = { name = "Bare" } }, nil, function(w)
			local row = assert(w.find("Alpha (2)"))
			helpers.assert_eq(w.titles(row.menu), "One\n-\nALPHA " .. T("a.key") .. "true")
			helpers.assert_eq(row.menu[1].fn(), "ran")
			helpers.assert_nil(rawget(_G, "shared"), "an extension's globals stay its own")
			helpers.assert_nil(w.find("Silent (0)"), "an extension that adds nothing has no row")
			helpers.assert_nil(w.find("Bare (0)"))
			helpers.assert_eq(w.logged("warn") .. w.logged("error"), "")
		end)
	end)

	helpers.it("show a file that fails as an error row and keep the other extensions", function()
		with_packs({ broken = { name = "Broken", menu = 'add_item({ title = "Lost" }) error("boom")' },
			sound = { name = "Sound", menu = 'add_item({ title = "Kept", fn = function() end })' } }, nil, function(w)
			local row = assert(w.find("Broken — " .. ERROR_TITLE))
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(w.find("Lost"), "a half-run file draws nothing")
			helpers.assert_true(w.find("Sound (1)") ~= nil)
			helpers.assert_contains(w.logged("warn"), "Extension 'broken' shortcuts/menu.lua failed: ")
			helpers.assert_contains(w.logged("warn"), "boom")
		end)
	end)

	helpers.it("keep every other extension when one manifest is broken (broken-extension-manifest)", function()
		local sound = 'add_item({ title = "Kept", fn = function() end })'
		for _, manifest in ipairs({ "[extension", "[extension]\nname = 5\n" }) do
			with_packs({ alpha = { name = "Alpha", menu = sound }, broken = { manifest = manifest, menu = sound },
				zeta = { name = "Zeta", menu = sound } }, nil, function(w)
				helpers.assert_true(w.find("Alpha (1)") ~= nil, "the extension before it")
				helpers.assert_true(w.find("Zeta (1)") ~= nil, "the extension after it")
				helpers.assert_nil(w.find("broken (1)"))
				helpers.assert_contains(w.logged("error"), "Extension 'broken' is left out of the Shortcuts menu: ")
			end)
		end
	end)

	helpers.it("name what is left out: a file, an extension or a whole folder", function()
		World.open(scanning(function(_, io_fns)
			io_fns.on_error({ root = "/packs", id = "alpha", path = "/packs/alpha/hotstrings/old.words.toml" }, "bad name")
			io_fns.on_error({ root = "/packs", id = "alpha" }, "bad manifest")
			io_fns.on_error({ root = "/packs" }, "unreadable")
			return {}
		end), function(w)
			w.lines = {}
			w.providers.shortcuts_menu.extensions_shortcuts()
			local told = {}
			for what, why in w.logged("error"):gmatch("Extension (%S+) is left out of the Shortcuts menu: ([^\n]+)") do
				told[#told + 1] = what .. " " .. why
			end
			helpers.assert_eq(told, { "/packs/alpha/hotstrings/old.words.toml bad name.", "'alpha' bad manifest.", "/packs unreadable." })
		end)
	end)

	helpers.it("draw no extension when the error row is withdrawn", function()
		for _, rows in ipairs({ function() return nil end, function() return {} end }) do
			with_packs({ broken = { name = "Broken", menu = 'error("boom")' } },
				{ templates = { shortcut_extension_error_frame = rows } }, function(w)
				local listed = w.providers.shortcuts_menu.extensions_shortcuts()
				helpers.assert_eq({ type(listed), #listed }, { "table", 0 })
			end)
		end
	end)
end)

helpers.describe("extensions that cannot be read (Linux)", function()
	helpers.it("skip an extension whose rows cannot be read", function()
		with_packs({ odd = { name = "Odd", menu = "add_item({ title = 5 })" } }, nil, function(w)
			helpers.assert_nil(w.find("Odd (0)"))
			helpers.assert_eq(w.logged("error"), "")
		end)
	end)

	helpers.it("fall back to the folder of an extension without a name", function()
		local packs = { alpha = { menu = 'add_item({ title = "Row " .. ext_name, fn = function() end })' },
			broken = { menu = 'error("boom")' } }
		local folder
		with_packs(packs, { setup = function(_, modules)
			folder = modules["core.fs.engine.paths"].extension_roots()[1]
			modules["hotstrings.engine.extensions"] = { scan = function()
				return { { id = "alpha", dir = folder .. "/alpha" }, { id = "broken", dir = folder .. "/broken" },
					{ dir = folder .. "/alpha" }, { id = "nowhere" } }
			end }
		end }, function(w)
			helpers.assert_eq(w.titles(w.find("alpha (1)").menu), "Row alpha")
			helpers.assert_true(w.find("broken — " .. ERROR_TITLE) ~= nil)
			helpers.assert_eq(#w.providers.shortcuts_menu.extensions_shortcuts(), 2, "a pack without id or folder is skipped")
			helpers.assert_eq(w.logged("error"), "")
		end)
	end)

	helpers.it("are not looked for without the module that reads their files", function()
		local scans = 0
		World.open({ modules = { ["hotstrings.engine.loader"] = World.BROKEN,
			["hotstrings.engine.extensions"] = { scan = function() scans = scans + 1; return {} end } } }, function(w)
			helpers.assert_eq(#w.providers.shortcuts_menu.extensions_shortcuts(), 0)
			helpers.assert_eq(scans, 0)
		end)
	end)

	helpers.it("leave the submenu whole when the extensions cannot be scanned", function()
		local cases = {
			{ modules = { ["core.fs.engine.paths"] = World.BROKEN } },
			{ modules = { ["core.fs.engine.paths"] = {} } },
			{ modules = { ["hotstrings.engine.loader"] = World.BROKEN } },
			scanning(function() error("unreadable root") end),
			scanning(function() return nil end),
			scanning(function() return "none" end),
		}
		for index, options in ipairs(cases) do
			World.open(options, function(w)
				local listed = w.providers.shortcuts_menu.extensions_shortcuts()
				helpers.assert_eq({ type(listed), #listed }, { "table", 0 }, "case " .. index)
				helpers.assert_eq(w.logged("error"), "", "case " .. index)
			end)
		end
	end)
end)
