--- tests/unit/platform/system/adapters/game_chat/test_mode_ports.lua

--- ==============================================================================
--- MODULE: Game Chat Mode Port Tests
--- DESCRIPTION:
--- The ports of the mode itself: right Option told from left, the input source
--- and the badge changed outside the event tap, and every loss reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")
local GameChat = require("tests.support.platform.system_game_chat")

local MODULE = "platform.system.game_chat_ports"
local NATIVE = "platform.system.game_chat_native"
local object, raises, nothing = World.object, World.raises, World.nothing

--- Runs body over the mode's ports.
local function with_mode(body)
	GameChat.with_ports(function(module, state, reported, native)
		body(module.ports({ read_config = nothing }), state, reported, native)
	end)
end

helpers.describe("game chat mode: what it reads", function()
	helpers.it("needs the configuration reader", function()
		GameChat.with_ports(function(module)
			for _, options in ipairs({ false, {}, { read_config = "config.toml" } }) do
				local ok, message = pcall(module.ports, options or nil)
				helpers.assert_eq(ok, false, "no mode without its configuration")
				helpers.assert_contains(message, "need read_config", "what is missing")
			end
			helpers.assert_true(rawequal(module.ports({ read_config = nothing }).read_config, nothing), "the caller's reader")
		end)
	end)

	helpers.it("names the application in front and forwards its changes", function()
		with_mode(function(ports, state)
			helpers.assert_nil(ports.frontmost_app(), "no application")
			state.front = { pid = 1, bundle_id = "com.example.game" }
			helpers.assert_eq(ports.frontmost_app(), "com.example.game", "the application")
			local seen
			helpers.assert_eq(ports.watch_front(function(...) seen = { ... } end), "watch", "the watcher's owner")
			state.on_front("com.example.other", "detail")
			helpers.assert_eq(seen, { "com.example.other" }, "the bundle identifier alone")
		end)
	end)

	helpers.it("tells right Option from every other modifier", function()
		with_mode(function(ports, _, _, native)
			native.eventtap = { event = { rawFlagMasks = { deviceRightAlternate = 64 } } }
			for _, case in ipairs({ { 64, true }, { 64 + 32, true }, { 32, false }, { 0, false }, { nothing, false } }) do
				helpers.assert_eq(ports.right_option(object({ rawFlags = case[1] })), case[2], "flags " .. tostring(case[1]))
			end
			native.eventtap = { event = { rawFlagMasks = {} } }
			helpers.assert_eq(ports.right_option(object({ rawFlags = 64 })), false, "a runtime without this mask")
		end)
	end)

	helpers.it("reads the input sources and reports a refused list", function()
		with_mode(function(ports, state, reported)
			state.layouts = { "one" }
			helpers.assert_eq(ports.current_source(), "com.example.layout", "the current one")
			helpers.assert_eq(ports.enabled_sources(), { "one" }, "the enabled ones")
			helpers.assert_eq(reported(), {}, "nothing to report")
			state.layouts = nil
			helpers.assert_nil(ports.enabled_sources(), "an unreadable list")
			local lines, text = reported()
			helpers.assert_eq(lines, { "error " .. MODULE }, "the refusal is reported")
			helpers.assert_contains(text, "probe refused", "with its reason")
		end)
	end)

	helpers.it("translates its texts, reports outdated settings and carries the detection's ports", function()
		with_mode(function(ports, state)
			helpers.assert_eq(ports.t("menu.title"), "text of menu.title", "a translated text")
			ports.report_outdated("segments", "detail")
			local call = state.taken()[1]
			helpers.assert_eq({ call[1], call[2], call[3] }, { "outdated", "segments", "detail" }, "the outdated setting")
			helpers.assert_true(type(call[4]) == "table" and type(call[4].warn) == "function", "and the logger to use")
			helpers.assert_eq(type(ports.vision.window), "function", "the detection's ports")
		end)
	end)
end)

helpers.describe("game chat mode: what it changes on the next turn", function()
	helpers.it("selects the input source outside the event tap", function()
		with_mode(function(ports, state, reported)
			helpers.assert_eq(ports.select_source("Layout", "com.example.layout"), true, "scheduled")
			helpers.assert_eq(state.delays, { 0 }, "on the very next turn")
			helpers.assert_eq(state.taken(), {}, "nothing yet")
			state.run_turns()
			helpers.assert_eq(state.taken(), { { "select", "Layout", "com.example.layout" } }, "selected then")
			state.selected(true)
			helpers.assert_eq(reported(), {}, "a selected source is no incident")
			state.selected(false, nil, "not enabled")
			local lines, text = reported()
			helpers.assert_eq(lines, { "warn " .. MODULE }, "a refusal is reported")
			helpers.assert_contains(text, "not enabled", "with its reason")
		end)
	end)

	helpers.it("reports a switch refused because another runs", function()
		with_mode(function(ports, state, reported)
			state.select_answer = false
			ports.select_source("Layout", "com.example.layout")
			state.run_turns()
			helpers.assert_eq(reported(), { "warn " .. MODULE }, "the refused switch")
		end)
	end)

	helpers.it("shows and hides one badge outside the event tap", function()
		with_mode(function(ports, state)
			ports.show_indicator("CHAT")
			ports.hide_indicator()
			helpers.assert_eq(state.badges, 0, "no window while the key is handled")
			state.run_turns()
			helpers.assert_eq(state.taken()[1][2], "CHAT", "the badge's text")
			ports.show_indicator("CHAT")
			state.run_turns()
			helpers.assert_eq(state.taken()[1][1], "badge.show", "shown again")
			helpers.assert_eq(state.badges, 1, "the same badge")
		end)
	end)

	helpers.it("closes the badge it showed", function()
		with_mode(function(ports, state)
			ports.hide_indicator()
			state.run_turns()
			helpers.assert_eq(state.taken()[1][1], "badge.close", "closed")
		end)
	end)

	helpers.it("names what could not be scheduled", function()
		with_mode(function(ports, state, reported)
			state.refuse_timers = true
			helpers.assert_eq(ports.select_source("Layout", "com.example.layout"), false, "not scheduled")
			ports.show_indicator("CHAT")
			ports.hide_indicator()
			local lines, text = reported()
			helpers.assert_eq(lines, { "error " .. MODULE, "error " .. MODULE, "error " .. MODULE }, "each loss")
			helpers.assert_contains(text, "input source", "the source")
			helpers.assert_eq(select(2, text:gsub("chat badge", "")), 2, "the badge, shown and hidden")
		end)
	end)
end)

helpers.describe("game chat native: the front window", function()
	--- Reads one fact of the front window.
	local function read(front, method)
		local result
		World.with_adapter(NATIVE, { native = { window = { frontmostWindow = front } } }, function(native)
			result = { native[method]() }
		end)
		return result[1]
	end

	helpers.it("answers its frame and its identifier", function()
		local function front() return object({ frame = { x = 1, y = 2, w = 3, h = 4 }, id = 77 }) end
		helpers.assert_eq(read(front, "front_window_frame"), { x = 1, y = 2, w = 3, h = 4 }, "the frame")
		helpers.assert_eq(read(front, "front_window_id"), 77, "the identifier")
	end)

	helpers.it("answers nil without a window or a usable read", function()
		local function front(answer) return function() return object({ frame = answer, id = answer }) end end
		for _, window in ipairs({ nothing, raises, front(raises), front(nothing), front("77") }) do
			helpers.assert_nil(read(window, "front_window_frame"), "no frame")
			helpers.assert_nil(read(window, "front_window_id"), "no identifier")
		end
	end)
end)
