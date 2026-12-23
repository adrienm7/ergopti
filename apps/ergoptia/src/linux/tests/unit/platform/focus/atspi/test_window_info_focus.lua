--- tests/unit/platform/focus/atspi/test_window_info_focus.lua

--- ==============================================================================
--- MODULE: WindowInfo — which window has focus
--- DESCRIPTION:
--- The focused-window query, driven per display server through the shell seam,
--- with the tools' real output as fixtures.
---
--- WHY THIS REPLACED WHAT WAS HERE:
--- The previous suite asserted that getFocused() returns a table with four
--- non-nil fields, that it does so twice, and that it does so a hundred times. It
--- passed against an implementation that returned four empty strings forever,
--- which is exactly what the adapter did on every Wayland session in existence —
--- its docstring promised a swaymsg fallback and its body contained an xdotool
--- call and a TODO. A test that cannot tell "answered" from "gave up" is not
--- coverage of a query.
---
--- WHAT IS ACTUALLY AT STAKE:
--- This identity gates password-field suppression and every per-application
--- rule. A wrong answer applies the wrong rules; an empty one applies none. So
--- every case below names the value it expects, and the empty answers are
--- asserted as deliberate outcomes of a stated situation rather than as the
--- absence of a crash.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Real `swaymsg -t get_tree` shape, cut to the nodes the walk visits: a nested
-- container tree with the focused leaf several levels down, one unfocused
-- sibling, and one floating node — the three shapes the walk has to handle.
local SWAY_TREE = [[
{"type":"root","name":"root","focused":false,"nodes":[
  {"type":"output","name":"HDMI-1","focused":false,"nodes":[
    {"type":"workspace","name":"1","focused":false,
     "nodes":[
       {"type":"con","name":"vim","app_id":"foot","pid":4242,"focused":false},
       {"type":"con","name":"Ergopti — Mozilla Firefox","app_id":"firefox","pid":1337,"focused":true}
     ],
     "floating_nodes":[
       {"type":"floating_con","name":"Calculator","app_id":"gnome-calculator","pid":99,"focused":false}
     ]}
  ]}
]}
]]

local HYPRLAND_WINDOW = [[
{"address":"0x55","class":"kitty","title":"nvim ~/src","pid":2468}
]]

local NIRI_WINDOW = [[
{"id":7,"app_id":"org.gnome.Nautilus","title":"Documents","pid":31337}
]]

