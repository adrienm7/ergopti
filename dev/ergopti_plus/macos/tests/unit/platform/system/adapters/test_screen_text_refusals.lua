--- tests/unit/platform/system/adapters/test_screen_text_refusals.lua

--- ==============================================================================
--- MODULE: Screen Text And Automatic Click Refusal Tests
--- DESCRIPTION:
--- What the pure ports do when their native answers something else than
--- expected, and the adapter each uses when none is injected.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local TEXT = "platform.system.screen_text_ports"
local TEXT_NATIVE = "shortcuts.adapters.screen_text_native"
local CLICK = "platform.system.auto_click_ports"
local CLICK_NATIVE = "shortcuts.adapters.auto_click_native"
local CLICKER = "platform.input.synthetic_click"
local SECURE = "platform.focus.secure_field_detector"
local CONTROL = "shortcuts.engine.script_control"
local raises, nothing = World.raises, World.nothing

local function answers(value) return function() return value end end

helpers.describe("screen text ports: refusals", function()
	helpers.it("start a selection only on the native's yes, and pass the callback on", function()
		World.with_adapter(TEXT, {}, function(text)
			local passed, on_done = nil, function() end
			local native = { select_region = function(...) passed = { ... }; return true end }
			helpers.assert_eq(text.select_region("/tmp/a.png", on_done, native), true, "started")
			helpers.assert_true(rawequal(passed[2], on_done), "the caller hears of the end")
			for _, answer in ipairs({ nothing, answers(false), answers("started") }) do
				helpers.assert_eq(text.select_region("/tmp/a.png", on_done, { select_region = answer }), false, "not started")
			end
		end)
	end)

	helpers.it("read a scale below one and ignore a refusal that is a number", function()
		World.with_adapter(TEXT, {}, function(text)
			helpers.assert_eq(text.pointer_screen_scale({ pointer_screen_scale = answers(0.5) }), 0.5, "a scaled screen")
			helpers.assert_nil(text.pointer_screen_scale({ pointer_screen_scale = function() error(2, 0) end }), "a refusal")
		end)
	end)

	helpers.it("never take a refused read for the text", function()
		World.with_adapter(TEXT, {}, function(text)
			local native = { pasteboard_write = answers(true), pasteboard_read = function() error("abc", 0) end }
			helpers.assert_eq(text.set_clipboard("abc", native), false, "the refusal only repeats the text")
			native = { pasteboard_write = answers("yes"), pasteboard_read = answers("abc") }
			helpers.assert_eq(text.set_clipboard("abc", native), false, "a write that is not confirmed")
		end)
	end)

	helpers.it("use the Hammerspoon adapter unless one is given", function()
		local held
		World.with_adapter(TEXT, { modules = { [TEXT_NATIVE] = { select_region = answers(true),
			pointer_screen_scale = answers(3), pasteboard_write = function(value) held = value; return true end,
			pasteboard_read = function() return held end } } }, function(text)
			helpers.assert_eq(text.select_region("/tmp/a.png", nothing), true, "the selection")
			helpers.assert_eq(text.pointer_screen_scale(), 3, "the scale")
			helpers.assert_eq(text.set_clipboard("abc"), true, "the clipboard")
			helpers.assert_eq(held, "abc", "the text written")
		end)
	end)
end)

--- Runs body over the click ports, with the native and click owner they load themselves.
local function with_click_ports(native, body, collaborators)
	local given = collaborators or {}
	World.with_adapter(CLICK, { modules = { [CLICK_NATIVE] = native,
		[CLICKER] = { click_as = given.click_as or answers(true) },
		[SECURE] = { isSecureField = given.secure or answers(false) },
		[CONTROL] = { is_paused = given.paused or answers(false) } } },
		function(ports, reported) body(ports.ports(given.vision or nothing), reported, ports) end)
end

