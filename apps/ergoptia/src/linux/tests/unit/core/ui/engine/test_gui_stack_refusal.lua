--- tests/unit/core/ui/engine/test_gui_stack_refusal.lua

--- ==============================================================================
--- MODULE: What The User Is Told When The Toolkit Is Incomplete
--- DESCRIPTION:
--- The exact install command of each distribution, the words when the catalogue
--- cannot answer, the surfaces a start check reaches and the one record the tray
--- reads. How the host is read is test_gui_stack_checks.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.engine.gui_stack"
local Stack = helpers.fresh_module(MODULE)

local TITLE = "startup.linux_gui_stack_title"
local TRAY_BODY = "startup.linux_gui_stack_tray_body"
local PLAIN_BODY = "startup.linux_gui_stack_windows_body"
local PACKAGE_BODY = "startup.linux_gui_stack_windows_package_body"
local OTHER_LUA = "startup.linux_gui_stack_lgi_other_lua"

--- A catalogue whose texts show the key and the three slots.
local I18N = { get = function(key) return key .. "({1},{2},{3})" end }

--- The windows explanation over a given release.
--- @param os_release string
--- @param what string "lgi" or "webkit"
--- @param more table|nil Extra deps.
--- @return string
local function body(os_release, what, more)
	local deps = { i18n = I18N, os_release = os_release, file_exists = function() return false end }
	for key, value in pairs(more or {}) do deps[key] = value end
	return Stack.windows_body(deps, "C", what)
end





-- ==========================================
-- ==========================================
-- ======= 1/ The words =====================
-- ==========================================
-- ==========================================

