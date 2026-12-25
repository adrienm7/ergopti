--- tests/unit/core/ui/test_cursor_window_policy.lua

--- ==============================================================================
--- MODULE: Cursor Window Policy (Linux)
--- DESCRIPTION:
--- The snapshot packet decoder, field by field and at each numeric limit, and
--- the choice, lease and acknowledgement of the window under the pointer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Policy = require("core.ui.engine.cursor_window_policy")

local WINDOW_KEYS = { "WINDOW", "X", "Y", "WIDTH", "HEIGHT", "SCREEN", "DESKTOP", "ELIGIBLE" }

local function window(id, overrides)
	local w = { id = id, WINDOW = tostring(id), X = "100", Y = "100", WIDTH = "500", HEIGHT = "400",
		SCREEN = "0", DESKTOP = "0", ELIGIBLE = "1" }
	for key, value in pairs(overrides or {}) do w[key] = value or nil end
	return w
end

local function spec(overrides)
	local s = {
		source = { "source", "ROOT=900" },
		pointer = { "X=150", "Y=200", "SCREEN=0", "WINDOW=101" },
		monitors = { " 0: +*LEFT 1000/300x800/240+0+0  LEFT", " 1: +RIGHT 1000/300x800/240+1000+0  RIGHT" },
		active = "101",
		desktop = "0",
		stacking = "0x65, 102",
		windows = { window(101), window(102, { X = "200" }) },
		tail = {},
	}
	for key, value in pairs(overrides or {}) do s[key] = value end
	return s
end

local function add_window(add, w)
	add(w.header or ("window " .. w.id))
	for _, key in ipairs(WINDOW_KEYS) do
		if w[key] then add(key .. "=" .. w[key]) end
	end
	for _, line in ipairs(w.extra or {}) do add(line) end
	add(w.footer or "end_window")
end

