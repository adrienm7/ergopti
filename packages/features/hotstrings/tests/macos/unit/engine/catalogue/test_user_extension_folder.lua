--- tests/unit/hotstrings/engine/catalogue/test_user_extension_folder.lua

--- ==============================================================================
--- MODULE: A User's Own Extension (macOS)
--- DESCRIPTION:
--- An extension in the `extensions` folder of the settings brings its hotstrings
--- and its menu, as the documentation says: found by the driver's own roots, off
--- until its file is turned on, then typed through the real key-down tap.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.menu_desk")
local KeymapWorld = require("tests.support.keymap_world")
local UserExtension = require("tests.lua.hotstrings.user_extension")

local PACKS = "hotstrings.engine.catalogue.extension_packs"
local SETTINGS_PATHS = "settings.engine.paths"
local PHRASES = "ext:" .. UserExtension.FOLDER .. ":demo-phrases"

--- Lists the children of a folder that are of one kind.
local function children(path, kind)
	local uv = require("luv")
	local out, request = {}, uv.fs_scandir(path)
	while request do
		local name = uv.fs_scandir_next(request)
		if not name then break end
		local stat = uv.fs_stat(path .. "/" .. name)
		if stat and stat.type == kind then out[#out + 1] = path .. "/" .. name end
	end
	table.sort(out)
	return out
end

--- The packs the driver finds when the settings live in this folder.
local function packs_of(settings)
	local Packs, Settings = require(PACKS), require(SETTINGS_PATHS)
	local real = Settings.get_config_dir
	Settings.get_config_dir = function() return settings .. "/" end
	local ok, packs = pcall(function()
		return Packs.scan(Packs.roots(), {
			list_dirs = function(path) return children(path, "directory") end,
			list_files = function(path) return children(path, "file") end,
			read_file = function(path)
				local file = io.open(path, "rb")
				local text = file and file:read("*a")
				if file then file:close() end
				return text
			end,
		})
	end)
	Settings.get_config_dir = real
	assert(ok, packs)
	-- A run from the sources also finds the example itself; a package has none.
	local mine = {}
	for _, pack in ipairs(packs) do
		if pack.dir:sub(1, #settings) == settings then mine[#mine + 1] = pack end
	end
	assert(#mine == 1, "the settings' folder of extensions is one of the driver's roots")
	return mine, Packs
end

helpers.describe("an extension a user adds (macOS)", function()
	helpers.it("writes its hotstrings once its file is turned on (user-extension-folder)", function()
		UserExtension.with(function(settings)
			local packs, Packs = packs_of(settings)
			local w = KeymapWorld.new()
			local ok, err = xpcall(function()
				Packs.load(packs, w.keymap)
				helpers.assert_true(w.keymap.disable_group(PHRASES))
				w.type("helo★ ")
				helpers.assert_eq(w.effects.emitted, {}, "a file turned off writes nothing")
				helpers.assert_true(w.keymap.enable_group(PHRASES))
				w.type("helo★")
				helpers.assert_eq(#w.effects.emitted, 1)
				helpers.assert_eq(w.effects.emitted[1].text, "Hello, world!")
			end, debug.traceback)
			w.restore()
			if not ok then error(err, 0) end
		end)
	end)

	Desk.case("shows its own submenu, whose rows answer (user-extension-folder)", function(world)
		UserExtension.with(function(settings)
			local done = {}
			local packs = packs_of(settings)
			local fs, dialog, urlevent = _G.hs.fs, _G.hs.dialog, _G.hs.urlevent
			local attributes, alert, open = fs.attributes, dialog.blockAlert, urlevent.openURL
			fs.attributes = function(path)
				local stat = require("luv").fs_stat(path)
				return stat and { mode = stat.type } or nil
			end
			dialog.blockAlert = function(...) done[#done + 1] = { "alert", ... } end
			urlevent.openURL = function(address) done[#done + 1] = { "open", address } end
			local ok, err = xpcall(function()
				world.ctx.extension_packs = packs
				Desk.build(world)
				local mine
				for _, row in ipairs(Desk.root(world).providers.extensions_shortcuts()) do
					if tostring(row.label):find(UserExtension.NAME, 1, true) == 1 then mine = row end
				end
				assert(mine, "the submenu bears the manifest's name")
				for _, item in ipairs(mine.items) do
					local click = item.action or item.fn
					if click then click() end
				end
				helpers.assert_eq(done, {
					{ "alert", UserExtension.NAME, "Hello from " .. UserExtension.NAME .. "!", "OK" },
					{ "open", "https://ergopti.fr" },
				})
			end, debug.traceback)
			fs.attributes, dialog.blockAlert, urlevent.openURL = attributes, alert, open
			if not ok then error(err, 0) end
		end)
	end)
end)