helpers.describe("gui_stack: the windows explanation", function()
	helpers.it("gives each distribution its package and its command", function()
		for _, case in ipairs({
			{ "arch", "lua51-lgi", "webkit2gtk-4.1", "sudo pacman -S --needed " },
			{ "debian", "lua-lgi", "gir1.2-webkit2-4.1", "sudo apt install " },
			{ "fedora", "lua-lgi-compat", "webkit2gtk4.1", "sudo dnf install " },
			{ "suse", "luajit-lgi", "typelib-1_0-WebKit2-4_1", "sudo zypper install " },
			{ "opensuse-leap", "lua51-lgi", "typelib-1_0-WebKit2-4_1", "sudo zypper install " },
			{ "alpine", "lua5.1-lgi", "webkit2gtk-4.1", "sudo apk add " },
			{ "void", "lua51-lgi", "libwebkit2gtk41", "sudo xbps-install " },
		}) do
			for column, what in pairs({ [2] = "lgi", [3] = "webkit" }) do
				local package_name = case[column]
				helpers.assert_eq(body("ID=" .. case[1] .. "\n", what),
					PACKAGE_BODY .. "(C," .. package_name .. "," .. case[4] .. package_name .. ")", case[1] .. " " .. what)
			end
		end
	end)

	helpers.it("recognises Leap however its ID is written", function()
		for _, id in ipairs({ "opensuse-leap", '"opensuse-leap"', "'opensuse-leap'", "openSUSE-Leap" }) do
			helpers.assert_contains(body("NAME=x\nID=" .. id .. "\nVERSION_ID=15\n", "lgi"), "(C,lua51-lgi,", id)
		end
	end)

	helpers.it("says only what is missing when the distribution is unknown", function()
		helpers.assert_eq(body("ID=nixos\n", "lgi"), PLAIN_BODY .. "(C,{2},{3})")
		helpers.assert_eq(body("", "webkit"), PLAIN_BODY .. "(C,{2},{3})")
	end)

	helpers.it("explains an lgi of another Lua, for lgi only", function()
		local other = { file_exists = function() return true end }
		helpers.assert_eq(body("ID=arch\n", "lgi", other), PACKAGE_BODY
			.. "(C,lua51-lgi,sudo pacman -S --needed lua51-lgi) " .. OTHER_LUA .. "(5.4,lua51-lgi,{3})")
		helpers.assert_eq(body("ID=nixos\n", "lgi", other), PLAIN_BODY .. "(C,{2},{3}) " .. OTHER_LUA .. "(5.4,lua-lgi,{3})",
			"an unknown distribution is told Debian's name")
		helpers.assert_eq(body("ID=nixos\n", "webkit", other), PLAIN_BODY .. "(C,{2},{3})")
	end)

	helpers.it("falls back to the text's key when the catalogue cannot answer", function()
		local function told(i18n)
			return Stack.windows_body({ i18n = i18n, os_release = "", file_exists = function() return false end }, "C", "webkit")
		end
		helpers.assert_eq(told(nil), PLAIN_BODY)
		helpers.assert_eq(told({ get = function() error("no catalogue") end }), PLAIN_BODY)
		helpers.assert_eq(told({ get = function() return nil end }), PLAIN_BODY)
		helpers.assert_eq(told({ get = function() return 4 end }), PLAIN_BODY)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ The start check ===============
-- ==========================================
-- ==========================================

--- Runs one start check, every surface recorded.
--- @param options table { tray?, lgi?, webkit?, deps? }: tray the library the tray misses, lgi and
---   webkit false when they do not load, deps extra or replaced deps (false removes one).
--- @return integer|nil status
--- @return table seen { printed, sent, reported, missing, logged }
local function check(options)
	local seen = { printed = {}, sent = {}, reported = {}, missing = {}, logged = {} }
	local logger = {}
	for _, level in ipairs({ "error", "warn", "debug" }) do
		logger[level] = function(tag, text, ...)
			seen.logged[#seen.logged + 1] = { level = level, tag = tag, text = string.format(text, ...) }
		end
	end
	local deps = {
		i18n = I18N, logger = logger, os_release = "ID=arch\n", file_exists = function() return false end,
		print = function(...) seen.printed[#seen.printed + 1] = { ... } end,
		notifier = { send = function(...) seen.sent[#seen.sent + 1] = { ... } end },
		status = { report = function(...) seen.reported[#seen.reported + 1] = { ... }; return true end },
		on_windows_missing = function(...) seen.missing[#seen.missing + 1] = { ... } end,
		indicator = { is_available = function() return options.tray == nil end,
			missing_component = function() return options.tray end },
		load_lgi = function()
			if options.lgi == false then return false end
			return true, { require = function() if options.webkit == false then error("none") end; return {} end }
		end,
	}
	for key, value in pairs(options.deps or {}) do deps[key] = value or nil end
	return Stack.check_at_start(deps), seen, deps
end

helpers.describe("gui_stack: the start check", function()
	helpers.it("refuses a start without the tray on every surface left", function()
		local status, seen = check({ tray = "GTK 3", lgi = false })
		local title, told = TITLE .. "({1},{2},{3})", TRAY_BODY .. "(GTK 3,{2},{3})"
		helpers.assert_eq(status, 69)
		helpers.assert_eq(Stack.EXIT_UNAVAILABLE, 69)
		helpers.assert_eq(seen.printed, { { title }, { told } })
		helpers.assert_eq(seen.sent, { { told, { title = title, level = "error", persistent = true } } })
		helpers.assert_eq({ #seen.reported, #seen.missing }, { 0, 0 }, "the daemon stops before the windows")
		helpers.assert_eq({ #seen.logged, seen.logged[1].level, seen.logged[1].tag }, { 1, "error", MODULE })
		helpers.assert_contains(seen.logged[1].text, "GTK 3")
	end)

	helpers.it("refuses all the same when no notice can be posted", function()
		for name, notifier in pairs({ none = false, mute = {}, failing = { send = function() error("no bus") end } }) do
			local status, seen = check({ tray = "GTK 3", deps = { notifier = notifier } })
			helpers.assert_eq({ status, #seen.printed }, { 69, 2 }, name)
		end
	end)

	helpers.it("starts without windows, told once through the tray's problem list", function()
		for _, case in ipairs({ { "lgi", "lgi (Lua GObject Introspection)", "lua51-lgi" },
			{ "webkit", "WebKitGTK 4.1", "webkit2gtk-4.1" } }) do
			local what, component, package_name = case[1], case[2], case[3]
			local status, seen, deps = check({ [what] = false })
			local title = TITLE .. "({1},{2},{3})"
			local told = PACKAGE_BODY .. "(" .. component .. "," .. package_name .. ",sudo pacman -S --needed " .. package_name .. ")"
			helpers.assert_eq(status, nil, what)
			helpers.assert_eq(seen.printed, { { title }, { told } }, what)
			helpers.assert_eq(#seen.reported, 1, what)
			helpers.assert_eq(seen.reported[1][1], { code = "windows_" .. what, title = title, body = told }, what)
			helpers.assert_true(rawequal(seen.reported[1][2].notifier, deps.notifier), "the problem list posts the notice")
			helpers.assert_eq(#seen.sent, 0, "never a second notice")
			helpers.assert_eq(seen.missing, { { component } }, what)
			helpers.assert_eq({ #seen.logged, seen.logged[1].level, seen.logged[1].tag }, { 1, "warn", MODULE })
			helpers.assert_contains(seen.logged[1].text, component)
		end
	end)

	helpers.it("needs nobody listening for the missing windows", function()
		local status, seen = check({ lgi = false, deps = { on_windows_missing = false } })
		helpers.assert_eq({ status, #seen.reported }, { nil, 1 })
	end)

	helpers.it("tells the user nothing when all of it loads", function()
		local status, seen = check({})
		helpers.assert_eq(status, nil)
		helpers.assert_eq({ #seen.printed, #seen.sent, #seen.reported, #seen.missing }, { 0, 0, 0, 0 })
		helpers.assert_eq({ #seen.logged, seen.logged[1].level }, { 1, "debug" })
		helpers.assert_contains(seen.logged[1].text, "WebKitGTK 4.1")
	end)

	helpers.it("uses the daemon's own tray, problem list, log and output by default", function()
		local restore = helpers.keep_loaded({ "tray.adapters.appindicator", "core.ui.engine.component_status",
			"core.logger.engine.shim" })
		local print_before, printed, reported, warned = print, {}, {}, 0
		local missing = nil
		local ok, err = pcall(function()
			package.loaded["tray.adapters.appindicator"] = { is_available = function() return missing == nil end,
				missing_component = function() return missing end }
			package.loaded["core.ui.engine.component_status"] = { report = function(entry) reported[#reported + 1] = entry.code end }
			local logger = helpers.make_logger_stub()
			logger.warn = function() warned = warned + 1 end
			package.loaded["core.logger.engine.shim"] = logger
			print = function(line) printed[#printed + 1] = line end
			local own = { print = false, status = false, indicator = false, logger = false }
			local windows = check({ lgi = false, deps = own })
			missing = "GTK 3"
			local tray = check({ deps = own })
			print = print_before
			helpers.assert_eq({ windows, tray }, { nil, 69 })
		end)
		print = print_before
		restore()
		if not ok then error(err, 0) end
		helpers.assert_eq(#printed, 4, "a title and a body each time")
		helpers.assert_eq(reported, { "windows_lgi" })
		helpers.assert_eq(warned, 1)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ The tray record ===============
-- ==========================================
-- ==========================================

helpers.describe("gui_stack: the recorded missing component", function()
	helpers.it("is set once, from the two window components, and forgotten on reset", function()
		for _, component in ipairs({ Stack.LGI_COMPONENT, Stack.WEBKIT_COMPONENT }) do
			helpers.assert_eq(Stack.recorded_windows_missing(), nil)
			Stack.record_windows_missing(component)
			helpers.assert_eq(Stack.recorded_windows_missing(), component)
			local ok, err = pcall(function() Stack.record_windows_missing(Stack.LGI_COMPONENT) end)
			helpers.assert_eq(ok, false, "a second record is refused")
			helpers.assert_contains(tostring(err), "test_gui_stack_refusal.lua:")
			helpers.assert_contains(tostring(err), "already recorded")
			helpers.assert_eq(Stack.recorded_windows_missing(), component)
			Stack._reset_recorded_windows_missing_for_test()
		end
		helpers.assert_eq(Stack.recorded_windows_missing(), nil)
	end)

	helpers.it("refuses any other component, blaming the caller", function()
		for _, component in ipairs({ "GTK 3", "", false }) do
			local ok, err = pcall(function() Stack.record_windows_missing(component) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "test_gui_stack_refusal.lua:")
			helpers.assert_contains(tostring(err), "unknown component " .. tostring(component))
			helpers.assert_eq(Stack.recorded_windows_missing(), nil)
		end
	end)
end)
