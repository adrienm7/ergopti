--- tests/unit/hotstrings/engine/catalogue/test_personal_loader.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Loader, Its Whole Contract
--- DESCRIPTION:
--- What boot registers from the personal folder, in which order, which routes it
--- leaves out and why, what the editor is told, and when a held file is still
--- the one that was loaded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")

local NAME = "hotstrings.engine.catalogue.personal_hotstrings"
local ROOT = "/u/hot"

local function id_of(...) return Files.describe({ ... }).id end

--- Replaces every port of the loader with a recording one.
local function install_ports(world, opts)
	local function format(_, message, ...) return string.format(message, ...) end
	package.loaded["core.logger.engine.logger"] = setmetatable({
		warn = function(...) world.warnings[#world.warnings + 1] = format(...) end,
		info = function(...) world.infos[#world.infos + 1] = format(...) end,
	}, { __index = function() return function() end end })
	local keymap = {
		PERSONAL_GROUP_NAME = "personal",
		load_toml = function(name, path, sections, source)
			world.loads[#world.loads + 1] = { name = name, path = path, sections = sections, source = source }
			if world.refuse[name] then return false end
			return true
		end,
		source_priority = opts.source_priority,
	}
	world.keymap = keymap
	package.loaded["hotstrings.engine.expander"] = keymap
	package.loaded["hotstrings.ui.hotstring_editor"] = { init = function(...) world.editor = table.pack(...) end }
	package.loaded["hotstrings.ui.hotstring_palette"] = { init = function(k) world.palette = k end }
	package.loaded["settings.engine.paths"] = { get = function(key)
		if key == "PersonalTomlPath" then return ROOT .. "/personal_hotstrings.toml" end
		if key == "PersonalHotstringsDir" then return ROOT .. "//" end
	end }
	package.loaded["core.fs.engine.dir"] = { entries = function(dir)
		world.listed[#world.listed + 1] = dir
		if world.broken then error("unreadable") end
		return world.tree[dir] or {}
	end }
	package.loaded["core.fs.adapters.file_system"] = { path_status = function(path)
		if world.throws and world.throws[path] then error("stat failed") end
		local mode = world.modes[path] or (world.tree[path] and "directory") or "file"
		if mode == "absent" or mode == "unavailable" then return mode end
		return "present", { mode = mode }
	end }
	package.loaded["core.fs.adapters.json_codec"] = { decode = function(raw)
		local decoded_ok, value = pcall(require("core.text.engine.json").decode, raw)
		if not decoded_ok then return { personal = 3 }, "bad json" end
		return value, nil
	end }
	package.loaded["settings.engine.preferences.personal_file_adoption"] = {
		stage = function(records, saved, primary)
			world.stage_calls[#world.stage_calls + 1] = { records = records, saved = saved, primary = primary }
			if opts.stage_refusal then return nil, opts.stage_refusal end
			local inventory = {}
			for index, record in ipairs(records) do
				inventory[index] = { owner = record.source.id, path = record.path, source = record.source,
					legacy_name = record.legacy_name, admitted = true }
				for key, value in pairs((opts.staged or {})[record.path] or {}) do inventory[index][key] = value end
			end
			return inventory
		end,
		current = function(inventory, selected)
			world.current_args = { inventory, selected }
			return world.current
		end,
		published_current = function(inventory, selected, content)
			world.published_args = { inventory, selected, content }
			return world.published
		end,
		advance = function(inventory, selected, content)
			world.advanced[#world.advanced + 1] = { inventory, selected, content }
			return "advanced"
		end,
	}
	package.loaded["hotstrings.engine.catalogue.config"] = opts.config
	package.loaded["gestures.engine.actions"] = { get_hotstring_action_choices = function() return "choices" end }
	package.loaded["shortcuts.engine.workflows"] = { choices = function() return "workflows" end }
end

--- Runs a case over a virtual folder. `tree` maps a directory to its entry
--- names, `modes` a path to its mode (default: a directory for a tree key, else
--- a file).
local function with_loader(opts, callback)
	local world = { tree = opts.tree or { [ROOT] = {} }, modes = opts.modes or {}, loads = {}, warnings = {},
		infos = {}, refuse = opts.refuse or {}, stage_calls = {}, current = true, published = true,
		advanced = {}, editor = nil, palette = nil, listed = {} }
	local priority_dir = os.tmpname()
	os.remove(priority_dir)
	local prefix = priority_dir .. "_"
	if opts.priority then
		local handle = assert(io.open(prefix .. "priority.json", "w"))
		handle:write(opts.priority)
		handle:close()
	end
	world.bundled = prefix
	local modules = { NAME, "hotstrings.engine.expander", "hotstrings.ui.hotstring_editor",
		"hotstrings.ui.hotstring_palette", "settings.engine.paths", "core.fs.engine.dir",
		"core.fs.adapters.file_system", "core.fs.adapters.json_codec", "core.logger.engine.logger",
		"settings.engine.preferences.personal_file_adoption", "hotstrings.engine.catalogue.config",
		"gestures.engine.actions", "shortcuts.engine.workflows" }
	local ok, detail = pcall(helpers.with_fresh_modules, modules, function()
		install_ports(world, opts)
		local Loader = require(NAME)
		world.load = function()
			return Loader.load({ bundled_hotstrings_dir = world.bundled, saved_preferences = opts.saved })
		end
		callback(Loader, world)
	end)
	os.remove(prefix .. "priority.json")
	if not ok then error(detail, 0) end
end

local function names(list, field)
	local out = {}
	for index, entry in ipairs(list) do out[index] = entry[field or "name"] end
	return out
end

local TREE = {
	[ROOT] = { "zeta.toml", "sub", "personal_hotstrings.toml", "Alpha.toml", "notes.txt", "_hidden.toml",
		"a.backup-2026-01-01.toml", ".", "..", "gone", "broken", "linked.toml" },
	[ROOT .. "/sub"] = { "personal_hotstrings.toml", "deep" },
	[ROOT .. "/sub/deep"] = { "x.toml" },
}
local MODES = { [ROOT .. "/gone"] = "absent", [ROOT .. "/linked.toml"] = "link" }

helpers.describe("personal hotstrings: what boot registers", function()
	helpers.it("loads the personal file first, then the folder's files sorted, depth first", function()
		with_loader({ tree = TREE, modes = MODES }, function(Loader, world)
			world.throws = { [ROOT .. "/broken"] = true }
			local loaded = world.load()
			local expected = { "personal", id_of("Alpha.toml"), id_of("linked.toml"),
				id_of("sub", "deep", "x.toml"), id_of("sub", "personal_hotstrings.toml"), id_of("zeta.toml") }
			helpers.assert_eq(names(loaded), expected)
			helpers.assert_eq(names(world.loads), expected)
			helpers.assert_eq(loaded[1].path, ROOT .. "/personal_hotstrings.toml")
			helpers.assert_eq(loaded[4].path, ROOT .. "/sub/deep/x.toml")
			helpers.assert_eq(names(world.stage_calls[1].records, "legacy_name"), { "personal_ext_Alpha",
				"personal_ext_linked", "personal_ext_sub__deep__x", "personal_ext_sub__personal_hotstrings",
				"personal_ext_zeta" })
			helpers.assert_eq(world.stage_calls[1].primary, ROOT .. "/personal_hotstrings.toml")
			helpers.assert_eq(world.stage_calls[1].saved, {})
			helpers.assert_eq(world.listed[1], ROOT, "the folder is listed without its trailing separators")
			helpers.assert_eq(loaded[2].admitted, true)
			helpers.assert_eq(loaded[2].personal_source.components, { "Alpha.toml" })
			helpers.assert_eq(Loader.unavailable_directories(), {})
		end)
	end)

	helpers.it("hands the saved preferences to the adoption", function()
		local saved = { hotstrings = {} }
		with_loader({ saved = saved }, function(_, world)
			world.load()
			helpers.assert_true(world.stage_calls[1].saved == saved)
		end)
	end)

	helpers.it("keeps a refused file read-only and says why", function()
		local path = ROOT .. "/a.toml"
		with_loader({ tree = { [ROOT] = { "a.toml", "b.toml" } },
			refuse = { [id_of("a.toml")] = true },
			staged = { [ROOT .. "/b.toml"] = { admitted = false, reason = "ambiguous-legacy-owner" } },
		}, function(Loader, world)
			local loaded = world.load()
			helpers.assert_eq({ loaded[2].path, loaded[2].admitted, loaded[2].reason },
				{ path, false, "native-registration-refused" })
			helpers.assert_eq({ loaded[3].admitted, loaded[3].reason }, { false, "ambiguous-legacy-owner" })
			local record = Loader.adoption(id_of("a.toml"))
			helpers.assert_eq({ record.admitted, record.exclusive }, { false, false })
			helpers.assert_eq(#world.warnings, 3)
			helpers.assert_contains(world.warnings[1], "native-registration-refused")
			helpers.assert_contains(world.warnings[2], "ambiguous-legacy-owner")
			helpers.assert_contains(world.warnings[3], "personal_ext_b")
			helpers.assert_eq(#world.infos, 0)
		end)
	end)

	helpers.it("stops the boot when the adoption refuses the folder", function()
		with_loader({ stage_refusal = "invalid-preferences" }, function(_, world)
			local ok, err = pcall(world.load)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "personal file adoption refused: invalid-preferences")
		end)
	end)

	helpers.it("remembers which historical names the user's settings already hold", function()
		local config = { common_autocorrection_admitted = function() return false end,
			scope_snapshot = function() return { overrides = { personal_ext_a = {} } } end }
		local tree = { [ROOT] = { "a.toml", "b.toml" } }
		with_loader({ tree = tree, config = config }, function(_, world)
			world.load()
			local records = world.stage_calls[1].records
			helpers.assert_eq({ records[1].legacy_stored, records[2].legacy_stored }, { true, false })
		end)
		for _, silent in ipairs({ { common_autocorrection_admitted = function() return nil end,
			scope_snapshot = config.scope_snapshot }, {},
			{ common_autocorrection_admitted = config.common_autocorrection_admitted,
				scope_snapshot = function() return nil end } }) do
			with_loader({ tree = tree, config = silent }, function(_, world)
				world.load()
				helpers.assert_nil(world.stage_calls[1].records[1].legacy_stored)
			end)
		end
	end)
end)

helpers.describe("personal hotstrings: the routes left out", function()
	helpers.it("reports linked folders by their relative name and never follows them", function()
		with_loader({ tree = { [ROOT] = { "sub", "far" }, [ROOT .. "/sub"] = { "link" } },
			modes = { [ROOT .. "/far"] = "link", [ROOT .. "/sub/link"] = "link" } }, function(Loader, world)
			helpers.assert_eq(names(world.load()), { "personal" })
			local rows = Loader.unavailable_directories()
			table.sort(rows, function(a, b) return a.label < b.label end)
			helpers.assert_eq(rows, {
				{ path = ROOT .. "/far", label = "far", reason = "linked-directory" },
				{ path = ROOT .. "/sub/link", label = "sub/link", reason = "linked-directory" },
			})
			rows[1].label = "changed"
			local again = Loader.unavailable_directories()
			helpers.assert_true(again[1].label ~= "changed" and again[2].label ~= "changed")
		end)
	end)

	helpers.it("reports a linked root by its folder name", function()
		with_loader({ modes = { [ROOT] = "link" } }, function(Loader, world)
			world.load()
			helpers.assert_eq(Loader.unavailable_directories(),
				{ { path = ROOT, label = "hot", reason = "linked-directory" } })
			helpers.assert_eq(world.listed, {})
		end)
	end)

	helpers.it("lists nothing under a root that is absent or not a folder", function()
		for _, mode in ipairs({ "absent", "unavailable", "file" }) do
			with_loader({ modes = { [ROOT] = mode } }, function(Loader, world)
				helpers.assert_eq(names(world.load()), { "personal" })
				helpers.assert_eq(world.listed, {}, mode)
				helpers.assert_eq(Loader.unavailable_directories(), {})
			end)
		end
	end)

	helpers.it("enters a folder spelled two ways only once", function()
		with_loader({ tree = { [ROOT] = { "Dir", "dir" }, [ROOT .. "/Dir"] = { "a.toml" },
			[ROOT .. "/dir"] = { "a.toml" } } }, function(_, world)
			helpers.assert_eq(names(world.load()), { "personal", id_of("Dir", "a.toml") })
			helpers.assert_eq(#world.warnings, 1)
		end)
	end)

	helpers.it("stops at the depth the shared policy allows", function()
		local tree, dir = {}, ROOT
		for _ = 1, Files.additional_scan_max_depth do
			tree[dir] = { "f.toml", "d" }
			dir = dir .. "/d"
		end
		tree[dir] = { "f.toml" }
		with_loader({ tree = tree }, function(Loader, world)
			local loaded = world.load()
			helpers.assert_eq(#loaded, 1 + Files.additional_scan_max_depth)
			local rows = Loader.unavailable_directories()
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rows[1].reason, "scan-depth")
			helpers.assert_eq(rows[1].path, dir)
			helpers.assert_eq(rows[1].label, ("d/"):rep(Files.additional_scan_max_depth - 1) .. "d")
		end)
	end)
end)

helpers.describe("personal hotstrings: what the windows are told", function()
	local function priority_given(opts)
		local given
		with_loader(opts, function(_, world)
			world.load()
			helpers.assert_true(world.palette == world.keymap)
			helpers.assert_eq(world.editor[1], ROOT .. "/personal_hotstrings.toml")
			helpers.assert_true(world.editor[2] == world.keymap)
			helpers.assert_nil(world.editor[3])
			given = world.editor[4]
			helpers.assert_eq(world.editor[5].actions(), "choices")
			helpers.assert_eq(world.editor[5].workflows(), "workflows")
		end)
		return given
	end
	local function engine(source) return source == "personal" and 40 or nil end

	helpers.it("takes the personal priority from the bundled file, else from the engine", function()
		helpers.assert_eq(priority_given({ priority = '{"personal": 70}', source_priority = engine }), 70)
		helpers.assert_eq(priority_given({ source_priority = engine }), 40)
		helpers.assert_eq(priority_given({ priority = '{"personal": "70"}', source_priority = engine }), 40)
		helpers.assert_eq(priority_given({ priority = "5", source_priority = engine }), 40)
		helpers.assert_eq(priority_given({ priority = "{broken", source_priority = engine }), 40)
		helpers.assert_nil(priority_given({}))
	end)
end)

helpers.describe("personal hotstrings: the loaded files afterwards", function()
	local TWO = { [ROOT] = { "a.toml", "b.toml" } }

	helpers.it("hands out detached records, and none for an unknown owner", function()
		with_loader({ tree = TWO }, function(Loader, world)
			world.load()
			local record = Loader.adoption(id_of("a.toml"))
			helpers.assert_eq(record.path, ROOT .. "/a.toml")
			record.path, record.source.components[1] = "other", "other.toml"
			helpers.assert_eq(Loader.adoption(id_of("a.toml")).path, ROOT .. "/a.toml")
			helpers.assert_eq(Loader.adoption(id_of("a.toml")).source.components, { "a.toml" })
			helpers.assert_nil(Loader.adoption("personal"))
			helpers.assert_eq(names(Loader.adoptions(), "path"), { ROOT .. "/a.toml", ROOT .. "/b.toml" })
		end)
	end)

	helpers.it("is current only while the folder still holds the same files", function()
		with_loader({ tree = { [ROOT] = { "a.toml", "b.toml" } } }, function(Loader, world)
			world.load()
			local selected = {}
			helpers.assert_eq(Loader.adoption_current(selected), true)
			helpers.assert_true(world.current_args[2] == selected)
			helpers.assert_eq(Loader.adoption_current(selected), true, "a probe leaves nothing behind")
			world.current = false
			helpers.assert_eq(Loader.adoption_current(selected), false)
			world.current = "yes"
			helpers.assert_eq(Loader.adoption_current(selected), false)
			world.current = true
			world.tree[ROOT] = { "a.toml" }
			helpers.assert_eq(Loader.adoption_current(selected), false, "a removed file")
			world.tree[ROOT] = { "a.toml", "b.toml", "c.toml" }
			helpers.assert_eq(Loader.adoption_current(selected), false, "an added file")
			world.tree[ROOT] = { "a.toml", "c.toml" }
			helpers.assert_eq(Loader.adoption_current(selected), false, "a renamed file")
			world.tree[ROOT] = { "a.toml", "b.toml" }
			world.broken = true
			helpers.assert_eq(Loader.adoption_current(selected), false, "an unreadable folder")
			world.broken = false
			helpers.assert_eq(Loader.adoption_current(selected), true)
			helpers.assert_eq(Loader.unavailable_directories(), {})
		end)
	end)

	helpers.it("answers for published bytes and passes their adoption on", function()
		with_loader({ tree = TWO }, function(Loader, world)
			world.load()
			local selected = {}
			helpers.assert_eq(Loader.publication_current(selected, "bytes"), true)
			helpers.assert_eq({ world.published_args[2], world.published_args[3] }, { selected, "bytes" })
			world.published = false
			helpers.assert_eq(Loader.publication_current(selected, "bytes"), false)
			world.published = true
			world.tree[ROOT] = {}
			helpers.assert_eq(Loader.publication_current(selected, "bytes"), false)
			helpers.assert_eq(Loader.adopt_published_source(selected, "new"), "advanced")
			helpers.assert_eq({ world.advanced[1][2], world.advanced[1][3] }, { selected, "new" })
		end)
	end)

	helpers.it("is never current before the folder was loaded", function()
		with_loader({}, function(Loader)
			helpers.assert_eq(Loader.adoption_current({}), false)
			helpers.assert_eq(Loader.adoptions(), {})
			helpers.assert_eq(Loader.unavailable_directories(), {})
		end)
	end)

	helpers.it("tells the user's own groups from the bundled ones", function()
		with_loader({}, function(Loader)
			helpers.assert_eq(Loader.is_personal_group("personal"), true)
			helpers.assert_eq(Loader.is_personal_group(id_of("a.toml")), true)
			helpers.assert_eq(Loader.is_personal_group("personal_ext_a"), true)
			helpers.assert_eq(Loader.is_personal_group("rolls"), false)
			helpers.assert_eq(Loader.is_personal_group("my_personal_ext_a"), false)
			helpers.assert_eq(Loader.is_personal_group(nil), false)
		end)
	end)
end)
