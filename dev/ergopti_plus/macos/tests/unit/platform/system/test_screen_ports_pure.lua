--- tests/unit/platform/system/test_screen_ports_pure.lua

--- ==============================================================================
--- MODULE: Auto-Click and Screen-Text Ports Tests (macOS)
--- DESCRIPTION:
--- The pure ports (platform/system/auto_click_ports.lua, screen_text_ports.lua)
--- run against fake natives, with no Hammerspoon: fail-closed state, the click
--- sequence and the pointer's return, the clock, the languages, and the
--- clipboard read-back. A source check pins that neither file calls an OS API.
--- ==============================================================================

local helpers = require("tests.helpers")

local PORTS = "platform.system.auto_click_ports"
local TEXT_PORTS = "platform.system.screen_text_ports"
local SECURE = "platform.focus.secure_field_detector"
local CONTROL = "modules.shortcuts.script_control"

--- Loads the auto-click ports with stubbed collaborators and a recording click owner.
local function with_ports(overrides, fn)
	local clicks = {}
	local clicker = {
		click_as = function(owner, x, y, button, count)
			clicks[#clicks + 1] = { owner = owner, x = x, y = y, button = button, count = count }
			if overrides.click_ok == false then return false, "refused" end
			return true
		end,
	}
	helpers.with_fresh_modules({ PORTS, SECURE, CONTROL }, function()
		package.loaded[SECURE] = { isSecureField = overrides.secure or function() return false end }
		package.loaded[CONTROL] = { is_paused = overrides.paused or function() return false end }
		fn(require(PORTS), clicks, clicker)
	end)
end

local function native(extra)
	local fake = {
		frontmost = function() return { window = 7, app_id = "com.microsoft.VSCode" } end,
		session_properties = function() return { CGSSessionScreenIsLocked = false } end,
		mouse_position = function() return { x = 5, y = 6 } end,
		set_mouse_position = function() end,
		absolute_time_ns = function() return 3500000 end,
		preferred_languages = function() return { "fr-FR" } end,
	}
	for key, value in pairs(extra or {}) do fake[key] = value end
	return fake
end

helpers.describe("auto-click ports (macOS, pure)", function()
	helpers.it("the foreground is the native answer, and nil when the native raises or has none", function()
		with_ports({}, function(Ports)
			local ports = Ports.ports(function() end, native())
			helpers.assert_eq(ports.foreground().app_id, "com.microsoft.VSCode", "bundle id")
			local raising = Ports.ports(function() end, native({ frontmost = function() error("boom") end }))
			helpers.assert_nil(raising.foreground(), "a raising native is no window")
			local none = Ports.ports(function() end, native({ frontmost = function() return nil end }))
			helpers.assert_nil(none.foreground(), "no window")
		end)
	end)

	helpers.it("an unreadable state fails closed on every question", function()
		with_ports({
			paused = function() error("boom") end,
			secure = function() error("boom") end,
		}, function(Ports)
			local ports = Ports.ports(function() end, native({ session_properties = function() error("boom") end }))
			local state = ports.state()
			helpers.assert_eq(state.locked, true, "locked")
			helpers.assert_eq(state.paused, true, "paused")
			helpers.assert_eq(state.secure_field, true, "secure")
		end)
	end)

	helpers.it("a readable idle state lets a click through", function()
		with_ports({}, function(Ports)
			local state = Ports.ports(function() end, native()).state()
			helpers.assert_eq(state.locked, false, "unlocked")
			helpers.assert_eq(state.paused, false, "running")
			helpers.assert_eq(state.secure_field, false, "no secure field")
		end)
	end)

	helpers.it("a locked screen is reported locked", function()
		with_ports({}, function(Ports)
			local locked = native({ session_properties = function() return { CGSSessionScreenIsLocked = true } end })
			helpers.assert_eq(Ports.ports(function() end, locked).state().locked, true, "locked")
		end)
	end)

	helpers.it("a click is one left click of the keep-awake owner and returns the pointer", function()
		with_ports({}, function(Ports, clicks, clicker)
			local moved = {}
			local ports = Ports.ports(function() end,
				native({ set_mouse_position = function(point) moved[#moved + 1] = point end }), clicker)
			helpers.assert_eq(ports.click(10, 20), true, "clicked")
			helpers.assert_eq(#clicks, 1, "one click")
			helpers.assert_eq(clicks[1].owner, "shortcuts.keep_awake", "its own provenance")
			helpers.assert_eq(clicks[1].button, "left", "left button")
			helpers.assert_eq(clicks[1].count, 1, "a single click")
			helpers.assert_eq(clicks[1].x, 10, "x")
			helpers.assert_eq(clicks[1].y, 20, "y")
			helpers.assert_eq(moved[1].x, 5, "the pointer goes back")
		end)
	end)

	helpers.it("a refused click fails and still returns the pointer", function()
		with_ports({ click_ok = false }, function(Ports, _, clicker)
			local moved = {}
			local ports = Ports.ports(function() end,
				native({ set_mouse_position = function(point) moved[#moved + 1] = point end }), clicker)
			helpers.assert_eq(ports.click(1, 2), false, "not clicked")
			helpers.assert_eq(moved[1].x, 5, "the pointer goes back")
		end)
	end)

	helpers.it("the clock is in milliseconds and the languages fall back to none", function()
		with_ports({}, function(Ports)
			local ports = Ports.ports(function() end, native())
			helpers.assert_eq(ports.now_ms(), 3, "3.5 ms floors to 3")
			helpers.assert_eq(ports.languages()[1], "fr-FR", "languages")
			local broken = native({ preferred_languages = function() error("boom") end })
			helpers.assert_eq(#Ports.languages(broken), 0, "none known")
		end)
	end)
end)

helpers.describe("screen-text ports (macOS, pure)", function()
	local function with_text_ports(fn)
		helpers.with_fresh_modules({ TEXT_PORTS }, function()
			package.loaded[TEXT_PORTS] = nil
			fn(require(TEXT_PORTS))
		end)
	end

	helpers.it("the clipboard write counts only when it reads back", function()
		with_text_ports(function(Text)
			local held
			local good = { pasteboard_write = function(text) held = text; return true end, pasteboard_read = function() return held end }
			helpers.assert_eq(Text.set_clipboard("abc", good), true, "read back")
			local lying = { pasteboard_write = function() return true end, pasteboard_read = function() return "other" end }
			helpers.assert_eq(Text.set_clipboard("abc", lying), false, "another text")
			local refusing = { pasteboard_write = function() return false end, pasteboard_read = function() return "abc" end }
			helpers.assert_eq(Text.set_clipboard("abc", refusing), false, "refused write")
			local raising = { pasteboard_write = function() error("boom") end, pasteboard_read = function() return "abc" end }
			helpers.assert_eq(Text.set_clipboard("abc", raising), false, "raising write")
		end)
	end)

	helpers.it("the selection reports whether it started", function()
		with_text_ports(function(Text)
			local seen
			local started = { select_region = function(path) seen = path; return true end }
			helpers.assert_eq(Text.select_region("/tmp/a.png", function() end, started), true, "started")
			helpers.assert_eq(seen, "/tmp/a.png", "path")
			local failed = { select_region = function() error("boom") end }
			helpers.assert_eq(Text.select_region("/tmp/a.png", function() end, failed), false, "raising native")
		end)
	end)
end)

helpers.describe("screen ports hold no OS API", function()
	for _, module_name in ipairs({ PORTS, TEXT_PORTS }) do
		helpers.it(module_name .. " calls no hs.* function", function()
			local source = helpers.read_module_source(module_name)
			helpers.assert_true(type(source) == "string", "readable source")
			local scanned = 0
			for line in source:gmatch("[^\n]+") do
				if not line:match("^%s*%-%-") then
					scanned = scanned + 1
					helpers.assert_true(not line:find("%f[%w]hs%."), "no hs.* call in code: " .. line)
					helpers.assert_true(not line:find("io%.open") and not line:find("os%.execute"), "no io or os call: " .. line)
				end
			end
			helpers.assert_true(scanned > 0, "the scan read code lines of " .. module_name)
		end)
	end
end)

helpers.describe("screen text ports: the display scale of a drawn region (macOS, pure)", function()
	helpers.it("reads the scale of the pointer's screen and answers unknown for what it cannot read", function()
		helpers.with_fresh_modules({ TEXT_PORTS }, function()
			local Text = require(TEXT_PORTS)
			helpers.assert_eq(Text.pointer_screen_scale({ pointer_screen_scale = function() return 2 end }), 2, "Retina")
			helpers.assert_eq(Text.pointer_screen_scale({ pointer_screen_scale = function() return 1 end }), 1, "external")
			helpers.assert_nil(Text.pointer_screen_scale({ pointer_screen_scale = function() return nil end }), "no mode")
			helpers.assert_nil(Text.pointer_screen_scale({ pointer_screen_scale = function() return 0 end }), "zero")
			helpers.assert_nil(Text.pointer_screen_scale({ pointer_screen_scale = function() return "2" end }), "a string")
			helpers.assert_nil(Text.pointer_screen_scale({ pointer_screen_scale = function() error("no screen") end }),
				"a raising native")
		end)
	end)
end)