--- The source, pointer, monitor, active and focus sections.
local function add_head(add, s)
	for _, line in ipairs(s.source or {}) do add(line) end
	add(s.pointer_title or "pointer")
	for _, line in ipairs(s.pointer) do add(line) end
	add(s.monitors_title or "monitors", s.count or ("Monitors: " .. #s.monitors))
	for _, line in ipairs(s.monitors) do add(line) end
	add(s.active_title or "active", s.active)
	if s.focus then
		add("focus")
		for _, line in ipairs(s.focus) do add(line) end
		add(s.end_focus or "end_focus")
	end
end

local function packet(overrides)
	local s = spec(overrides)
	local lines = {}
	local function add(...) for _, line in ipairs({ ... }) do lines[#lines + 1] = line end end
	add_head(add, s)
	add(s.desktop_title or "desktop", s.desktop, s.stacking_title or "stacking", s.stacking)
	for _, w in ipairs(s.windows) do add_window(add, w) end
	add(s.final or "end_snapshot")
	for _, line in ipairs(s.tail) do add(line) end
	return table.concat(lines, "\n") .. "\n"
end

local function parse(overrides) return Policy.parse_snapshot(packet(overrides)) end

local function accepted(overrides, what)
	local snapshot = parse(overrides)
	helpers.assert_eq(type(snapshot), "table", what .. " is accepted")
	return snapshot
end

local function refused(overrides, what)
	helpers.assert_nil(parse(overrides), what .. " is refused")
end

helpers.describe("cursor window snapshot decoding", function()
	helpers.it("names the transport files in order", function()
		helpers.assert_eq(Policy.TRANSPORT_NAMES, { "initial", "acknowledged", "request", "permit", "digest" })
	end)

	helpers.it("decodes every field of a whole packet", function()
		local snapshot = accepted(nil, "the reference packet")
		helpers.assert_eq(snapshot, {
			root = 900, active = 101, desktop = 0, focus_chain = {}, order = { 101, 102 },
			pointer = { x = 150, y = 200, screen = 0 },
			monitor = { id = "0", name = "+*LEFT", outputs = "LEFT", x = 0, y = 0, width = 1000, height = 800 },
			windows = {
				[101] = { x = 100, y = 100, width = 500, height = 400, desktop = 0, eligible = true, screen = 0 },
				[102] = { x = 200, y = 100, width = 500, height = 400, desktop = 0, eligible = true, screen = 0 },
			},
		})
		helpers.assert_nil(accepted({ source = false }, "a packet without source").root)
	end)

	helpers.it("needs a whole newline terminated packet and nothing after it", function()
		local text = packet()
		for _, value in ipairs({ 1, false, {}, "", "\n", text:sub(1, -2), text .. "x", text .. "x\n", text .. "\n" }) do
			helpers.assert_nil(Policy.parse_snapshot(value))
		end
		helpers.assert_nil(Policy.parse_snapshot(nil))
		helpers.assert_nil(Policy.parse_snapshot(text:gsub("end_snapshot\n", "")))
		refused({ final = "end" }, "another terminator")
		refused({ tail = { "" } }, "a blank tail")
	end)

	helpers.it("refuses a section under another name", function()
		for _, key in ipairs({ "pointer_title", "monitors_title", "active_title", "desktop_title", "stacking_title" }) do
			refused({ [key] = "other" }, key)
		end
	end)

	helpers.it("reads the root as a window id", function()
		helpers.assert_eq(accepted({ source = { "source", "ROOT=1" } }, "root 1").root, 1)
		helpers.assert_eq(accepted({ source = { "source", "ROOT=4294967295" } }, "largest root").root, 4294967295)
		for _, line in ipairs({ "ROOT=0", "ROOT=4294967296", "ROOT=0x10", "ROOT=", "BOOT=900" }) do
			refused({ source = { "source", line } }, line)
		end
	end)

	helpers.it("needs exactly the pointer's integers", function()
		local base = { "X=150", "Y=200", "SCREEN=0" }
		accepted({ pointer = base }, "a pointer without window")
		for index = 1, 3 do
			local lines = { base[1], base[2], base[3] }
			table.remove(lines, index)
			refused({ pointer = lines }, "a pointer without " .. base[index])
		end
		for _, extra in ipairs({ "X=150", "FOO=1", "X=a", "WINDOW=1.5", "window=1", "" }) do
			local lines = { base[1], base[2], base[3], extra }
			refused({ pointer = lines }, "extra line " .. extra)
		end
		refused({ pointer = { "X=150", "Y=200", "SCREEN=-1" } }, "a negative screen")
		refused({ pointer = { "X=-", "Y=200", "SCREEN=0" } }, "a bare minus")
		local far = { " 0: A 100/1x100/1+2147483600+-2147483647 A" }
		local snapshot = accepted({ pointer = { "X=2147483647", "Y=-2147483647", "SCREEN=1" },
			monitors = { " 0: A 100/1x100/1+2147483600-2147483647 A" } }, "the largest integers")
		helpers.assert_eq(snapshot.pointer, { x = 2147483647, y = -2147483647, screen = 1 })
		refused({ pointer = { "X=2147483648", "Y=0", "SCREEN=0" },
			monitors = { " 0: A 100/1x100/1+2147483600+0 A" } }, "one past the largest integer")
		refused({ pointer = { "X=0", "Y=-2147483648", "SCREEN=0" },
			monitors = { " 0: A 100/1x100/1+0-2147483647 A" } }, "one past the smallest integer")
		refused({ monitors = far }, "a doubled offset sign")
	end)

end)

helpers.describe("cursor window snapshot displays and focus", function()
	helpers.it("decodes each monitor row in order", function()
		local snapshot = accepted({ pointer = { "X=1500", "Y=5", "SCREEN=0" },
			monitors = { "0:   L 10/1x10/1+0+0", "  1: R_2 1000/300x800/240+1000-3  DP-1 a.b:c_d  " } }, "two monitors")
		helpers.assert_eq(snapshot.monitor,
			{ id = "1", name = "R_2", outputs = "DP-1 a.b:c_d", x = 1000, y = -3, width = 1000, height = 800 })
		local rows = spec().monitors
		for _, count in ipairs({ "Monitors: 0", "Monitors: 3", "Monitors: -1", "Monitors: x", "Monitor: 2" }) do
			refused({ count = count }, count)
		end
		refused({ monitors = { rows[1], rows[1] } }, "a repeated id")
		refused({ monitors = { (rows[1]:gsub(" 0:", " 1:")) } }, "an id that does not start at zero")
		for _, bad in ipairs({ " 0: L 1000/3x800/2+0+0 a!b", " 0: L 1000/3x800/2+0+0 a,b", " 0: L 0/3x800/2+0+0 L",
			" 0: L 1000/3x0/2+0+0 L", " 0: L 1000x800+0+0 L" }) do
			refused({ pointer = { "X=0", "Y=0", "SCREEN=0" }, monitors = { bad } }, bad)
		end
	end)

	helpers.it("needs the pointer inside exactly one display", function()
		local one = { " 0: L 100/1x50/1+10+20 L" }
		local function at(x, y) return { pointer = { "X=" .. x, "Y=" .. y, "SCREEN=0" }, monitors = one } end
		accepted(at(10, 20), "the top left pixel")
		accepted(at(109, 69), "the bottom right pixel")
		refused(at(9, 20), "left of the display")
		refused(at(110, 20), "right of the display")
		refused(at(10, 19), "above the display")
		refused(at(10, 70), "below the display")
		refused({ monitors = { " 0: L 1000/1x800/1+0+0 L", " 1: M 1000/1x800/1+100+0 M" } }, "two displays under the pointer")
	end)

	helpers.it("reads the active window in decimal or hexadecimal", function()
		helpers.assert_eq(accepted({ active = "0x65" }, "hex").active, 101)
		helpers.assert_eq(accepted({ active = "0x66" }, "hex two").active, 102)
		for _, value in ipairs({ "0", "0x0", "103", "x65", "0x", "101x", "1.5", "-101" }) do
			refused({ active = value }, "active " .. value)
		end
		local big = window(4294967295)
		accepted({ active = "4294967295", stacking = "4294967295", windows = { big } }, "the largest id")
		refused({ active = "4294967296", stacking = "4294967296", windows = { window(4294967296) } }, "an id past 32 bits")
	end)

	helpers.it("admits a focus ancestry only when it ends at the named root", function()
		helpers.assert_eq(accepted({ focus = { "501", "0x65", "900" } }, "an ancestry").focus_chain, { 501, 101, 900 })
		refused({ focus = { "900", "501" } }, "a root that is not last")
		refused({ focus = {} }, "an empty ancestry")
		refused({ focus = { "501", "501", "900" } }, "a repeated ancestor")
		refused({ focus = { "0", "900" } }, "an invalid ancestor")
		refused({ focus = { "900" }, source = false }, "an ancestry without root")
		refused({ focus = { "900" }, end_focus = "end" }, "an unterminated ancestry")
		local chain = {}
		for index = 1, 64 do chain[index] = tostring(1000 + index) end
		chain[65] = "900"
		helpers.assert_eq(#accepted({ focus = chain }, "65 ancestors").focus_chain, 65)
		table.insert(chain, 1, "2000")
		refused({ focus = chain }, "66 ancestors")
	end)

	helpers.it("reads a non-negative desktop", function()
		helpers.assert_eq(accepted({ desktop = "3" }, "desktop 3").desktop, 3)
		for _, value in ipairs({ "-1", "x", "" }) do refused({ desktop = value }, "desktop " .. value) end
	end)

end)

helpers.describe("cursor window snapshot window list", function()
	helpers.it("reads a stacking list of distinct windows holding the active one", function()
		helpers.assert_eq(accepted({ stacking = "101 102" }, "spaces").order, { 101, 102 })
		for _, value in ipairs({ ",101, 102", "101, 102,", "101,,102", "101, , 102", " , 101, 102", "101, 102 , ",
			"101, 101", "101, x", "0, 101", "", "102" }) do
			refused({ stacking = value }, "stacking '" .. value .. "'")
		end
	end)

	helpers.it("needs each window's block in stacking order", function()
		refused({ windows = { window(102), window(101) } }, "windows out of order")
		refused({ windows = { window(101) } }, "a missing window")
		refused({ windows = { window(101, { header = "windows 101" }), window(102) } }, "a wrong header")
		refused({ windows = { window(101, { footer = "end" }), window(102) } }, "an unterminated block")
		helpers.assert_eq(accepted({ windows = { window(101, { header = "window 0x65" }), window(102) } },
			"a hex header").windows[101].width, 500)
	end)

	helpers.it("needs every geometry field and refuses any other", function()
		for _, key in ipairs(WINDOW_KEYS) do
			refused({ windows = { window(101, { [key] = false }), window(102) } }, "a window without " .. key)
		end
		for _, extra in ipairs({ "FOO=1", "X=100", "UNAVAILABLE=1" }) do
			refused({ windows = { window(101, { extra = { extra } }), window(102) } }, "extra " .. extra)
		end
		for key, values in pairs({ WINDOW = { "103", "0" }, X = { "2147483648" }, Y = { "2147483648" },
			WIDTH = { "0", "-1" }, HEIGHT = { "0", "-1" }, SCREEN = { "-1" }, DESKTOP = { "-2", "4294967294" },
			ELIGIBLE = { "2", "-1" } }) do
			for _, value in ipairs(values) do
				refused({ windows = { window(101, { [key] = value }), window(102) } }, key .. "=" .. value)
			end
		end
	end)

	helpers.it("keeps negative positions, sticky desktops and eligibility", function()
		local snapshot = accepted({ windows = {
			window(101, { X = "-7", Y = "-8", WIDTH = "1", HEIGHT = "1", DESKTOP = "4294967295", SCREEN = "2", ELIGIBLE = "0" }),
			window(102, { DESKTOP = "-1" }) } }, "unusual values")
		helpers.assert_eq(snapshot.windows[101],
			{ x = -7, y = -8, width = 1, height = 1, desktop = -1, eligible = false, screen = 2 })
		helpers.assert_eq(snapshot.windows[102].desktop, -1)
	end)

	helpers.it("leaves an unavailable window out, and only a lone marker means it", function()
		local function gone(extra) return { id = 101, extra = extra } end
		local snapshot = accepted({ windows = { gone({ "UNAVAILABLE=1" }), window(102) } }, "an unavailable window")
		helpers.assert_nil(snapshot.windows[101])
		helpers.assert_eq(snapshot.order, { 101, 102 })
		refused({ windows = { gone({ "UNAVAILABLE=0" }), window(102) } }, "another marker value")
		refused({ windows = { gone({ "UNAVAILABLE=1", "X=1" }), window(102) } }, "a mixed block")
		refused({ windows = { window(101, { extra = { "UNAVAILABLE=0" } }), window(102) } }, "a full block marked 0")
	end)
end)

-- Monitor 0..999 x 0..799; the active window 101 is below 102 and 103.
local function snapshot()
	local function geometry(x, y) return { x = x, y = y, width = 100, height = 50, desktop = 0, eligible = true, screen = 0 } end
	return {
		root = 900, active = 101, desktop = 0, focus_chain = { 102, 900 },
		pointer = { x = 5, y = 5, screen = 0 },
		monitor = { id = "0", name = "L", outputs = "L", x = 0, y = 0, width = 1000, height = 800 },
		order = { 101, 103, 102 },
		windows = { [101] = geometry(10, 10), [102] = geometry(20, 20), [103] = geometry(30, 30) },
	}
end

local function changed(mutate)
	local value = snapshot()
	mutate(value)
	return value
end

helpers.describe("cursor window candidate", function()
	helpers.it("takes the topmost eligible window other than the active one", function()
		helpers.assert_eq(Policy.candidate(snapshot()), 102)
		helpers.assert_eq(Policy.candidate(changed(function(s) s.active = 102 end)), 103)
		helpers.assert_eq(Policy.candidate(changed(function(s) s.order = { 103, 102, 101 } end)), 102)
		helpers.assert_eq(Policy.candidate(changed(function(s) s.order = { 102, 101, 103 } end)), 103)
		helpers.assert_nil(Policy.candidate(changed(function(s) s.order = { 101 } end)))
		helpers.assert_eq(Policy.candidate(changed(function(s) s.order = { 102 } end)), 102)
	end)

	helpers.it("skips a window that is gone, ineligible, elsewhere or on another desktop", function()
		for name, mutate in pairs({
			gone = function(s) s.windows[102] = nil end,
			ineligible = function(s) s.windows[102].eligible = false end,
			screen = function(s) s.windows[102].screen = 1 end,
			desktop = function(s) s.windows[102].desktop = 1 end,
		}) do
			helpers.assert_eq(Policy.candidate(changed(mutate)), 103, name)
		end
		helpers.assert_eq(Policy.candidate(changed(function(s) s.windows[102].desktop = -1 end)), 102)
	end)

	helpers.it("keeps a window whose centre is on the pointer's display", function()
		local function at(x, y) return Policy.candidate(changed(function(s)
			s.order = { 102 }
			s.monitor = { x = 100, y = 200, width = 1000, height = 800 }
			s.windows[102].x, s.windows[102].y = x, y
		end)) end
		-- The window is 100 by 50, so its centre is 50 right and 25 down.
		helpers.assert_eq(at(50, 175), 102)
		helpers.assert_eq(at(49, 175), nil)
		helpers.assert_eq(at(50, 174), nil)
		helpers.assert_eq(at(1049, 974), 102)
		helpers.assert_eq(at(1050, 974), nil)
		helpers.assert_eq(at(1049, 975), nil)
	end)
end)

helpers.describe("cursor window lease", function()
	helpers.it("holds while root, screen, desktop and display are unchanged", function()
		helpers.assert_eq(Policy.same_source(snapshot(), snapshot()), true)
		helpers.assert_eq(Policy.same_source(snapshot(), changed(function(s) s.active = 102 end)), true)
		for name, mutate in pairs({
			root = function(s) s.root = 901 end,
			screen = function(s) s.pointer.screen = 1; s.windows[101].screen = 1 end,
			desktop = function(s) s.desktop = 1 end,
			id = function(s) s.monitor.id = "1" end,
			name = function(s) s.monitor.name = "R" end,
			outputs = function(s) s.monitor.outputs = "R" end,
			x = function(s) s.monitor.x = 1 end,
			y = function(s) s.monitor.y = 1 end,
			width = function(s) s.monitor.width = 999 end,
			height = function(s) s.monitor.height = 799 end,
			active_gone = function(s) s.windows[101] = nil end,
			active_screen = function(s) s.windows[101].screen = 1 end,
		}) do
			helpers.assert_eq(Policy.same_source(snapshot(), changed(mutate)), false, name)
		end
		helpers.assert_eq(Policy.same_source(nil, snapshot()), false)
		helpers.assert_eq(Policy.same_source(snapshot(), nil), false)
		local rootless = changed(function(s) s.root = nil end)
		helpers.assert_eq(Policy.same_source(rootless, rootless), false)
	end)

	helpers.it("revalidates only the same active window and the same target", function()
		helpers.assert_eq(Policy.revalidated(snapshot(), snapshot(), 102), true)
		helpers.assert_eq(Policy.revalidated(snapshot(), snapshot(), 103), false)
		helpers.assert_eq(Policy.revalidated(snapshot(), changed(function(s) s.active = 103 end), 102), false)
		helpers.assert_eq(Policy.revalidated(snapshot(), changed(function(s) s.desktop = 1 end), 102), false)
	end)

	local function focused(mutate)
		return changed(function(s)
			s.active = 102
			if mutate then mutate(s) end
		end)
	end
	local function acknowledged(mutate, target) return Policy.acknowledged(snapshot(), focused(mutate), target or 102) end

	helpers.it("acknowledges only the target focused and placed on the pointer's display", function()
		helpers.assert_eq(acknowledged(), true)
		helpers.assert_eq(acknowledged(function(s) s.focus_chain = { 1, 102, 900 } end), true)
		helpers.assert_eq(acknowledged(function(s) s.windows[102].desktop = -1 end), true)
		for name, mutate in pairs({
			other_active = function(s) s.active = 103 end,
			lease = function(s) s.root = 901 end,
			no_focus = function(s) s.focus_chain = nil end,
			other_focus = function(s) s.focus_chain = { 103, 900 } end,
			gone = function(s) s.windows[102] = nil end,
			ineligible = function(s) s.windows[102].eligible = false end,
			screen = function(s) s.windows[102].screen = 1 end,
			desktop = function(s) s.windows[102].desktop = 1 end,
		}) do
			helpers.assert_eq(acknowledged(mutate), false, name)
		end
	end)

	helpers.it("requires the focused target's centre on the display", function()
		local function at(x, y)
			local first = changed(function(s) s.monitor = { id = "0", name = "L", outputs = "L", x = 100, y = 200, width = 1000, height = 800 } end)
			local current = focused(function(s)
				s.monitor = { id = "0", name = "L", outputs = "L", x = 100, y = 200, width = 1000, height = 800 }
				s.windows[102].x, s.windows[102].y = x, y
			end)
			return Policy.acknowledged(first, current, 102)
		end
		helpers.assert_eq(at(50, 175), true)
		helpers.assert_eq(at(49, 175), false)
		helpers.assert_eq(at(50, 174), false)
		helpers.assert_eq(at(1049, 974), true)
		helpers.assert_eq(at(1050, 974), false)
		helpers.assert_eq(at(1049, 975), false)
	end)
end)

helpers.describe("cursor window snapshot refusals past the guards", function()
	helpers.it("takes no number that is not written as a whole decimal", function()
		for _, value in ipairs({ "1.5", "0x1", " 1", "1e1" }) do refused({ desktop = value }, "desktop " .. value) end
		refused({ active = "101.0" }, "a decimal active window")
		refused({ stacking = "101.0, 102" }, "a decimal stacked window")
	end)

	helpers.it("refuses a broken monitor even when the pointer is on another", function()
		local first = " 0: L 1000/1x800/1+0+0 L"
		for _, row in ipairs({ " 1: M 0/1x800/1+5000+0 M", " 1: M 100/1x0/1+5000+0 M",
			" 1: M 9999999999/1x100/1+5000+0 M", " 1: M 100/1x9999999999/1+5000+0 M",
			" 1: M 100/1x100/1+5000+9999999999 M" }) do
			refused({ monitors = { first, row } }, row)
		end
		accepted({ monitors = { first, " 1: M 1/1x1/1+5000+0 M" } }, "a one pixel monitor beside")
	end)

	helpers.it("refuses a window stacked twice even with a block for each", function()
		refused({ stacking = "101, 101", windows = { window(101), window(101) } }, "a repeated window")
	end)

	helpers.it("does not revalidate across another root", function()
		local function value()
			return { root = 900, active = 1, desktop = 0, pointer = { x = 0, y = 0, screen = 0 },
				monitor = { id = "0", name = "L", outputs = "L", x = 0, y = 0, width = 100, height = 100 },
				order = { 2, 1 }, windows = { [1] = { screen = 0 },
					[2] = { x = 0, y = 0, width = 10, height = 10, desktop = 0, eligible = true, screen = 0 } } }
		end
		local other = value()
		other.root = 901
		helpers.assert_eq(Policy.revalidated(value(), value(), 2), true)
		helpers.assert_eq(Policy.revalidated(value(), other, 2), false)
	end)
end)
