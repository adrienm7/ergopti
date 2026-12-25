--- tests/unit/layouts/adapters/input_source/test_keyboard_layout_session_names.lua

--- ==============================================================================
--- MODULE: Keyboard Layout — which store and which tool is believed
--- DESCRIPTION:
--- The order the session's layout names and its keymap are looked for in, with
--- every later source answering too: a case shows which one wins, and that a
--- refused command or an unreadable file is never taken for an answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.layouts.adapters.keyboard_layout_scripted_fixture")

local with_session = Session.with_session
local MRU, SOURCES, OPTIONS = "input-sources mru-sources", "input-sources sources", "input-sources xkb-options"
local KXKBRC, KEYBOARD, VCONSOLE = "/config/kxkbrc", "/etc/default/keyboard", "/etc/vconsole.conf"
local NO_SOURCE = "@a(ss) []"

--- A session where every store names a layout and options of its own; a case
--- then silences the stores above the one it expects.
local function every_store()
	return {
		tools = { gsettings = true, localectl = true },
		answers = {
			{ OPTIONS, "['grp:gnome']" }, { MRU, "[('xkb', 'fr+mru')]" }, { SOURCES, "[('xkb', 'fr+sources')]" },
			{ "localectl} status", "X11 Layout: fr\nX11 Options: grp:localectl\n" },
			{ "localectl status", "X11 Layout: fr\nX11 Options: grp:localectl\n" },
		},
		files = {
			[KXKBRC] = "[Layout]\nUse=true\nLayoutList=fr\nOptions=grp:kde\n",
			[KEYBOARD] = 'XKBLAYOUT="fr"\nXKBOPTIONS="grp:keyboard"\n',
			[VCONSOLE] = 'XKBLAYOUT="fr"\nXKBOPTIONS="grp:vconsole"\n',
		},
		env = { HOME = "/nonexistent-home", XKB_DEFAULT_LAYOUT = "fr", XKB_DEFAULT_OPTIONS = "grp:env" },
	}
end

--- Silences one store after the other, in the order they are believed.
local SILENCED = {
	function(stores) stores.tools.gsettings = nil end,
	function(stores) stores.files[KXKBRC] = nil end,
	function(stores) stores.env = { HOME = "/nonexistent-home" } end,
	function(stores) stores.tools.localectl = nil end,
	function(stores) stores.files[KEYBOARD] = nil end,
	function(stores) stores.files[VCONSOLE] = nil end,
}

local function stores_order()
	helpers.it("believes the desktop, then the compositor, then the system", function()
		for silenced, expected in ipairs({ "grp:gnome", "grp:kde", "grp:env", "grp:localectl", "grp:keyboard", "grp:vconsole", "" }) do
			local stores = every_store()
			for index = 1, silenced - 1 do SILENCED[index](stores) end
			with_session(stores, function(layout, state)
				helpers.assert_eq(layout.session_options(), expected)
				helpers.assert_eq(state.logged.warn, 0, "an absent store is no failure")
			end)
		end
	end)

	helpers.it("reads GNOME's configured list only without a recent source", function()
		local stores = every_store()
		with_session(stores, function(layout, state)
			layout.session_options()
			for _, command in ipairs(state.commands) do
				helpers.assert_eq(command:find(SOURCES, 1, true), nil, command)
			end
		end)
		stores.answers[2][2] = NO_SOURCE
		with_session(stores, function(layout) helpers.assert_eq(layout.session_options(), "grp:gnome") end)
		stores.answers[3][2] = NO_SOURCE
		with_session(stores, function(layout) helpers.assert_eq(layout.session_options(), "grp:kde") end)
	end)

	helpers.it("ignores what a refused command printed", function()
		local stores = every_store()
		stores.answers[1].refused = true
		with_session(stores, function(layout, state)
			helpers.assert_eq(layout.session_options(), "grp:kde", "unknown options are not « no options »")
			helpers.assert_eq(state.logged.warn, 1)
		end)
		stores = every_store()
		for index = 1, 3 do SILENCED[index](stores) end
		stores.answers[4].refused, stores.answers[5].refused = true, true
		with_session(stores, function(layout) helpers.assert_eq(layout.session_options(), "grp:keyboard") end)
	end)

	helpers.it("ignores a file it could not read whole", function()
		for _, damage in ipairs({
			function(stores) stores.files[KXKBRC] = false end, function(stores) stores.close_refused = true end,
		}) do
			local stores = every_store()
			SILENCED[1](stores)
			damage(stores)
			with_session(stores, function(layout, state)
				helpers.assert_eq(layout.session_options(), "grp:env")
				helpers.assert_eq(state.closed, 1, "the file is closed all the same")
			end)
		end
	end)
