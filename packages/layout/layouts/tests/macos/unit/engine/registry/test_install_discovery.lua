--- tests/unit/layouts/engine/registry/test_install_discovery.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Discovery (macOS)
--- DESCRIPTION:
--- Which Ergopti bundles and keyboard layouts are on disk, over an in-memory
--- layouts folder: the versions compared number by number, a bundle counted only
--- with its Info.plist, links and partial listings never trusted, the shell
--- asked only when a native listing failed, and a failed shell never an answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")

local MODULE = "layouts.engine.registry.install"
local SYSTEM, USER = "/Library/Keyboard Layouts/", "/Users/me/Library/Keyboard Layouts/"

--- Runs a case over recorded folders.
--- @param world table { modes = path -> mode ("error" refuses), entries = path -> names (false refuses),
---   files = path -> text (or { text, status }), attributes, execute, shell = { lines, closed } or false, home, hs }
--- @param body function body(install, world, lines)
local function with_world(world, body)
	world.commands, world.asked, world.closed = {}, {}, 0
	local modes, entries = world.modes or {}, world.entries or {}
	local files = {
		classify_no_follow = function(path)
			world.asked[#world.asked + 1] = path
			local mode = modes[path]
			if type(mode) == "table" then mode = table.remove(mode, 1) end
			if mode == nil then return nil, "absent" end
			if mode == "error" then return nil, "error" end
			return { mode = mode }, "ok"
		end,
		read_with_status = function(path)
			local text = world.files and world.files[path]
			if text == nil then return nil, "absent", "no such file" end
			if type(text) == "table" then return text[1], text[2], "refused" end
			return text, "ok", nil
		end,
		followed_mode = function(path)
			local mode = modes[path]
			return mode and "present" or "absent", mode
		end,
	}
	if world.no_classifier then files.classify_no_follow = nil end
	local hs_stub = world.hs
	if hs_stub == nil then
		hs_stub = { fs = { symlinkAttributes = function() end, attributes = world.attributes or function() return nil end },
			execute = world.execute or function() return "" end }
	end
	local popen, open, getenv = io.popen, io.open, os.getenv
	Scope.run(MODULE, { ["core.fs.adapters.file_system"] = files, ["core.fs.engine.dir"] = {
		try_entries = function(path)
			local names = entries[(path:gsub("/+$", ""))]
			if not names then return world.partial or {}, false, "refused" end
			return names, true
		end,
	} }, function(_, lines)
		package.loaded[MODULE] = nil
		os.getenv = function(name)
			if name == "HOME" then return world.home ~= false and "/Users/me" or nil end
			return getenv(name)
		end
		io.popen = function(command)
			world.commands[#world.commands + 1] = command
			if not world.shell then return nil end
			local index = 0
			return { lines = function() return function() index = index + 1; return world.shell[1][index] end end,
				close = function() return world.shell[2] end }
		end
		local ok, err = xpcall(function()
			local install = require(MODULE)
			io.open = function(path, mode)
				assert(mode == "r", "a probe opens for reading")
				return world.open and world.open(path) or nil
			end
			body(install, world, lines)
		end, debug.traceback)
		io.popen, io.open, os.getenv = popen, open, getenv
		if not ok then error(err, 0) end
	end, hs_stub)
end

local function version_cases()
	helpers.it("reads a version from a bundle's name and orders versions by number", function()
		with_world({}, function(install)
			for name, version in pairs({ ["Ergopti_v2.2.1.bundle"] = { 2, 2, 1 }, ["Ergopti_v10.bundle"] = { 10 } }) do
				helpers.assert_eq(install.parse_version(name), version)
			end
			for _, name in ipairs({ "Ergopti.bundle", "Ergopti_v..bundle", "Ergopti_v2.bundle.old", "Ergopti_v2" }) do
				helpers.assert_nil(install.parse_version(name), name)
			end
			for _, case in ipairs({ { { 2, 10 }, { 2, 9 } }, { { 2, 2, 0, 1 }, { 2, 2 } }, { { 3 }, { 2, 9, 9 } }, { { 1 }, {} } }) do
				helpers.assert_eq({ install.version_gt(case[1], case[2]), install.version_gt(case[2], case[1]) }, { true, false })
			end
			helpers.assert_eq({ install.version_gt({ 2, 2 }, { 2, 2, 0 }), install.version_gt({ 2, 2, 0 }, { 2, 2 }) }, { false, false })
			helpers.assert_eq({ install.version_str({ 2, 2, 1 }), install.version_str({}), install.version_str(nil) }, { "2.2.1", "", "?" })
		end)
	end)

	helpers.it("reads the version a bundle declares, whatever its folder is called", function()
		local plist = "/L/Old.bundle/Contents/Info.plist"
		local function declared(value) return "<key>CFBundleShortVersionString</key>\n\t<string>" .. value .. "</string>" end
		with_world({ files = { [plist] = declared(" 2.10.3 ") } }, function(install, world, lines)
			helpers.assert_eq(install.read_bundle_version("/L/Old.bundle/"), { 2, 10, 3 })
			helpers.assert_eq(#lines, 0)
			for _, text in ipairs({ declared("beta"), "<key>Other</key><string>1</string>",
				{ declared("1.0"), "error" }, { nil, "ok" } }) do
				world.files[plist] = text
				helpers.assert_nil(install.read_bundle_version("/L/Old.bundle"))
			end
			helpers.assert_eq(Scope.count(lines, "warn"), 4, "each says why")
			helpers.assert_eq(lines[1][2], "menu.keyboard_layout")
			world.files[plist] = declared(".")
			helpers.assert_nil(install.read_bundle_version("/L/Old.bundle"), "a version without a number")
			for _, path in ipairs({ "", 0 }) do helpers.assert_nil(install.read_bundle_version(path)) end
			helpers.assert_eq(Scope.count(lines, "warn"), 4, "no path: nothing was read")
		end)
	end)
end

local function existence_cases()
	helpers.it("asks macOS first, then the shell for a protected path, then opens the file", function()
		with_world({ attributes = function(path) return path == "/seen" and { mode = "file" } or nil end,
			execute = function(command)
				return command == "/bin/test -e '/it'\\''s $HOME' && echo OK" and "OK\n" or ""
			end }, function(install, world)
			helpers.assert_eq({ install.path_exists("/seen"), install.path_exists("/it's $HOME"), install.path_exists("/none") },
				{ true, true, false })
			world.open = function(path)
				return path == "/open" and { close = function() world.closed = world.closed + 1 end } or nil
			end
			helpers.assert_eq({ install.path_exists("/open"), world.closed }, { true, 1 })
		end)
		with_world({ attributes = function() error("nothing to look for") end }, function(install)
			helpers.assert_eq({ install.path_exists(""), install.path_exists(nil), install.path_exists(0) }, { false, false, false })
		end)
		for _, execute in ipairs({ false, function() return nil end, function() return true end }) do
			with_world({ hs = { execute = execute, fs = { attributes = "text" } } }, function(install)
				helpers.assert_eq(install.path_exists("/none"), false)
			end)
			with_world({ hs = { execute = execute } }, function(install) helpers.assert_eq(install.path_exists("/none"), false) end)
		end
	end)
end

--- An in-memory folder of bundles, each with its Info.plist unless listed in `bare`.
local function folder(names, bare, no_classifier)
	return { no_classifier = no_classifier, modes = { ["/L"] = "directory" }, entries = { ["/L"] = names },
		attributes = function(path)
			local name = path:match("^/L/([^/]+)/Contents/Info%.plist$")
			return name and name ~= bare and { mode = "file" } or nil
		end }
end

local function highest_cases()
	helpers.it("answers the highest complete Ergopti bundle of a folder", function()
		local names = { "Ergopti_v2.9.bundle", "Ergopti_v2.10.bundle", "Ergopti_v2.2.bundle", "Ergopti_v9.bundle",
			"MyErgopti_v11.bundle", "Ergopti_v12.bundle.old", "Ergopti_v...bundle", "Bepo_v13.bundle" }
		with_world(folder(names, "Ergopti_v9.bundle"), function(install, world, lines)
			helpers.assert_eq({ install.highest_installed("/L") }, { { name = "Ergopti_v2.10.bundle", version = { 2, 10 } }, true })
			helpers.assert_eq(install.highest_installed("/L/").name, "Ergopti_v2.10.bundle")
			helpers.assert_eq(Scope.count(lines, "debug"), 10, "each of the five bundles named by a version is probed, at both calls")
			helpers.assert_eq(#world.commands, 0, "no shell for a native listing")
		end)
	end)

	helpers.it("tells an absent or empty folder from one that cannot be listed", function()
		with_world({}, function(install, world)
			helpers.assert_eq(table.pack(install.highest_installed("/L")), { n = 2, nil, true })
			helpers.assert_eq(world.asked, { "/L" })
			for _, dir in ipairs({ "", 0 }) do helpers.assert_eq(table.pack(install.highest_installed(dir)), { n = 2, nil, false }) end
		end)
		with_world(folder({}), function(install)
			helpers.assert_eq(table.pack(install.highest_installed("/L")), { n = 2, nil, true })
		end)
		with_world({ modes = { ["/L"] = { "directory" } } }, function(install, world)
			helpers.assert_eq(table.pack(install.highest_installed("/L")), { n = 2, nil, true }, "removed between the two reads")
			helpers.assert_eq(#world.commands, 0)
		end)
	end)

	helpers.it("falls back to a completed shell listing only", function()
		local world = folder(false, nil, true)
		world.shell = { { "Ergopti_v3.bundle\r", "Ergopti_v4.bundle\n", "Bepo_v13.bundle" }, true }
		with_world(world, function(install)
			helpers.assert_eq({ install.highest_installed("/L") }, { { name = "Ergopti_v4.bundle", version = { 4 } }, true })
			helpers.assert_eq(world.commands, { "/bin/ls -1 '/L' 2>/dev/null" })
			world.shell[2] = nil
			helpers.assert_eq(table.pack(install.highest_installed("/L")), { n = 2, nil, false })
			world.shell = nil
			helpers.assert_eq(table.pack(install.highest_installed("/L")), { n = 2, nil, false })
		end)
	end)

	helpers.it("lists a Windows development folder with its own shell", function()
		local world = folder(false)
		world.modes = { ["C:/L"] = "directory" }
		world.shell = { {}, true }
		with_world(world, function(install)
			local config = package.config
			package.config = "\\" .. config:sub(2)
			local ok, err = pcall(install.highest_installed, "C:/L")
			package.config = config
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(world.commands, { 'cmd /c dir /b /a:d "C:\\L"' })
		end)
	end)
end

--- Both layout folders: a system bundle with two layouts, a user one with another.
local function both_scopes()
	local system, user = SYSTEM:sub(1, -2), USER:sub(1, -2)
	local world = { modes = { [system] = "directory", [user] = "directory" }, entries = {
		[system] = { "A.bundle", "Loose.keylayout", "Folder" }, [user] = { "B.bundle" },
		[system .. "/A.bundle/Contents/Resources"] = { "Ergopti.keylayout", "Ergopti ANSI.keylayout", "icon.icns" },
		[user .. "/B.bundle/Contents/Resources"] = { "Bepo.keylayout" },
		[system .. "/Folder/Contents/Resources"] = { "Hidden.keylayout" },
	} }
	for _, bundle in ipairs({ system .. "/A.bundle", user .. "/B.bundle", system .. "/Folder" }) do
		for _, part in ipairs({ "", "/Contents", "/Contents/Resources" }) do world.modes[bundle .. part] = "directory" end
	end
	return world, system .. "/A.bundle", user .. "/B.bundle"
end

local ALL = { Ergopti = true, ["Ergopti ANSI"] = true, Bepo = true }

local function provided_cases()
	helpers.it("names every layout the bundles of both folders provide", function()
		with_world(both_scopes(), function(install, world)
			helpers.assert_eq(install.bundle_keylayout_names(), ALL)
			helpers.assert_eq(#world.commands, 0)
			helpers.assert_eq({ install.SYSTEM_LAYOUTS_DIR, install.USER_LAYOUTS_DIR }, { SYSTEM, USER })
		end)
		with_world({ home = false }, function(install)
			helpers.assert_eq(install.bundle_keylayout_names(), {}, "no folder provides nothing")
			helpers.assert_eq(install.USER_LAYOUTS_DIR, "~/Library/Keyboard Layouts/")
		end)
	end)

	helpers.it("does not follow a link inside a bundle", function()
		for _, part in ipairs({ "", "/Contents", "/Contents/Resources" }) do
			for _, mode in ipairs({ "link", "gone" }) do
				local world, system = both_scopes()
				world.modes[system .. part] = mode ~= "gone" and mode or nil
				with_world(world, function(install) helpers.assert_eq(install.bundle_keylayout_names(), { Bepo = true }, part) end)
			end
		end
	end)

	helpers.it("asks find when a native read is refused, and drops what that read had found", function()
		local line = "/L/C.bundle/Contents/Resources/Found.keylayout\r"
		for label, refuse in pairs({
			["a refused classification"] = function(world, system) world.modes[system .. "/Contents"] = "error" end,
			["a refused resource listing"] = function(world, system)
				world.entries[system .. "/Contents/Resources"] = false
				world.entries[SYSTEM:sub(1, -2)] = { "D.bundle", "A.bundle" }
				for _, part in ipairs({ "", "/Contents", "/Contents/Resources" }) do
					world.modes[SYSTEM .. "D.bundle" .. part] = "directory"
				end
				world.entries[SYSTEM .. "D.bundle/Contents/Resources"] = { "Partial.keylayout" }
			end,
			["a refused folder listing"] = function(world) world.entries[SYSTEM:sub(1, -2)] = false end,
			["no native attributes"] = function(world) world.hs = { fs = {} } end,
			["no native file system"] = function(world) world.hs = {} end,
			["no Hammerspoon"] = function(world) world.hs = false end,
		}) do
			local world, system = both_scopes()
			world.shell = { { line, "/L/Loose.keylayout", "/L/C.bundle/Contents/Resources/readme.txt" }, true }
			refuse(world, system)
			with_world(world, function(install, _, lines)
				local names = install.bundle_keylayout_names()
				helpers.assert_eq({ names.Found, names.Partial, names.Ergopti }, { true }, label)
				helpers.assert_eq(world.commands[1], "/usr/bin/find '" .. SYSTEM
					.. "' -maxdepth 4 -path '*.bundle/Contents/Resources/*.keylayout' 2>/dev/null", label)
				world.shell[2] = false
				if type(world.modes[system .. "/Contents"]) == "string" then helpers.assert_nil(install.bundle_keylayout_names(), label) end
				world.shell = nil
				helpers.assert_nil(install.bundle_keylayout_names(), label)
				helpers.assert_eq(Scope.count(lines, "warn"), 1, label)
			end)
		end
	end)

	helpers.it("needs no classifier to list the bundles through find", function()
		with_world({ no_classifier = true, hs = false, shell = { {}, true } }, function(install, world)
			helpers.assert_eq(install.bundle_keylayout_names(), {})
			helpers.assert_eq(#world.commands, 2, "both folders")
		end)
	end)
end

local function variant_cases()
	helpers.it("lists the declared layouts the bundle ships as regular files", function()
		local root = "/L/E.bundle"
		local function declared(name, id)
			return "<key>KLInfo_" .. name .. "</key>\n<dict>" .. (id and "<key>TISInputSourceID</key>\n<string> " .. id .. " </string>" or "")
				.. "</dict>"
		end
		local resources = root .. "/Contents/Resources/"
		with_world({ files = { [root .. "/Contents/Info.plist"] = declared("Ergopti_v2-a.b", "id.a") .. declared("NoId")
				.. declared("../escape", "id.e") .. declared("Folder", "id.f") .. declared("Absent", "id.g") .. declared("Last", "id.l") },
			modes = { [resources .. "Ergopti_v2-a.b.keylayout"] = "file", [resources .. "NoId.keylayout"] = "file",
				[resources .. "../escape.keylayout"] = "file", [resources .. "Folder.keylayout"] = "directory",
				[resources .. "Last.keylayout"] = "file" } }, function(install, world, lines)
			helpers.assert_eq(install.bundle_variants(root .. "/"), {
				{ name = "Ergopti_v2-a.b", tis_id = "id.a", keylayout = resources .. "Ergopti_v2-a.b.keylayout" },
				{ name = "Last", tis_id = "id.l", keylayout = resources .. "Last.keylayout" },
			})
			helpers.assert_eq(#lines, 0)
			world.files[root .. "/Contents/Info.plist"] = declared("NoId")
			helpers.assert_eq(install.bundle_variants(root), {})
			local whole = declared("Last", "id.l")
			for _, refused in ipairs({ { whole, "error" }, { nil, "ok" } }) do
				world.files[root .. "/Contents/Info.plist"] = refused
				helpers.assert_eq(install.bundle_variants(root), {})
			end
			helpers.assert_eq(Scope.count(lines, "warn"), 3, "each says why")
			for _, path in ipairs({ "", 0 }) do helpers.assert_eq(install.bundle_variants(path), {}) end
			helpers.assert_eq(#lines, 3)
		end)
	end)

	helpers.it("reports the bundles both folders hold, sorted, one warning each", function()
		local system, user = SYSTEM:sub(1, -2), USER:sub(1, -2)
		with_world({ modes = { [system] = "directory", [user] = "directory" }, attributes = function() return {} end, entries = {
			[system] = { "Ergopti_v1.bundle", "Ergopti_v2.bundle", "Ergopti_v3.bundle" },
			[user] = { "Ergopti_v3.bundle", "Ergopti_v4.bundle", "Ergopti_v1.bundle" },
		} }, function(install, _, lines)
			local both = { "Ergopti_v1.bundle", "Ergopti_v3.bundle" }
			helpers.assert_eq(install.duplicate_bundles(), both)
			helpers.assert_eq(Scope.count(lines, "warn"), 0)
			helpers.assert_eq(install.report_duplicate_bundles(), both)
			helpers.assert_eq(Scope.count(lines, "warn"), 2)
		end)
		local refused = { modes = { [system] = "directory" }, attributes = function() return {} end, entries = {} }
		with_world(refused, function(install)
			helpers.assert_eq(install.duplicate_bundles(), {}, "a folder that cannot be listed proves no duplicate")
		end)
	end)
end

helpers.describe("keyboard layout discovery: versions", version_cases)
helpers.describe("keyboard layout discovery: whether a path exists", existence_cases)
helpers.describe("keyboard layout discovery: the highest bundle", highest_cases)
helpers.describe("keyboard layout discovery: the layouts bundles provide", provided_cases)
helpers.describe("keyboard layout discovery: what a bundle declares", variant_cases)