helpers.describe("automatic click ports: what lets a click through", function()
	helpers.it("answer no window for anything but a description", function()
		with_click_ports({ frontmost = answers("window") }, function(ports)
			helpers.assert_nil(ports.foreground(), "text describes no window")
		end)
	end)

	helpers.it("lock on an unreadable session and on an explicit yes only", function()
		for _, case in ipairs({ { nothing, true }, { answers("open"), true }, { answers({}), false },
			{ answers({ CGSSessionScreenIsLocked = true }), true } }) do
			with_click_ports({ session_properties = case[1] }, function(ports)
				helpers.assert_eq(ports.state().locked, case[2], "locked")
			end)
		end
	end)

	helpers.it("report a paused driver and a secure field apart", function()
		local native = { session_properties = answers({}) }
		with_click_ports(native, function(ports)
			helpers.assert_eq(ports.state(), { locked = false, paused = true, secure_field = false }, "paused only")
		end, { paused = answers(true) })
		with_click_ports(native, function(ports)
			helpers.assert_eq(ports.state(), { locked = false, paused = false, secure_field = true }, "secure only")
		end, { secure = answers(true) })
	end)
end)

helpers.describe("automatic click ports: the click and its surroundings", function()
	helpers.it("warn about a click that was not sent, with its reason", function()
		for _, verdict in ipairs({ { false, "tap busy" }, { nil, "tap busy" }, { "sent", "tap busy" } }) do
			with_click_ports({ mouse_position = nothing, set_mouse_position = nothing }, function(ports, reported)
				helpers.assert_eq(ports.click(3, 4), false, "not clicked")
				local lines, text = reported()
				helpers.assert_eq(lines, { "warn " .. CLICK }, "one warning")
				helpers.assert_contains(text, "tap busy", "the owner's reason")
			end, { click_as = function() return verdict[1], verdict[2] end })
		end
	end)

	helpers.it("leave the pointer where it is when its place was unknown", function()
		for _, position in ipairs({ nothing, raises }) do
			local moves = 0
			with_click_ports({ mouse_position = position, set_mouse_position = function() moves = moves + 1 end },
				function(ports, reported)
					helpers.assert_eq(ports.click(3, 4), true, "clicked")
					helpers.assert_eq(moves, 0, "no place to go back to")
					helpers.assert_eq(reported(), {}, "a sent click is no incident")
				end)
		end
	end)

	helpers.it("stay clicked when the pointer cannot go back", function()
		with_click_ports({ mouse_position = answers({ x = 1, y = 2 }), set_mouse_position = raises }, function(ports)
			helpers.assert_eq(ports.click(3, 4), true, "clicked")
		end)
	end)

	helpers.it("scan through the vision service of the moment", function()
		local passed
		local function vision() return { scan_window = function(...) passed = { ... } end } end
		with_click_ports({}, function(ports)
			local request = {}
			ports.scan(7, request, nothing)
			helpers.assert_true(passed[1] == 7 and rawequal(passed[2], request) and rawequal(passed[3], nothing),
				"the window, the request and the callback")
		end, { vision = vision })
	end)

	helpers.it("count whole milliseconds, log under their own name and know the user's languages", function()
		with_click_ports({ absolute_time_ns = answers(5000000), preferred_languages = answers({ "fr-FR" }) },
			function(ports, reported, module)
				helpers.assert_eq(ports.now_ms(), 5, "five milliseconds")
				ports.log("info", "%d passes", 3)
				local lines, text = reported()
				helpers.assert_eq(lines, { "info " .. CLICK }, "the session's line")
				helpers.assert_eq(text, "3 passes", "its text")
				helpers.assert_eq(ports.languages(), { "fr-FR" }, "the session's languages")
				helpers.assert_eq(module.languages({ preferred_languages = answers("fr") }), {}, "text is no list")
				helpers.assert_eq(module.languages(), { "fr-FR" }, "the default adapter's languages")
			end)
	end)
end)