end

-- The dump tools of each display server, in the order they are tried.
local TOOLS = {
	{ "wayland", { DISPLAY = ":0" }, { "dump-keymap-wayland", "xkbcomp" } },
	{ "wayland", { DISPLAY = "" }, { "dump-keymap-wayland" } },
	{ "wayland", {}, { "dump-keymap-wayland" } },
	{ "x11", { DISPLAY = ":0" }, { "dump-keymap-x11", "xkbcomp" } },
}

--- The dump tools among the commands that ran, in order.
local function dumps(commands)
	local names = {}
	for _, command in ipairs(commands) do
		for _, name in ipairs({ "dump-keymap-wayland", "dump-keymap-x11", "xkbcomp", "compile-keymap" }) do
			if command:find(name, 1, true) then names[#names + 1] = name break end
		end
	end
	return names
end

local function tools_order()
	helpers.it("tries each dump tool of the session once, then compiles the named layout", function()
		for _, case in ipairs(TOOLS) do
			local env = { HOME = "/nonexistent-home", XKB_DEFAULT_LAYOUT = "fr", DISPLAY = case[2].DISPLAY }
			with_session({ session = { case[1], "" }, native = false, env = env }, function(layout, state)
				helpers.assert_eq(layout.refresh(), false)
				local expected = { (table.unpack or unpack)(case[3]) }
				expected[#expected + 1] = "compile-keymap"
				helpers.assert_eq(dumps(state.commands), expected, case[1] .. " " .. tostring(case[2].DISPLAY))
				helpers.assert_eq(state.probes, case[1] == "x11" and 1 or 0)
				helpers.assert_eq(state.logged.warn, 1, "a layout that does not compile is reported")
			end)
		end
	end)

	helpers.it("takes the first tool that prints a keymap and succeeds", function()
		for _, bad in ipairs({ { "dump-keymap-x11", "not a map" }, { "dump-keymap-x11", Session.TEXT, refused = true } }) do
			with_session({ native = "not a map", answers = { bad, { "xkbcomp", Session.TEXT } } }, function(layout, state)
				helpers.assert_eq(layout.refresh(), true)
				helpers.assert_contains(layout.source(), "xkbcomp")
				helpers.assert_eq(dumps(state.commands), { "dump-keymap-x11", "xkbcomp" })
			end)
		end
	end)

	helpers.it("names the store of a compiled layout, and refuses a failed compilation", function()
		local env = { HOME = "/nonexistent-home", XKB_DEFAULT_LAYOUT = "fr" }
		with_session({ native = false, env = env, answers = { { "compile-keymap", Session.TEXT } } }, function(layout, state)
			helpers.assert_eq(layout.refresh(), true)
			helpers.assert_eq(layout.source(), state.commands[#state.commands] .. " (layout names from env)")
			helpers.assert_eq(state.logged.warn, 0)
		end)
		for _, bad in ipairs({ { "compile-keymap", "not a map" }, { "compile-keymap", Session.TEXT, refused = true } }) do
			with_session({ native = false, env = env, answers = { bad } }, function(layout)
				helpers.assert_eq(layout.refresh(), false)
			end)
		end
	end)

	helpers.it("runs nothing without a display server", function()
		with_session({ session = { "unknown", "" }, env = { XKB_DEFAULT_LAYOUT = "fr" } }, function(layout, state)
			helpers.assert_eq(layout.refresh(), false)
			helpers.assert_eq(state.commands, {})
			helpers.assert_eq(state.probes, 0)
		end)
	end)
end

local function overrides()
	helpers.it("uses the configured keymap file alone", function()
		with_session({ files = { ["/keymap"] = Session.TEXT } }, function(layout, state)
			helpers.assert_eq(layout.refresh("/keymap"), true)
			helpers.assert_eq(layout.source(), "override")
			helpers.assert_eq(state.opened, { "/keymap" })
			helpers.assert_eq(layout.refresh("/absent"), false, "an unreadable override never falls back to a guess")
			helpers.assert_eq(state.logged.error, 1)
			helpers.assert_eq(layout.is_ready(), false)
			helpers.assert_eq(state.probes, 0)
		end)
	end)

	helpers.it("asks the session when no file is configured", function()
		for _, path in ipairs({ "", false }) do
			with_session({}, function(layout, state)
				helpers.assert_eq(layout.refresh(path), true)
				helpers.assert_eq(layout.source(), Session.NATIVE)
				helpers.assert_eq(state.opened, {})
				helpers.assert_eq(state.logged.error, 0)
			end)
		end
	end)
end

local function kde_group()
	local dump, active = { "dump-keymap-wayland", Session.TEXT }, "org.kde.KeyboardLayouts.getLayout"
	--- Refreshes one session and says which group was selected.
	local function selected(options, path)
		local group
		options.tools, options.files = options.tools or { gdbus = true }, { ["/keymap"] = Session.TEXT }
		with_session(options, function(layout, state)
			helpers.assert_eq(layout.refresh(path), true)
			for _, step in ipairs(state.trace) do group = step:match("^select_group (%d+)$") or group end
			options.warned = state.logged.warn
		end)
		return group, options.warned
	end

	helpers.it("follows the layout Plasma reports on Wayland, and no other desktop's", function()
		local reply = { active, "(uint32 1,)\n" }
		helpers.assert_eq({ selected({ session = { "wayland", "KDE" }, answers = { dump, reply } }) }, { "1", 0 })
		with_session({ session = { "wayland", "KDE" }, tools = { gdbus = true }, answers = { dump, reply } }, function(layout, state)
			layout.refresh()
			helpers.assert_contains(state.commands[#state.commands], helpers.program("gdbus")
				.. " call --session --dest org.kde.keyboard --object-path /Layouts --method " .. active)
		end)
		helpers.assert_eq({ selected({ session = { "wayland", "sway" }, answers = { dump, reply } }) }, { nil, 0 })
		helpers.assert_eq({ selected({ session = { "x11", "KDE" }, answers = { reply } }) }, { nil, 0 })
		helpers.assert_eq({ selected({ session = { "wayland", "KDE" }, answers = { dump, reply } }, "/keymap") }, { nil, 0 },
			"an override is one layout")
	end)

	helpers.it("keeps the first layout and warns when Plasma does not answer", function()
		local kde = { "wayland", "KDE" }
		helpers.assert_eq({ selected({ session = kde, tools = {}, answers = { dump, { active, "(uint32 1,)" } } }) }, { nil, 1 })
		helpers.assert_eq({ selected({ session = kde, answers = { dump, { active, "junk" } } }) }, { nil, 1 })
		helpers.assert_eq({ selected({ session = kde, answers = { dump, { active, "(uint32 1,)", refused = true } } }) }, { nil, 1 })
	end)

	helpers.it("refuses a reported layout the keymap lacks, or one selected while another was", function()
		for _, overtaken in ipairs({ false, true }) do
			with_session({ session = { "wayland", "KDE" }, tools = { gdbus = true },
				answers = { dump, { active, "(uint32 4,)" } } }, function(layout, state)
				state.answer.select_group = function() return overtaken, "no such group" end
				if overtaken then
					state.on.select_group = function() layout._set_table_for_test(Session.rows(60, 100)) end
				end
				helpers.assert_eq(layout.refresh(), false)
				helpers.assert_eq(state.trace, { "load", "select_group 4" }, "nothing is enumerated")
				helpers.assert_eq(layout.is_ready(), overtaken)
				helpers.assert_eq(state.logged.error, overtaken and 0 or 1)
			end)
		end
	end)
end

helpers.describe("keyboard_layout: the store of the session's names", stores_order)
helpers.describe("keyboard_layout: the tool that prints the keymap", tools_order)
helpers.describe("keyboard_layout: a configured keymap file", overrides)
helpers.describe("keyboard_layout: the layout Plasma has active", kde_group)

return true
