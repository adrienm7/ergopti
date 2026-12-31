--- tests/unit/hotstrings/engine/catalogue/test_personal_loader_probe.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Loader, Its Second Scan and Its Traces
--- DESCRIPTION:
--- The scan that answers whether a held personal file is still the loaded one
--- must see the same folder as the boot did, never answer while it is itself
--- running, and the boot must leave a trace of what it registered and skipped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")

local NAME = "hotstrings.engine.catalogue.personal_hotstrings"
local ROOT = "/u/own"

--- The adoption owner reduced to "everything discovered is admitted".
local function adoption()
	return {
		stage = function(records)
			local inventory = {}
			for index, record in ipairs(records) do
				inventory[index] = { owner = record.source.id, path = record.path, source = record.source,
					admitted = true }
			end
			return inventory
		end,
		current = function() return true end,
		published_current = function() return true end,
	}
end

--- Records every log line as "level|tag|text".
local function recorder(lines)
	return setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			lines[#lines + 1] = level .. "|" .. tag .. "|" .. string.format(message, ...)
		end
	end })
end

--- Loads a fresh loader over a virtual folder.
--- @param world table { tree = directory -> names, modes = path -> mode,
---   on_status = function(path) run before each classification }.
local function with_loader(world, callback)
	world.lines, world.listed = {}, {}
	local saved_open = io.open
	local fakes = {
		["core.logger.engine.logger"] = recorder(world.lines),
		["hotstrings.engine.expander"] = { PERSONAL_GROUP_NAME = "personal",
			load_toml = function() return true end },
		["hotstrings.ui.hotstring_editor"] = { init = function() end },
		["hotstrings.ui.hotstring_palette"] = { init = function() end },
		["settings.engine.paths"] = { get = function(key)
			return key == "PersonalTomlPath" and ROOT .. "/personal_hotstrings.toml" or ROOT
		end },
		["core.fs.engine.dir"] = { entries = function(dir)
			world.listed[#world.listed + 1] = dir
			return world.tree[dir] or {}
		end },
		["core.fs.adapters.file_system"] = { path_status = function(path)
			if world.on_status then world.on_status(path) end
			local mode = (world.modes or {})[path] or (world.tree[path] and "directory") or "file"
			return "present", { mode = mode }
		end },
		["core.fs.adapters.json_codec"] = { decode = function() return { personal = 1 } end },
		["settings.engine.preferences.personal_file_adoption"] = adoption(),
		["hotstrings.engine.catalogue.config"] = false,
	}
	local modules = { NAME }
	for name in pairs(fakes) do modules[#modules + 1] = name end
	local ok, detail = pcall(helpers.with_fresh_modules, modules, function()
		for name, fake in pairs(fakes) do package.loaded[name] = fake or nil end
		local Loader = require(NAME)
		world.load = function() return Loader.load({ bundled_hotstrings_dir = "/absent/" }) end
		callback(Loader, world)
	end)
	io.open = saved_open
	if not ok then error(detail, 0) end
end

local function line_with(lines, ...)
	for _, line in ipairs(lines) do
		local all = true
		for _, fragment in ipairs({ ... }) do all = all and line:find(fragment, 1, true) ~= nil end
		if all then return true end
	end
	return false
end

--- A folder nested as deep as the scan goes, one file at every level.
local function deepest_tree()
	local tree, dir = {}, ROOT
	for _ = 1, Files.additional_scan_max_depth do
		tree[dir] = { "f.toml", "d" }
		dir = dir .. "/d"
	end
	tree[dir] = { "f.toml" }
	return tree, dir
end

helpers.describe("personal hotstrings: the second scan", function()
	helpers.it("sees the folder exactly as the boot did, down to the depth limit", function()
		local tree = deepest_tree()
		tree[ROOT] = { "f.toml", "d", "personal_hotstrings.toml" }
		with_loader({ tree = tree }, function(Loader, world)
			helpers.assert_eq(#world.load(), 1 + Files.additional_scan_max_depth)
			helpers.assert_eq(Loader.adoption_current({}), true)
		end)
	end)

	helpers.it("refuses to answer while it is scanning", function()
		local nested
		local world = { tree = { [ROOT] = { "a.toml" } } }
		with_loader(world, function(Loader)
			world.load()
			local asked = false
			world.on_status = function()
				if asked then return end
				asked = true
				nested = Loader.adoption_current({})
			end
			helpers.assert_eq(Loader.adoption_current({}), true)
			helpers.assert_eq(nested, false)
		end)
	end)

	helpers.it("never enters the folder's own dot entries", function()
		local listing = { ".", "..", "a.toml" }
		local world = { tree = { [ROOT] = listing, [ROOT .. "/."] = listing, [ROOT .. "/.."] = {} } }
		with_loader(world, function()
			helpers.assert_eq(#world.load(), 2, "the personal group and one extra file")
			helpers.assert_eq(world.listed, { ROOT })
		end)
	end)
end)

helpers.describe("personal hotstrings: what the boot leaves behind", function()
	helpers.it("names a folder swapped for a link by its route inside the personal folder", function()
		local world = { tree = { [ROOT] = { "a" }, [ROOT .. "/a"] = { "b" }, [ROOT .. "/a/b"] = {} }, modes = {} }
		local seen = 0
		world.on_status = function(path)
			if path ~= ROOT .. "/a/b" then return end
			seen = seen + 1
			if seen == 2 then world.modes[path] = "link" end
		end
		with_loader(world, function(Loader)
			world.load()
			helpers.assert_eq(Loader.unavailable_directories(),
				{ { path = ROOT .. "/a/b", label = "a/b", reason = "linked-directory" } })
		end)
	end)

	helpers.it("logs each registered file and the depth it gave up at", function()
		local tree, beyond = deepest_tree()
		with_loader({ tree = tree }, function(_, world)
			world.load()
			helpers.assert_true(line_with(world.lines, "info|personal_hotstrings|", "'" .. ROOT .. "/f.toml'",
				Files.describe({ "f.toml" }).id))
			helpers.assert_true(line_with(world.lines, "warn|personal_hotstrings|",
				"max depth " .. Files.additional_scan_max_depth, "'" .. beyond .. "'"))
		end)
	end)

	helpers.it("closes the bundled priority file it read", function()
		local open_handles = 0
		local world = { tree = {} }
		with_loader(world, function()
			local real_open = io.open
			io.open = function(path, ...)
				if path ~= "/absent/priority.json" then return real_open(path, ...) end
				open_handles = open_handles + 1
				return { read = function() return "{}" end,
					close = function() open_handles = open_handles - 1 end }
			end
			world.load()
			helpers.assert_eq(open_handles, 0)
		end)
	end)
end)
