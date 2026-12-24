--- tests/unit/core/ui/engine/test_gui_stack_checks.lua

--- ==============================================================================
--- MODULE: What The Toolkit Checks Read From The Host
--- DESCRIPTION:
--- Each check of the desktop toolkit against the answers a host can give: lgi
--- absent, odd or loaded, the WebKitGTK version, a missing display, the
--- distribution of /etc/os-release and an lgi built for another Lua. What the
--- user is then told is test_gui_stack_refusal.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")

local Stack = helpers.fresh_module("core.ui.engine.gui_stack")

--- A loader answering an lgi whose require returns or raises the given result.
--- @param namespace any What the require answers; "raise" raises.
--- @param asked table|nil Receives each { name, version } required.
--- @return function load_lgi
local function loading(namespace, asked)
	return function()
		return true, { require = function(...)
			if asked then asked[#asked + 1] = { ... } end
			if namespace == "raise" then error("no typelib") end
			return namespace
		end }
	end
end

--- Loaders of an lgi that cannot be used at all.
local UNUSABLE = {
	absent = function() return false, "module 'lgi' not found" end,
	["absent with a table"] = function() return false, { require = function() return {} end } end,
	["no table"] = function() return true, "lgi" end,
	["no require"] = function() return true, {} end,
	["odd require"] = function() return true, { require = "WebKit2" } end,
}

--- Runs a body with a module answering require("lgi").
--- @param lgi any
--- @param body function
local function with_lgi(lgi, body)
	local restore = helpers.keep_loaded({ "lgi" })
	package.loaded.lgi = lgi
	local ok, err = pcall(body)
	restore()
	if not ok then error(err, 0) end
end

--- Runs a body while io.open answers only the given files and records its calls.
--- @param files table Path → content.
--- @param body function Receives opened, a list of { path, mode, reads, closed }.
local function with_files(files, body)
	local open, opened = io.open, {}
	io.open = function(path, mode)
		local entry = { path = path, mode = mode, reads = {}, closed = 0 }
		opened[#opened + 1] = entry
		if not files[path] then return nil, path .. ": No such file or directory", 2 end
		return {
			read = function(_, what) entry.reads[#entry.reads + 1] = what; return files[path] end,
			close = function() entry.closed = entry.closed + 1; return true end,
		}
	end
	local ok, err = pcall(body, opened)
	io.open = open
	if not ok then error(err, 0) end
end





-- ==========================================
-- ==========================================
-- ======= 1/ Tray and windows ==============
-- ==========================================
-- ==========================================

helpers.describe("gui_stack: the libraries that load", function()
	helpers.it("asks the tray for the missing library only when it cannot bind", function()
		local asked = 0
		local function indicator(available)
			return { is_available = function() return available end,
				missing_component = function() asked = asked + 1; return "GTK 3" end }
		end
		helpers.assert_eq(Stack.tray_missing(indicator(true)), nil)
		helpers.assert_eq(asked, 0)
		helpers.assert_eq(Stack.tray_missing(indicator(false)), "GTK 3")
	end)

	helpers.it("names the window component that does not load, and its kind", function()
		for name, load_lgi in pairs(UNUSABLE) do
			helpers.assert_eq({ Stack.windows_missing(load_lgi) }, { "lgi (Lua GObject Introspection)", "lgi" }, name)
		end
		helpers.assert_eq({ Stack.windows_missing(loading("raise")) }, { "WebKitGTK 4.1", "webkit" })
		helpers.assert_eq({ Stack.windows_missing(loading(nil)) }, { "WebKitGTK 4.1", "webkit" })
		local asked = {}
		helpers.assert_eq({ Stack.windows_missing(loading({}, asked)) }, {})
		helpers.assert_eq(asked, { { "WebKit2", "4.1" } })
	end)

	helpers.it("reads the installed WebKitGTK version, nil when it cannot", function()
		local asked = {}
		local webkit = { get_major_version = function() return 2 end, get_minor_version = function() return 44 end,
			get_micro_version = function() return 7 end }
		helpers.assert_eq(Stack.webkit_version(loading(webkit, asked)), "2.44.7")
		helpers.assert_eq(asked, { { "WebKit2", "4.1" } })
		for name, load_lgi in pairs(UNUSABLE) do helpers.assert_eq(Stack.webkit_version(load_lgi), nil, name) end
		helpers.assert_eq(Stack.webkit_version(loading("raise")), nil)
		helpers.assert_eq(Stack.webkit_version(loading({})), nil, "a WebKit without its version calls")
	end)

	helpers.it("asks the host's own lgi without a loader", function()
		local _, lgi = loading({ get_major_version = function() return 2 end, get_minor_version = function() return 1 end,
			get_micro_version = function() return 0 end })()
		with_lgi(lgi, function()
			helpers.assert_eq(Stack.windows_missing(), nil)
			helpers.assert_eq(Stack.webkit_version(), "2.1.0")
		end)
		with_lgi("half loaded", function()
			helpers.assert_eq(Stack.windows_missing(), Stack.LGI_COMPONENT)
			helpers.assert_eq(Stack.webkit_version(), nil)
		end)
	end)

	helpers.it("a display is absent only when GTK 3's own Gdk says so", function()
		local asked, display = {}, nil
		local gdk = { Display = { get_default = function() return display end } }
		local _, lgi = loading(gdk, asked)()
		helpers.assert_eq(Stack.display_absent(lgi), true)
		helpers.assert_eq(asked, { { "Gdk", "3.0" } })
		display = {}
		helpers.assert_eq(Stack.display_absent(lgi), false)
		helpers.assert_eq(Stack.display_absent({}), false, "an lgi without require")
		for name, answer in pairs({ raising = "raise", text = "Gdk", empty = {} }) do
			local _, other = loading(answer)()
			helpers.assert_eq(Stack.display_absent(other), false, name)
		end
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Distribution and other Lua ====
-- ==========================================
-- ==========================================

helpers.describe("gui_stack: the distribution", function()
	helpers.it("knows the family of each release identifier", function()
		for id, family in pairs({ arch = "arch", debian = "debian", ubuntu = "debian", fedora = "fedora", rhel = "fedora",
			centos = "fedora", suse = "suse", opensuse = "suse", ["opensuse-leap"] = "suse",
			["opensuse-tumbleweed"] = "suse", sles = "suse", alpine = "alpine", void = "void" }) do
			helpers.assert_eq(Stack.distro_family("ID=" .. id .. "\n"), family, id)
		end
	end)

	helpers.it("reads ID first, then ID_LIKE in order, quoted or not, in any case", function()
		for _, case in ipairs({
			{ "ID_LIKE=arch\nID=debian\n", "debian" }, { "ID=mine\nID_LIKE=\"fedora debian\"\n", "fedora" },
			{ "ID=mine\nID_LIKE='unknown  suse'\n", "suse" }, { "ID='Void'", "void" }, { "ID_LIKE=alpine", "alpine" },
			{ "NAME=arch\nVERSION_ID=arch\n", nil }, { "ID=\"\"\n", nil }, { "", nil }, { nil, nil }, { 12, nil },
		}) do
			helpers.assert_eq(Stack.distro_family(case[1]), case[2], tostring(case[1]))
		end
	end)
end)

helpers.describe("gui_stack: an lgi built for another Lua", function()
	helpers.it("is found wherever a distribution installs it, for every other version", function()
		for _, version in ipairs({ "5.4", "5.3", "5.2", "5.5" }) do
			for _, root in ipairs({ "/usr/lib/lua", "/usr/lib64/lua", "/usr/lib/x86_64-linux-gnu/lua", "/usr/local/lib/lua" }) do
				local wanted = root .. "/" .. version .. "/lgi/corelgilua51.so"
				helpers.assert_eq(Stack.foreign_lgi(function(path) return path == wanted end), version, wanted)
			end
		end
		helpers.assert_eq(Stack.foreign_lgi(function() return false end), nil)
		helpers.assert_eq(Stack.foreign_lgi(function(path) return path:find("5.1", 1, true) ~= nil end), nil,
			"5.1 is LuaJIT's own")
		helpers.assert_eq(Stack.foreign_lgi(function() return true end), "5.4", "the current Lua is named first")
	end)

	helpers.it("is looked for on the disk, leaving no file open", function()
		local path = "/usr/lib64/lua/5.3/lgi/corelgilua51.so"
		with_files({ [path] = "ELF" }, function(opened)
			helpers.assert_eq(Stack.foreign_lgi(), "5.3")
			local last = opened[#opened]
			helpers.assert_eq({ last.path, last.mode, last.closed }, { path, "rb", 1 })
		end)
		with_files({}, function() helpers.assert_eq(Stack.foreign_lgi(), nil) end)
	end)
end)

helpers.describe("gui_stack: the host's os-release file", function()
	--- The package a missing lgi is told with, read from the host.
	--- @return string
	local function told()
		return Stack.windows_body({ i18n = { get = function() return "{2}" end }, file_exists = function() return false end },
			Stack.LGI_COMPONENT, "lgi")
	end

	helpers.it("is /etc/os-release, else the vendor's copy, read whole and closed", function()
		for _, case in ipairs({
			{ { ["/etc/os-release"] = "ID=arch\n", ["/usr/lib/os-release"] = "ID=void\n" }, "lua51-lgi", 1 },
			{ { ["/usr/lib/os-release"] = "ID=fedora\n" }, "lua-lgi-compat", 2 },
		}) do
			with_files(case[1], function(opened)
				helpers.assert_eq(told(), case[2])
				helpers.assert_eq(#opened, case[3])
				local last = opened[#opened]
				helpers.assert_eq({ last.mode, last.reads, last.closed }, { "r", { "*a" }, 1 })
			end)
		end
		with_files({}, function() helpers.assert_eq(told(), "{2}", "no file, no package to name") end)
	end)

	helpers.it("is not read when the release is already known", function()
		with_files({ ["/etc/os-release"] = "ID=arch\n" }, function(opened)
			local body = Stack.windows_body({ os_release = "ID=debian\n", i18n = { get = function() return "{2}" end },
				file_exists = function() return false end }, Stack.LGI_COMPONENT, "lgi")
			helpers.assert_eq({ body, #opened }, { "lua-lgi", 0 })
		end)
	end)
end)
