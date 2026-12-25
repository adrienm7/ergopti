--- tests/unit/platform/focus/windows/test_window_info_wayland.lua

--- ==============================================================================
--- MODULE: Window Information Under Wayland Tests
--- DESCRIPTION:
--- The compositors a client can ask, in their order: how each names its focused
--- window, what a malformed or refused answer gives, and the session that has
--- no compositor to ask.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")
local WindowSession = require("tests.support.platform.focus_windows.window_session")

local TAG, info = WindowSession.TAG, WindowSession.info

--- A Wayland session where one compositor client prints this.
--- @param program string
--- @param output any What the shell gives for that client.
--- @param commands table|nil More commands.
--- @return table session
local function speaking(program, output, commands)
	commands = commands or {}
	commands["/usr/bin/" .. program .. " "] = output
	return WindowSession.open({ kind = "wayland", desktop = "Test", programs = { [program] = true }, commands = commands })
end

--- Everything one focus question answers.
local function focus(session)
	return { session.window.focused_process_snapshot() }
end

helpers.describe("window_info under Wayland: each compositor's answer", function()
	local CLIENTS = {
		{ program = "swaymsg", command = "/usr/bin/swaymsg -t get_tree 2>/dev/null", identity = "sway:77:5",
			json = '{"focused":true,"id":5,"pid":77,"name":"Notes","app_id":%s}' },
		{ program = "hyprctl", command = "/usr/bin/hyprctl activewindow -j 2>/dev/null", identity = "hyprland:77:0x5",
			json = '{"address":"0x5","pid":77,"title":"Notes","class":%s}' },
		{ program = "niri", command = "/usr/bin/niri msg --json focused-window 2>/dev/null", identity = "niri:77:5",
			json = '{"id":5,"pid":77,"title":"Notes","app_id":%s}' },
	}

	for _, client in ipairs(CLIENTS) do
		helpers.it("reads " .. client.program .. ", naming an anonymous window by its process", function()
			local session = speaking(client.program, client.json:format('"editor"'))
			helpers.assert_eq(focus(session), { info("editor", "Notes"), client.identity, 77 })
			helpers.assert_eq(session.ran, { client.command })
			for _, anonymous in ipairs({ '""', "null" }) do
				session = speaking(client.program, client.json:format(anonymous), { ["/proc/77/comm"] = "proc\n" })
				helpers.assert_eq(focus(session), { info("proc", "Notes"), client.identity, 77 })
			end
			helpers.assert_eq(session.lines, {})
		end)

		helpers.it("knows nothing when " .. client.program .. " fails or prints no window", function()
			for _, output in ipairs({ { ok = false, output = client.json:format('"editor"'), error = "exit 1" }, "", "{", "7",
				"null" }) do
				local session = speaking(client.program, output)
				helpers.assert_eq(focus(session), { info("", "") }, tostring(output))
				helpers.assert_eq(Session.written(session.lines), { "warn " .. TAG }, "unknown is no error, only said once")
			end
		end)
	end

	helpers.it("asks the compositors in one order and stops at the first answer", function()
		local programs = { swaymsg = true, hyprctl = true, niri = true, lswt = true }
		local commands = { ["get_tree"] = '{"focused":true,"id":1,"app_id":"s"}', ["activewindow"] = '{"address":"2","class":"h"}',
			["focused-window"] = '{"id":3,"app_id":"n"}',
			["lswt"] = '{"supported-data":{"activated":true},"toplevels":[{"app-id":"w","identifier":"4","activated":true}]}' }
		for _, step in ipairs({ { "swaymsg", "s", "sway::1" }, { "hyprctl", "h", "hyprland::2" }, { "niri", "n", "niri::3" },
			{ "lswt", "w", "wlr-toplevel::4" } }) do
			local session = WindowSession.open({ kind = "wayland", programs = programs, commands = commands })
			helpers.assert_eq(focus(session), { info(step[2], ""), step[3] })
			helpers.assert_eq(#session.ran, 1, "only the first installed client is asked")
			programs[step[1]] = nil
		end
	end)
end)

helpers.describe("window_info under Wayland: sway's tree", function()
	--- What a tree gives.
	local function tree(json) return focus(speaking("swaymsg", json)) end

	helpers.it("knows nothing, without an error, when no window has the focus", function()
		local session = speaking("swaymsg", '{"id":1,"focused":false,"nodes":[{"id":2,"focused":false}]}')
		helpers.assert_eq(focus(session), { info("", "") })
		helpers.assert_eq(Session.written(session.lines), { "warn " .. TAG })
	end)

	helpers.it("finds the focused window among tiled and floating ones", function()
		helpers.assert_eq(tree('{"nodes":[{"nodes":[],"focused":false},{"floating_nodes":[{"id":9,"focused":true,"app_id":"calc"}]}]}'),
			{ info("calc", ""), "sway::9" })
		helpers.assert_eq(tree('{"nodes":[7,{"id":8,"focused":true,"app_id":"after"}]}'), { info("after", ""), "sway::8" },
			"an entry that is no node hides none")
		helpers.assert_eq(tree('{"focused":false,"nodes":[{"focused":"yes","id":8,"app_id":"x"}]}'), { info("", "") })
	end)

	helpers.it("names an XWayland window by its class, a native one never", function()
		helpers.assert_eq(tree('{"id":9,"focused":true,"app_id":"native","window_properties":{"class":"Old"}}')[1].appId, "native")
		helpers.assert_eq(tree('{"id":9,"focused":true,"window_properties":{"class":"Old"}}')[1].appId, "Old")
		helpers.assert_eq(tree('{"id":9,"focused":true,"window_properties":{"class":5}}')[1].appId, "", "a class is text")
		helpers.assert_eq(tree('{"id":9,"focused":true,"window_properties":"Old"}')[1].appId, "")
	end)
end)

helpers.describe("window_info under Wayland: lswt's list", function()
	--- What a list gives.
	local function list(json) return focus(speaking("lswt", json)) end
	local SUPPORTED = '"supported-data":{"activated":true}'

	helpers.it("names the one activated window, without a process", function()
		local session = speaking("lswt", '{' .. SUPPORTED .. ',"toplevels":[7,{"title":"Notes","app-id":"editor","identifier":"i",'
			.. '"activated":true},{"title":"Other","activated":false}]}')
		helpers.assert_eq(focus(session), { info("editor", "Notes"), "wlr-toplevel::i" })
		helpers.assert_eq(session.ran, { "/usr/bin/lswt -j 2>/dev/null" })
	end)

	helpers.it("knows nothing without a list, the activation or one activated window", function()
		local one = '{"app-id":"editor","identifier":"i","activated":true}'
		for _, json in ipairs({
			"", "{" .. SUPPORTED .. "}", "{" .. SUPPORTED .. ',"toplevels":"none"}', "{" .. SUPPORTED .. ',"toplevels":[]}',
			'{"toplevels":[' .. one .. "]}", '{"supported-data":"all","toplevels":[' .. one .. "]}",
			'{"supported-data":{"activated":"yes"},"toplevels":[' .. one .. "]}",
			"{" .. SUPPORTED .. ',"toplevels":[' .. one .. "," .. one .. "]}",
			"{" .. SUPPORTED .. ',"toplevels":[{"app-id":"editor","identifier":"i","activated":"yes"}]}',
		}) do
			local session = speaking("lswt", json)
			helpers.assert_eq(focus(session), { info("", "") }, json)
			helpers.assert_eq(Session.written(session.lines), { "warn " .. TAG }, json .. ": unknown is no error, only said once")
		end
	end)
end)

helpers.describe("window_info under Wayland: identities and processes", function()
	--- What niri's window gives with these JSON values.
	local function niri(id, pid, commands)
		return speaking("niri", string.format('{"id":%s,"pid":%s,"app_id":"","title":"t"}', id, pid), commands)
	end

	helpers.it("takes a number or a text for a window id, and no « nothing »", function()
		for id, identity in pairs({ ["5"] = "niri::5", ['"0x5"'] = "niri::0x5", ['"a"'] = "niri::a" }) do
			helpers.assert_eq(focus(niri(id, "null"))[2], identity, id)
		end
		for _, id in ipairs({ "0", '"0"', '"0x0"', '""', "null", "true", "{}" }) do
			helpers.assert_nil(focus(niri(id, "5"))[2], id)
		end
	end)

	helpers.it("puts a stated process in the identity only as a number or text", function()
		for pid, identity in pairs({ ["77"] = "niri:77:5", ['"77"'] = "niri:77:5", ["true"] = "niri::5", ["{}"] = "niri::5" }) do
			helpers.assert_eq(focus(niri("5", pid))[2], identity, pid)
		end
	end)

	helpers.it("reads the name of a process that can exist, and starts nothing for another", function()
		for _, pid in ipairs({ "1", '"1"', "2147483647" }) do
			local session = niri("5", pid, { ["/comm"] = "app\n" })
			helpers.assert_eq(session.window.getFocused().appId, "app", pid)
			helpers.assert_eq(session.ran[2], helpers.program("cat") .. " '/proc/" .. pid:gsub('"', "") .. "/comm'")
		end
		for _, pid in ipairs({ "0", "-1", "1.5", "2147483648", '"1a"', "null", "true", "[1]" }) do
			local session = niri("5", pid, { ["/comm"] = "app\n" })
			helpers.assert_eq(session.window.getFocused().appId, "", pid)
			helpers.assert_eq(#session.ran, 1, pid)
		end
	end)

	helpers.it("gives a process only when it is a positive whole number", function()
		for pid, expected in pairs({ ["1"] = 1, ["77"] = 77, ['"77"'] = 77 }) do
			helpers.assert_eq(focus(niri("5", pid))[3], expected, pid)
		end
		for _, pid in ipairs({ "0", "-1", "1.5", "null", '"x"' }) do
			helpers.assert_nil(focus(niri("5", pid))[3], pid)
		end
	end)
end)

helpers.describe("window_info under Wayland: what cannot be asked", function()
	helpers.it("names the compositor once, and again after a reset", function()
		for desktop, named in pairs({ Weston = "weston", [""] = "unknown" }) do
			local session = WindowSession.open({ kind = "wayland", desktop = desktop })
			for _ = 1, 3 do helpers.assert_eq(focus(session), { info("", "") }) end
			helpers.assert_eq(Session.written(session.lines), { "warn " .. TAG })
			helpers.assert_contains(session.lines[1].text, "(" .. named .. ")")
			session.window._reset_state()
			focus(session)
			helpers.assert_eq(#session.lines, 2)
		end
	end)

	helpers.it("warns when no JSON decoder can be loaded", function()
		local name = "core.text.engine.json"
		local preload = package.preload[name]
		package.preload[name] = function() error("no decoder here") end
		for _, decoder in ipairs({ false, 7, "decoder", { decode = "decoder" } }) do
			local session = speaking("niri", '{"id":5,"app_id":"editor"}')
			helpers.assert_eq(Session.with({ [name] = decoder }, focus, session), { info("", "") })
			helpers.assert_eq(Session.written(session.lines), { "warn " .. TAG, "warn " .. TAG }, "the decoder, then the session")
		end
		package.preload[name] = preload
	end)

	helpers.it("reports an unexpected failure and answers « unknown »", function()
		local session = speaking("niri", function() error("lost", 0) end)
		helpers.assert_eq(session.window.getFocused(), info("", ""))
		helpers.assert_eq(focus(session), { info("", "") })
		helpers.assert_nil(session.window.focused_identity())
		helpers.assert_eq(Session.written(session.lines), { "error " .. TAG, "error " .. TAG, "error " .. TAG })
	end)

	helpers.it("asks nothing outside a graphical session", function()
		local session = WindowSession.open({ kind = "unknown", programs = { swaymsg = true },
			x11 = { query = function() error("no X server here") end } })
		helpers.assert_eq(focus(session), { info("", "") })
		helpers.assert_eq({ session.probed, session.lines }, { {}, {} })
	end)
end)