--- Installs a shell seam answering from a table of command patterns.
---
--- Matching on a pattern rather than replaying a fixed list, because the adapter
--- probes for binaries before it queries them: a positional script would silently
--- feed a probe's answer to a query the moment the probe order changed.
--- @param routes table Array of { pattern, reply } — reply is a string or boolean.
--- @return table log Commands in the order they were run.
local function stub_shell(routes)
	local Shell = helpers.load_module("core.process.adapters.shell_runner")
	local log = {}
	-- A `command -v '<tool>'` route declares whether the trusted resolver finds
	-- the tool; an unrouted tool is absent, the honest default.
	local present = {}
	for _, route in ipairs(routes) do
		local tool = route[1]:match("^command %-v '([^']+)'$")
		if tool then present[tool] = route[2] == true end
	end
	-- log.probed records each tool the resolver is asked about.
	log.probed = {}
	require("core.process.engine.system_commands")._set_available(function(name)
		log.probed[name] = true
		return present[name]
	end)
	Shell._set_runner(function(cmd)
		log[#log + 1] = cmd
		for _, route in ipairs(routes) do
			if cmd:find(route[1], 1, true) then return route[2] end
		end
		-- An unrouted query answers nothing, as a tool that is not installed.
		return ""
	end)
	return log
end

--- Loads window_info with a forced display server and a stubbed shell.
--- @param kind string DisplayServer constant.
--- @param desktop string|nil
--- @param routes table Shell routes.
--- @return table wi, table log
local function under(kind, desktop, routes)
	local ds = helpers.load_module("core.ui.engine.display_server")
	ds._set_for_test(kind, desktop or "")
	package.loaded["core.ui.engine.display_server"] = ds
	local log = stub_shell(routes)
	local wi = helpers.load_module("platform.focus.window_info")
	wi._reset_state()
	return wi, log
end

--- Drops the shell seam so a later module never inherits it.
local function restore()
	local Shell = helpers.load_module("core.process.adapters.shell_runner")
	Shell._reset_runner()
	require("core.process.engine.system_commands")._set_available(nil)
end





-- =================================================================
-- =================================================================
-- ======= 1/ X11 ==================================================
-- =================================================================
-- =================================================================

helpers.describe("window_info: X11", function()

	helpers.it("(linux-focus-coherent-poll) retains one window's metadata and identity while focus changes", function()
		local shell = helpers.load_module("core.process.adapters.shell_runner")
		local display = helpers.load_module("core.ui.engine.display_server")
		display._set_for_test(display.X11, "coherent focus fixture")
		local queries, id = 0, "1"
		shell._set_runner(function(command)
			if command:find("getactivewindow", 1, true) then
				queries = queries + 1
				local captured = id
				id = "2"
				return captured .. "\n"
			end
			if command:find("getwindowname '1'", 1, true) then return "Private window\n" end
			if command:find("getwindowname '2'", 1, true) then return "Public window\n" end
			if command:find("getwindowpid", 1, true) then return "1337\n" end
			if command:find("/proc/1337/comm", 1, true) then return "browser\n" end
			return ""
		end)
		local ok, failure = pcall(function()
			local window = helpers.load_module("platform.focus.window_info")
			local metadata, identity = window.focused_snapshot()
			helpers.assert_eq(metadata, { appId = "browser", windowTitle = "Private window", bundleId = "", executablePath = "" })
			helpers.assert_eq(identity, "x11:1337:1")
			helpers.assert_eq(queries, 1, "the snapshot must not mix a later window with the first title")
			local current = window.focused_identity()
			helpers.assert_eq(current, "x11:1337:2", "asynchronous output must query fresh focus after an earlier snapshot")
			helpers.assert_eq(queries, 2)
		end)
		restore()
		helpers.assert_true(ok, tostring(failure))
	end)

	helpers.it("(linux-focus-window-identity) distinguishes identically titled windows of one process", function()
		local id = "0x1"
		local Shell = helpers.load_module("core.process.adapters.shell_runner")
		local ds = helpers.load_module("core.ui.engine.display_server")
		ds._set_for_test("x11", "xfce")
		package.loaded["core.ui.engine.display_server"] = ds
		Shell._set_runner(function(cmd)
			if cmd:find("getwindowname", 1, true) then return "Untitled\n" end
			if cmd:find("getwindowpid", 1, true) then return "1337\n" end
			if cmd:find("/proc/1337/comm", 1, true) then return "firefox\n" end
			if cmd:find("/usr/bin/xdotool getactivewindow 2", 1, true) then return id .. "\n" end
			return ""
		end)
		local wi = helpers.load_module("platform.focus.window_info")
		local original = wi.focused_identity()
		id = "0x2"
		local switched = wi.focused_identity()
		id = "0x1"
		local restored = wi.focused_identity()
		restore()
		helpers.assert_eq(original, "x11:1337:0x1")
		helpers.assert_eq(switched, "x11:1337:0x2")
		helpers.assert_eq(restored, original, "returning to the original window preserves its identity")
	end)

	helpers.it("(linux-focus-window-identity) distinguishes applications with the same window title", function()
		local id, comm = "0x1", "firefox"
		local Shell = helpers.load_module("core.process.adapters.shell_runner")
		local ds = helpers.load_module("core.ui.engine.display_server")
		ds._set_for_test("x11", "xfce")
		package.loaded["core.ui.engine.display_server"] = ds
		Shell._set_runner(function(cmd)
			if cmd:find("getwindowname", 1, true) then return "Untitled\n" end
			if cmd:find("getwindowpid", 1, true) then return "1337\n" end
			if cmd:find("/proc/1337/comm", 1, true) then return comm .. "\n" end
			if cmd:find("/usr/bin/xdotool getactivewindow 2", 1, true) then return id .. "\n" end
			return ""
		end)
		local wi = helpers.load_module("platform.focus.window_info")
		helpers.assert_eq(wi.getFocused().appId, "firefox")
		id, comm = "0x2", "keepassxc"
		local second = wi.getFocused()
		restore()
		helpers.assert_eq(second.windowTitle, "Untitled")
		helpers.assert_eq(second.appId, "keepassxc",
			"a title shared by two applications cannot identify the focused process")
	end)

	helpers.it("(linux-focus-window-identity) retries an unavailable process identity", function()
		local comm = ""
		local Shell = helpers.load_module("core.process.adapters.shell_runner")
		local ds = helpers.load_module("core.ui.engine.display_server")
		ds._set_for_test("x11", "xfce")
		package.loaded["core.ui.engine.display_server"] = ds
		Shell._set_runner(function(cmd)
			if cmd:find("getwindowname", 1, true) then return "Untitled\n" end
			if cmd:find("getwindowpid", 1, true) then return "1337\n" end
			if cmd:find("/proc/1337/comm", 1, true) then return comm end
			if cmd:find("/usr/bin/xdotool getactivewindow 2", 1, true) then return "0x1\n" end
			return ""
		end)
		local wi = helpers.load_module("platform.focus.window_info")
		helpers.assert_eq(wi.getFocused().appId, "")
		comm = "firefox\n"
		local recovered = wi.getFocused()
		restore()
		helpers.assert_eq(recovered.appId, "firefox",
			"a transient process query failure must not poison an unchanged window's identity")
	end)

	helpers.it("reports the title and the owning process", function()
		local wi = under("x11", "xfce", {
			{ "/usr/bin/xdotool getwindowname", "Ergopti — Mozilla Firefox\n" },
			{ "getwindowpid", "1337\n" },
			{ "/proc/1337/comm", "firefox\n" },
			{ "/usr/bin/xdotool getactivewindow 2", "0x3400007\n" },
		})
		local info = wi.getFocused()
		helpers.assert_eq(info.windowTitle, "Ergopti — Mozilla Firefox",
			"the title is what the private-window rule is matched against")
		helpers.assert_eq(info.appId, "firefox",
			"the identity is the process name, which is what stored keystroke "
				.. "attribution and every per-app rule already use")
		restore()
	end)

	helpers.it("avoids repeated process lookups while the focus does not change", function()
		local wi, log = under("x11", "xfce", {
			{ "/usr/bin/xdotool getwindowname", "Same Window\n" },
			{ "getwindowpid", "1337\n" },
			{ "/proc/1337/comm", "firefox\n" },
			{ "/usr/bin/xdotool getactivewindow 2", "0x3400007\n" },
		})
		wi.getFocused()
		local after_first = #log
		for _ = 1, 5 do wi.getFocused() end
		-- The fallback must refresh the PID as well: the X server may recycle
		-- an ID while another process opens a window with the same title.
		helpers.assert_eq(#log - after_first, 15,
			"an unchanged window needs its ID, title and PID probes, got "
				.. tostring(#log - after_first) .. " for five calls")
		restore()
	end)

	helpers.it("(linux-focus-reused-xid) detects a new owner in the xdotool fallback", function()
		local Shell = helpers.load_module("core.process.adapters.shell_runner")
		local ds = helpers.load_module("core.ui.engine.display_server")
		ds._set_for_test("x11", "xfce")
		package.loaded["core.ui.engine.display_server"] = ds
		local previous = package.loaded["platform.focus.x11_focus"]
		package.loaded["platform.focus.x11_focus"] = { has_transport = function() return false end }
		local pid = 101
		Shell._set_runner(function(command)
			if command:find("getactivewindow", 1, true) then return "0x100\n" end
			if command:find("getwindowname", 1, true) then return "Documents\n" end
			if command:find("getwindowpid", 1, true) then return tostring(pid) .. "\n" end
			if command:find("/proc/101/comm", 1, true) then return "first-app\n" end
			if command:find("/proc/202/comm", 1, true) then return "second-app\n" end
			return ""
		end)
		local ok, err = pcall(function()
			local window = helpers.load_module("platform.focus.window_info")
			window._reset_state()
			helpers.assert_eq(window.getFocused().appId, "first-app")
			pid = 202
			helpers.assert_eq(window.getFocused().appId, "second-app")
		end)
		package.loaded["platform.focus.x11_focus"] = previous
		restore()
		assert(ok, err)
	end)

	helpers.it("re-resolves the identity when the title changes", function()
		local title = "First Window"
		local Shell = helpers.load_module("core.process.adapters.shell_runner")
		local ds = helpers.load_module("core.ui.engine.display_server")
		ds._set_for_test("x11", "xfce")
		package.loaded["core.ui.engine.display_server"] = ds
		local comm = "firefox"
		Shell._set_runner(function(cmd)
			if cmd:find("/usr/bin/xdotool getwindowname", 1, true) then return title .. "\n" end
			if cmd:find("getwindowpid", 1, true) then return "1337\n" end
			if cmd:find("/proc/1337/comm", 1, true) then return comm .. "\n" end
			if cmd:find("/usr/bin/xdotool getactivewindow 2", 1, true) then return "0x1\n" end
			return ""
		end)
		local wi = helpers.load_module("platform.focus.window_info")
		wi._reset_state()

		helpers.assert_eq(wi.getFocused().appId, "firefox", "first window resolves")
		title, comm = "A Terminal", "foot"
		helpers.assert_eq(wi.getFocused().appId, "foot",
			"a changed title must invalidate the cached identity — otherwise the "
				.. "first application of the session owns every keystroke that follows")
		restore()
	end)

	helpers.it("(linux-focus-reused-xid) resolves the new owner when an XID and title are reused", function()
		local previous = package.loaded["platform.focus.x11_focus"]
		local pid = 101
		package.loaded["platform.focus.x11_focus"] = {
			has_transport = function() return true end,
			query = function() return "0x100", "Documents", pid end,
			-- No WM_CLASS: the identity falls back to the process name (ADD-3).
			window_class = function() return nil end,
		}
		local ok, err = pcall(function()
			local window = under("x11", "xfce", {
				{ "/proc/101/comm", "first-app\n" },
				{ "/proc/202/comm", "second-app\n" },
			})
			local first, identity = window.focused_snapshot()
			helpers.assert_eq(first.appId, "first-app")
			helpers.assert_eq(identity, "x11:101:0x100")
			pid = 202
			local second, next_identity = window.focused_snapshot()
			helpers.assert_eq(second.appId, "second-app")
			helpers.assert_eq(next_identity, "x11:202:0x100")
			pid = nil
			local unknown = window.focused_snapshot()
			helpers.assert_eq(unknown.appId, "", "a missing native PID cannot inherit the former owner")
		end)
		package.loaded["platform.focus.x11_focus"] = previous
		restore()
		assert(ok, err)
	end)

	helpers.it("answers empty when there is no focused window", function()
		local wi = under("x11", "xfce", {
			{ "/usr/bin/xdotool getwindowname", "" },
		})
		local info = wi.getFocused()
		helpers.assert_eq(info.windowTitle, "", "no window means no title")
		helpers.assert_eq(info.appId, "",
			"and no identity — an empty appId must mean unknown, never a real app")
		restore()
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 2/ Wayland compositors ==================================
-- =================================================================
-- =================================================================

helpers.describe("window_info: Wayland", function()

	for _, backend in ipairs({ "sway", "hyprland", "niri" }) do
		helpers.it("(linux-focus-command-exit) rejects failed " .. backend .. " client output", function()
			local executable = assert(arg and arg[-1], "the current interpreter must be identifiable")
			local quote = require("core.text.engine.utils_core").shell_quote
			local fixture = helpers.driver_root() .. "/tests/hardware/core/run_wayland_query_exit.lua"
			local status = os.execute(quote(executable) .. " " .. quote(fixture) .. " " .. quote(helpers.driver_root()) .. " " .. quote(backend))
			helpers.assert_true(status == true or status == 0,
				"actual compositor status must authorize metadata while preserving successful fallback")
		end)
	end


	helpers.it("(linux-focus-native-query-error) refuses unexpected compositor errors before accessible fallback", function()
		local name = "hotstrings.adapters.user_hotstring_destination"
		local saved, captures = package.loaded[name], 0
		package.loaded[name] = {
			capture_current = function()
				captures = captures + 1
				return { bus = ":1.42", path = "/controlled-fallback" }
			end,
		}
		local ok, failure = pcall(function()
			local window = under("wayland", "sway", { { "command -v 'swaymsg'", true } })
			require("core.process.adapters.shell_runner")._set_runner(function() error("controlled unexpected compositor query error") end)
			helpers.assert_nil(window.focused_identity(), "an unexpected native query failure cannot authorize output through a different lookup")
			helpers.assert_eq(captures, 0)
			local metadata, identity = window.focused_snapshot()
			helpers.assert_eq(metadata, { appId = "", windowTitle = "", bundleId = "", executablePath = "" })
			helpers.assert_nil(identity)
			helpers.assert_eq(captures, 0, "periodic snapshot errors also remain free of accessible fallback")
		end)
		package.loaded[name] = saved
		restore()
		helpers.assert_true(ok, tostring(failure))
	end)

	helpers.it("(linux-focus-coherent-poll) reserves accessible focus lookup for fresh native targeting", function()
		local name = "hotstrings.adapters.user_hotstring_destination"
		local saved, captures = package.loaded[name], 0
		local saved_lifecycle = package.loaded["core.process.adapters.lifecycle"]
		package.loaded[name] = {
			capture_current = function()
				captures = captures + 1
				return { bus = ":1.42", path = "/control/" .. captures }
			end,
		}
		local ok, failure = pcall(function()
			local window = under("wayland", "GNOME", {})
			helpers.assert_eq(window.getFocused(), { appId = "", windowTitle = "", bundleId = "", executablePath = "" })
			helpers.assert_eq(captures, 0, "metadata consumers must not acquire an unnecessary accessible destination")
			local metadata, identity = window.focused_snapshot()
			helpers.assert_eq(metadata.appId, "")
			helpers.assert_nil(identity, "unsupported compositors retain unknown native identity during metadata polling")
			local lifecycle = helpers.load_module("core.process.adapters.lifecycle")
			lifecycle.start()
			for tick = 1, 5 do lifecycle.tick(tick) end
			lifecycle.stop()
			helpers.assert_eq(captures, 0, "periodic lifecycle polling must not spawn an additional accessible helper")
			helpers.assert_eq(window.focused_identity(), "atspi::1.42:/control/1")
			helpers.assert_eq(window.focused_identity(), "atspi::1.42:/control/2", "asynchronous targeting cannot reuse a previous accessible snapshot")
			helpers.assert_eq(captures, 2)
		end)
		package.loaded[name] = saved
		package.loaded["core.process.adapters.lifecycle"] = saved_lifecycle
		restore()
		helpers.assert_true(ok, tostring(failure))
	end)

	for _, case in ipairs({
		{ desktop = "sway", probe = "command -v 'swaymsg'", query = "swaymsg -t get_tree",
			payload = '{"focused":true,"id":7,"pid":1337,"name":"Untitled","app_id":"editor"}', identity = "sway:1337:7" },
		{ desktop = "Hyprland", probe = "command -v 'hyprctl'", query = "hyprctl activewindow",
			payload = '{"address":"0x55","pid":1337,"title":"Untitled","class":"editor"}', identity = "hyprland:1337:0x55" },
		{ desktop = "niri", probe = "command -v 'niri'", query = "niri msg",
			payload = '{"id":7,"title":"Untitled","app_id":"editor"}', identity = "niri::7" },
	}) do
		helpers.it("(linux-focus-window-identity) reads native identity from " .. case.desktop, function()
			local wi = under("wayland", case.desktop, { { case.probe, true }, { case.query, case.payload } })
			local identity = wi.focused_identity()
			restore()
			helpers.assert_eq(identity, case.identity)
		end)
	end

	-- lswt -j on a wlr-foreign-toplevel compositor (labwc, Wayfire, river).
	local LSWT = '{"supported-data":{"title":true,"app-id":true,"identifier":true,"activated":true},'
		.. '"toplevels":[{"title":"Terminal","app-id":"foot","identifier":"a1","activated":false},'
		.. '{"title":"Untitled","app-id":"editor","identifier":"b2","activated":true}]}'

	helpers.it("(linux-wayland-wlr-toplevel) reads the activated toplevel through lswt", function()
		local wi = under("wayland", "labwc", { { "command -v 'lswt'", true }, { "lswt -j", LSWT } })
		local info = wi.getFocused()
		helpers.assert_eq(info.appId, "editor")
		helpers.assert_eq(info.windowTitle, "Untitled")
		helpers.assert_eq(wi.focused_identity(), "wlr-toplevel::b2")
		restore()
	end)

	helpers.it("(linux-wayland-wlr-toplevel) names no focus without activation state or with two activated", function()
		for _, payload in ipairs({
			(LSWT:gsub('"activated":true}', '"activated":false}', 1)),
			(LSWT:gsub('"activated":false', '"activated":true')),
			'{"supported-data":{"title":true,"app-id":true,"activated":false},'
				.. '"toplevels":[{"title":"Untitled","app-id":"editor","activated":true}]}',
		}) do
			local wi = under("wayland", "labwc", { { "command -v 'lswt'", true }, { "lswt -j", payload } })
			helpers.assert_eq(wi.getFocused().appId, "", payload)
			restore()
		end
	end)

	helpers.it("(linux-focus-window-identity) refuses unknown compositor window identity", function()
		local wi = under("wayland", "GNOME", {})
		local identity = wi.focused_identity()
		restore()
		helpers.assert_eq(identity, nil, "application metadata cannot replace a native window identity")
	end)

	helpers.it("(linux-focus-window-identity) rejects Hyprland's no-active-window sentinel", function()
		local wi = under("wayland", "Hyprland", {
			{ "command -v 'hyprctl'", true },
			{ "hyprctl activewindow", '{"address":"0x0","pid":0,"title":"","class":""}' },
		})
		local identity = wi.focused_identity()
		restore()
		helpers.assert_eq(identity, nil, "a compositor sentinel does not name an output target")
	end)

	helpers.it("walks the sway tree to the focused leaf", function()
		local wi = under("wayland", "sway", {
			{ "command -v 'swaymsg'", true },
			{ "swaymsg -t get_tree", SWAY_TREE },
		})
		local info = wi.getFocused()
		-- The focused node is three levels down, after an unfocused sibling. A walk
		-- that stopped at the first container, or that took the first leaf, would
		-- return "vim"/"foot" and be wrong in a way that still looks like an answer.
		helpers.assert_eq(info.windowTitle, "Ergopti — Mozilla Firefox",
			"the focused leaf, not the first one")
		helpers.assert_eq(info.appId, "firefox", "app_id is the Wayland-native identity")
		restore()
	end)

	helpers.it("(linux-wayland-null-focus) uses XWayland class when sway app_id is null", function()
		local tree = '{"focused":true,"id":7,"pid":4321,"name":"Editor",'
			.. '"app_id":null,"window_properties":{"class":"editor"}}'
		local wi = under("wayland", "sway", {
			{ "command -v 'swaymsg'", true }, { "swaymsg -t get_tree", tree },
		})
		helpers.assert_eq(wi.getFocused().appId, "editor")
		helpers.assert_eq(wi.getFocused().appId, "editor", "repeated polls cannot manufacture new identities")
		restore()
	end)

	helpers.it("(linux-wayland-null-focus) resolves a null niri app_id from its process", function()
		local wi = under("wayland", "niri", {
			{ "command -v 'niri'", true },
			{ "niri msg --json", '{"id":7,"pid":4321,"title":null,"app_id":null}' },
			{ "/proc/4321/comm", "editor\n" },
		})
		local info = wi.getFocused()
		helpers.assert_eq(info.appId, "editor")
		helpers.assert_eq(info.windowTitle, "")
		restore()
	end)

	helpers.it("(linux-wayland-null-focus) resolves a null Hyprland class from its process", function()
		local wi = under("wayland", "Hyprland", {
			{ "command -v 'hyprctl'", true },
			{ "hyprctl activewindow", '{"address":"0x123","pid":4321,"title":null,"class":null}' },
			{ "/proc/4321/comm", "editor\n" },
		})
		local info = wi.getFocused()
		helpers.assert_eq(info.appId, "editor")
		helpers.assert_eq(info.windowTitle, "")
		restore()
	end)

	helpers.it("(linux-wayland-null-focus) does not query procfs for a null PID", function()
		local wi, log = under("wayland", "niri", {
			{ "command -v 'niri'", true },
			{ "niri msg --json", '{"id":7,"pid":null,"title":null,"app_id":null}' },
		})
		helpers.assert_eq(wi.getFocused().appId, "")
		for _, command in ipairs(log) do
			helpers.assert_true(not command:find("/proc/", 1, true), "null is not a process identifier")
		end
		restore()
	end)

	helpers.it("does not stop at an unfocused floating window", function()
		local wi = under("wayland", "sway", {
			{ "command -v 'swaymsg'", true },
			{ "swaymsg -t get_tree", SWAY_TREE },
		})
		helpers.assert_true(wi.getFocused().appId ~= "gnome-calculator",
			"floating nodes are searched, not preferred")
		restore()
	end)

	helpers.it("reads Hyprland", function()
		local wi = under("wayland", "Hyprland", {
			{ "command -v 'swaymsg'", false },
			{ "command -v 'hyprctl'", true },
			{ "hyprctl activewindow", HYPRLAND_WINDOW },
		})
		local info = wi.getFocused()
		helpers.assert_eq(info.appId, "kitty", "Hyprland calls the identity `class`")
		helpers.assert_eq(info.windowTitle, "nvim ~/src", "and the title `title`")
		restore()
	end)

	helpers.it("reads niri", function()
		local wi = under("wayland", "niri", {
			{ "command -v 'swaymsg'", false },
			{ "command -v 'hyprctl'", false },
			{ "command -v 'niri'", true },
			{ "niri msg", NIRI_WINDOW },
		})
		local info = wi.getFocused()
		helpers.assert_eq(info.appId, "org.gnome.Nautilus", "niri reports app_id")
		helpers.assert_eq(info.windowTitle, "Documents", "and title")
		restore()
	end)

	helpers.it("runs no compositor query whose client binary is absent", function()
		-- Each query probes its own client by name: swaymsg, hyprctl, niri and
		-- lswt are absent from most desktops, and a spawn of a missing one is
		-- wasted work.
		local wi, log = under("wayland", "sway", {})
		wi.getFocused()
		for _, command in ipairs(log) do
			for _, query in ipairs({ "swaymsg -t", "hyprctl activewindow", "niri msg", "lswt -j" }) do
				helpers.assert_true(not command:find(query, 1, true), "an absent client was queried: " .. command)
			end
		end
		local probes = {}
		for _, binary in ipairs({ "swaymsg", "hyprctl", "niri", "lswt" }) do probes[binary] = log.probed[binary] end
		helpers.assert_eq(probes, { swaymsg = true, hyprctl = true, niri = true, lswt = true },
			"every Wayland client is probed before its query")
		restore()
	end)

	helpers.it("answers empty on a compositor with no query interface", function()
		local wi = under("wayland", "GNOME", {})
		local info = wi.getFocused()
		-- GNOME removed Shell.Eval in 41 and KDE exposes no equivalent. There is
		-- nothing to fall back to, and XWayland would answer for X11 clients only —
		-- so per-app rules would work in half a desktop, which reads as flaky
		-- rather than as unsupported.
		helpers.assert_eq(info.appId, "",
			"an unsupported compositor must produce no identity rather than a partial one")
		helpers.assert_eq(info.windowTitle, "", "and no title")
		helpers.assert_eq(type(info), "table", "and still a full WindowInfo table")
		restore()
	end)

	helpers.it("never reaches for xdotool on a Wayland session", function()
		local wi, log = under("wayland", "GNOME", {})
		wi.getFocused()
		for _, cmd in ipairs(log) do
			helpers.assert_true(cmd:find("xdotool", 1, true) == nil,
				"/usr/bin/xdotool under Wayland answers for XWayland clients only, so it would "
					.. "identify some windows and not others: " .. cmd)
		end
		restore()
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 3/ No display server at all =============================
-- =================================================================
-- =================================================================

helpers.describe("window_info: no session", function()

	helpers.it("asks nothing when there is no display server", function()
		local wi, log = under("unknown", "", {})
		local info = wi.getFocused()
		helpers.assert_eq(info.appId, "", "a TTY service has no focused window")
		helpers.assert_eq(#log, 0,
			"and must not spawn a probe to discover that; this runs on the focus poll")
		restore()
	end)

	helpers.it("returns an empty list from getAll rather than nil", function()
		local wi = under("unknown", "", {})
		local all = wi.getAll()
		helpers.assert_eq(type(all), "table", "the caller iterates the result")
		helpers.assert_eq(#all, 0, "and there is nothing to iterate")
		restore()
	end)

end)

helpers.describe("window_info: native privacy context", function()
	for _, scenario in ipairs({ "admitted", "other field", "other app", "other role", "unknown" }) do
		helpers.it("(focus-context-join) unsupported compositor context " .. scenario, function()
			local previous = package.loaded["platform.focus.atspi_focus"]
			local called, detail = pcall(function()
				local receipt = { bus = ":1.8", path = "/owned/field", role = 61 }
				local reads = 0
				package.loaded["platform.focus.atspi_focus"] = { get_context_snapshot = function()
					reads = reads + 1
					if scenario == "unknown" then return nil, false end
					return { native_bus_name = scenario == "other app" and ":1.9" or receipt.bus,
						native_object_path = scenario == "other field" and "/other/field" or receipt.path,
						role = scenario == "other role" and 40 or receipt.role,
						app_id = "owned-native-process", window_title = "Owned native frame",
						window_bus_name = receipt.bus, window_object_path = "/owned/frame" }, true
				end }
				local wi = under("wayland", "GNOME", {})
				local context = wi.focused_privacy_context(receipt)
				helpers.assert_eq(reads, 1)
				if scenario == "admitted" then
					helpers.assert_eq(context.app_id, "owned-native-process")
					helpers.assert_eq(context.title, "Owned native frame")
					helpers.assert_eq(context.native_identity, "atspi::1.8:/owned/frame")
				else helpers.assert_eq(context, nil, "context belongs to the exact native field receipt") end
			end)
			package.loaded["platform.focus.atspi_focus"] = previous
			restore()
			if not called then error(detail, 0) end
		end)
	end
end)

helpers.describe("window_info: compositor privacy context binding", function()
	for _, scenario in ipairs({ "matched", "different PID", "different title", "missing PID" }) do
		helpers.it("(focus-context-join) compositor class requires native frame binding: " .. scenario, function()
			local previous = package.loaded["platform.focus.atspi_focus"]
			local wi, original_snapshot
			local called, detail = pcall(function()
				package.loaded["platform.focus.atspi_focus"] = { get_context_snapshot = function()
					return { native_bus_name = ":1.8", native_object_path = "/owned/field", role = 61,
						process_id = 123, app_id = "bitwarden", window_title = "Owned private frame",
						window_bus_name = ":1.8", window_object_path = "/owned/frame" }, true
				end }
				wi = under("unknown", "", {})
				original_snapshot = wi.focused_process_snapshot
				wi.focused_process_snapshot = function()
					local pid = scenario == "different PID" and 456 or 123
					if scenario == "missing PID" then pid = nil end
					return { appId = "compositor-class", windowTitle = scenario == "different title" and "Other frame" or "Owned private frame" }, "native-window", pid
				end
				local context = wi.focused_privacy_context({ bus = ":1.8", path = "/owned/field", role = 61 })
				if scenario == "matched" then
					helpers.assert_eq(context.app_id, "compositor-class")
					helpers.assert_eq(context.native_identity, "native-window")
				else
					helpers.assert_eq(context.app_id, "bitwarden", "unrelated compositor metadata cannot override protected native owner")
					helpers.assert_eq(context.native_identity, "atspi::1.8:/owned/frame")
				end
			end)
			if wi then wi.focused_process_snapshot = original_snapshot end
			package.loaded["platform.focus.atspi_focus"] = previous
			restore()
			if not called then error(detail, 0) end
		end)
	end
end)




-- =================================================================
-- =================================================================
-- ======= 4/ Window list ==========================================
-- =================================================================
-- =================================================================

-- Real `wmctrl -lp` output: id, desktop (-1 for a sticky window), pid (0 when
-- the client sets no _NET_WM_PID), client machine padded to one width, title.
local WMCTRL_LIST = table.concat({
	"0x02400003  0 1337   host Ergopti — Mozilla Firefox",
	"0x02400010  0 1337   host Second Firefox window",
	"0x03000007 -1 4242   host ",
	"0x03200004  1 0       N/A Pid-less client",
	"",
}, "\n")

helpers.describe("window_info: X11 window list (linux-x11-window-list-app-ids)", function()
	helpers.it("(linux-x11-window-list-app-ids) names every window by its process in one query", function()
		local wi, log = under("x11", "xfce", {
			{ "command -v 'wmctrl'", true },
			{ "/usr/bin/wmctrl -lp", WMCTRL_LIST },
		})
		local reads = {}
		wi._set_proc_comm_reader_for_test(function(pid)
			reads[#reads + 1] = pid
			return ({ [1337] = "firefox", [4242] = "xfce4-panel" })[pid] or ""
		end)
		local infos = wi.getAll()
		wi._reset_state()
		restore()
		helpers.assert_eq(#infos, 4)
		helpers.assert_eq(infos[1], { appId = "firefox", windowTitle = "Ergopti — Mozilla Firefox",
			bundleId = "", executablePath = "" })
		helpers.assert_eq(infos[2].appId, "firefox")
		helpers.assert_eq(infos[3], { appId = "xfce4-panel", windowTitle = "", bundleId = "", executablePath = "" })
		helpers.assert_eq(infos[4].appId, "", "a client without a pid has no process to name")
		helpers.assert_eq(infos[4].windowTitle, "Pid-less client")
		helpers.assert_eq(reads, { 1337, 4242 }, "each process is read once, from /proc")
		local spawned = #log
		for _, command in ipairs(log) do
			helpers.assert_true(not command:find("getwindowname", 1, true) and not command:find("/proc/", 1, true),
				"no per-window command on the menu path: " .. command)
		end
		helpers.assert_eq(spawned, 1, "one window-list query, whatever the number of windows")
	end)

	helpers.it("(linux-x11-window-list-app-ids) states once that wmctrl is missing", function()
		local wi, log = under("x11", "xfce", {})
		local warnings = {}
		local Logger = require("core.logger.engine.shim")
		local original = Logger.warn
		Logger.warn = function(_, message) warnings[#warnings + 1] = message end
		local first, second = wi.getAll(), wi.getAll()
		Logger.warn = original
		restore()
		helpers.assert_eq(first, {})
		helpers.assert_eq(second, {})
		helpers.assert_eq(#warnings, 1, "the missing tool is logged once")
		helpers.assert_true(warnings[1]:find("wmctrl", 1, true) ~= nil, warnings[1])
		helpers.assert_eq(#log, 0, "a missing tool runs nothing: the resolver answers the probe")
		helpers.assert_eq(log.probed, { wmctrl = true }, "the probe asks the resolver for wmctrl")
	end)

	helpers.it("(linux-x11-window-list-app-ids) reports a failed query instead of an empty desktop", function()
		local wi = under("x11", "xfce", {
			{ "command -v 'wmctrl'", true },
			{ "/usr/bin/wmctrl -lp", { ok = false, output = "", error = "Cannot get client list properties." } },
		})
		local errors = {}
		local Logger = require("core.logger.engine.shim")
		local original = Logger.error
		Logger.error = function(_, message, ...) errors[#errors + 1] = string.format(message, ...) end
		local infos = wi.getAll()
		Logger.error = original
		restore()
		helpers.assert_eq(infos, {})
		helpers.assert_eq(#errors, 1)
		helpers.assert_true(errors[1]:find("Cannot get client list", 1, true) ~= nil, errors[1])
	end)

	helpers.it("(linux-x11-window-list-app-ids) parses the wmctrl columns", function()
		local wi = under("x11", "xfce", {})
		local parsed = wi._parse_wmctrl_list("0x0100000a  2 99     my-host A title  with  spaces\r\n")
		restore()
		helpers.assert_eq(parsed, { { id = "0x0100000a", pid = 99, title = "A title  with  spaces" } })
	end)
end)

for _, fault in ipairs({ "read_throw", "close_false", "close_throw" }) do
	helpers.it("window list refuses an incomplete process name " .. fault, function()
		local wi = under("x11", "xfce", {
			{ "command -v 'wmctrl'", true }, { "/usr/bin/wmctrl -lp", WMCTRL_LIST },
		})
		local original, closes = io.open, 0
		io.open = function(path, mode)
			if path ~= "/proc/1337/comm" then return original(path, mode) end
			return { read = function()
				if fault == "read_throw" then error("injected read failure") end
				return "synthetic-browser\n"
			end, close = function()
				closes = closes + 1
				if fault == "close_throw" then error("injected close failure") end
				return fault ~= "close_false"
			end }
		end
		local called, windows = pcall(wi.getAll)
		io.open = original
		wi._reset_state(); restore()
		helpers.assert_true(called, "one process disappearing must not abort the window list")
		helpers.assert_eq(windows[1].appId, "", "an unacknowledged process name is unknown")
		helpers.assert_eq(closes, 1)
	end)
end
