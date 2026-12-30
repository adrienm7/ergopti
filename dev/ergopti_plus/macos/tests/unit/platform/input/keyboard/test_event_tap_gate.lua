--- tests/unit/platform/input/keyboard/test_event_tap_gate.lua

--- ==============================================================================
--- MODULE: Event Tap Gate Tests
--- DESCRIPTION:
--- macOS enables no event tap of a process without the Accessibility permission,
--- and one refused tap used to stop the whole boot. These check the gate every
--- owner now goes through: starts wait for the grant in their order, a removal
--- releases the live taps, and a tap serving one action never waits.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A fresh gate over native taps macOS enables only while `mac.trusted`.
--- @param trusted boolean
--- @return table gate, table mac { trusted, started = names in native start order, new(name, options) }
local function harness(trusted)
	local mac = { trusted = trusted, started = {}, natives = {} }
	local Gate = helpers.load_with_stubs("keyboard.adapters.event_tap_gate")
	Gate._reset_for_test()
	_G.hs.eventtap.new = function(types)
		local native = { enabled = false, stops = 0 }
		function native:start()
			if mac.raises then error("native start raised") end
			if mac.trusted and not mac.refuses then
				self.enabled = true
				mac.started[#mac.started + 1] = types.name
			end
			return self
		end
		function native:stop() self.enabled = false; self.stops = self.stops + 1; return self end
		function native:isEnabled() return self.enabled end
		mac.natives[types.name] = native
		return native
	end
	function mac.new(name, options) return Gate.new({ name = name }, function() end, options) end
	return Gate, mac
end

helpers.describe("event tap gate (boot-without-accessibility)", function()
	helpers.it("is the native tap while macOS lets taps run", function()
		local _, mac = harness(true)
		local tap = mac.new("keys")
		helpers.assert_eq(tap:isEnabled(), false)
		helpers.assert_true(tap:start() == tap, "start answers the tap, as Hammerspoon's does")
		helpers.assert_eq(tap:isEnabled(), true)
		helpers.assert_true(tap:stop() == tap)
		helpers.assert_eq(mac.natives.keys.enabled, false)
	end)

	helpers.it("answers what macOS answers when an open gate's tap does not enable", function()
		local _, mac = harness(false)
		local tap = mac.new("keys")
		tap:start()
		helpers.assert_eq(tap:isEnabled(), false, "a refusal is never hidden while the gate is open")
		mac.raises = true
		helpers.assert_eq((pcall(tap.start, tap)), false, "nor is an error")
	end)

	helpers.it("records the starts while closed and runs them in order with the grant", function()
		local Gate, mac = harness(false)
		helpers.assert_eq(Gate.close("test"), true)
		local first, second, third, dropped = mac.new("first"), mac.new("second"), mac.new("third"), mac.new("dropped")
		second:start(); first:start(); dropped:start(); third:start()
		helpers.assert_eq(first:isEnabled(), true, "an owner's start commits: the tap is asked for")
		dropped:stop()
		helpers.assert_eq(dropped:isEnabled(), false, "a switch turned off meanwhile stays off")
		helpers.assert_eq(#mac.started, 0, "macOS was asked nothing")
		mac.trusted = true
		helpers.assert_eq(Gate.open("test"), true)
		helpers.assert_eq(table.concat(mac.started, ","), "second,first,third",
			"macOS gives events to the last started tap first, so the order is the owners'")
		helpers.assert_eq(Gate.open("again"), false)
	end)

	helpers.it("releases every live tap when the permission is removed, and starts them again", function()
		local Gate, mac = harness(true)
		local keys, off = mac.new("keys"), mac.new("off")
		keys:start(); off:start(); off:stop()
		mac.trusted = false
		helpers.assert_eq(Gate.close("removed"), true)
		helpers.assert_eq(mac.natives.keys.enabled, false, "a live tap could hold the user's keys")
		helpers.assert_eq(keys:isEnabled(), true, "its owner still asks for it")
		mac.trusted = true
		Gate.open("granted")
		helpers.assert_eq(mac.natives.keys.enabled, true)
		helpers.assert_eq(mac.natives.off.enabled, false)
	end)

end)

helpers.describe("event tap gate: refusals and listeners (boot-without-accessibility)", function()
	helpers.it("refuses a tap that serves one action instead of running it later", function()
		local Gate, mac = harness(true)
		local live = mac.new("live", { waits = false })
		live:start()
		Gate.close("removed")
		helpers.assert_eq(live:isEnabled(), false)
		local late = mac.new("late", { waits = false })
		late:start()
		helpers.assert_eq(late:isEnabled(), false, "the action is refused now")
		late:stop()
		Gate.open("granted")
		helpers.assert_eq(mac.natives.live.enabled, false, "a click asked for before the removal never fires")
		helpers.assert_eq(mac.natives.late.enabled, false)
	end)

	helpers.it("tries again a tap macOS still refuses right after the grant", function()
		local Gate, mac = harness(true)
		Gate.close("test")
		local tap = mac.new("keys")
		tap:start()
		mac.refuses = true
		Gate.open("granted")
		helpers.assert_eq(tap:isEnabled(), false, "its owner's watchdog reads the truth")
		helpers.assert_eq(Gate.retry_refused(), 1)
		mac.refuses = false
		helpers.assert_eq(Gate.retry_refused(), 0)
		helpers.assert_eq(tap:isEnabled(), true)
	end)

	helpers.it("tells each listener after the taps moved, whatever another one does", function()
		local Gate, mac = harness(true)
		local heard = {}
		mac.new("keys"):start()
		Gate.on_change("broken", function() error("listener") end)
		Gate.on_change("reader", function(open)
			heard[#heard + 1] = tostring(open) .. ":" .. tostring(mac.natives.keys.enabled)
		end)
		Gate.on_change("reader", function(open)
			heard[#heard + 1] = "new " .. tostring(open) .. ":" .. tostring(mac.natives.keys.enabled)
		end)
		local kept = mac.new("kept")
		kept:start()
		Gate.close("removed")
		Gate.open("granted")
		helpers.assert_eq(#heard, 2, "a name registered again replaces its listener")
		helpers.assert_eq(heard[1], "new false:false")
		helpers.assert_eq(heard[2]:sub(1, 8), "new true")
	end)

	helpers.it("never keeps a tap its owner dropped", function()
		local Gate, mac = harness(true)
		Gate.close("test")
		local weak = setmetatable({ mac.new("dropped") }, { __mode = "v" })
		weak[1]:start()
		collectgarbage(); collectgarbage()
		helpers.assert_nil(weak[1])
		mac.trusted = true
		Gate.open("granted")
		helpers.assert_eq(#mac.started, 0)
	end)

	helpers.it("hands its owner an answer that is no tap", function()
		local Gate = harness(true)
		for _, answer in ipairs({ "tap", false }) do
			_G.hs.eventtap.new = function() return answer end
			helpers.assert_eq(Gate.new({}, function() end), answer, "a wrapper would hide the failed construction")
		end
	end)

	helpers.it("leaves a missing native capability missing", function()
		local Gate = harness(true)
		_G.hs.eventtap.new = function() return { start = function(self) return self end } end
		local tap = Gate.new({}, function() end)
		helpers.assert_nil(tap.isEnabled, "an owner that probes for it must see it is absent")
		_G.hs.eventtap.new = function() return nil end
		helpers.assert_nil(Gate.new({}, function() end))
	end)
end)

helpers.describe("every event tap goes through the gate (boot-without-accessibility)", function()
	-- One owner that skips it brings back the refused start that stopped the boot,
	-- and a live tap nobody releases when the permission is removed.
	-- An exempt call says why on its line or the line above, so a moved file keeps
	-- its exemption: `-- ungated-tap-ok: <reason>`.
	local EXEMPT = "%-%- ungated%-tap%-ok: %S"

	helpers.it("constructs none elsewhere", function()
		local root = helpers.driver_root()
		local listing = assert(io.popen("cd '" .. root .. "' && grep -rnE -B1 'eventtap\\.new\\(' --include='*.lua' . "
			.. "| grep -v '^\\./tests/'"))
		local direct, exempt, previous = {}, 0, ""
		for line in listing:lines() do
			local path, code = line:match("^%./([^:]+):%d+:(.*)$")
			if path and not code:match("^%s*%-%-") and not code:match('"[^"]*eventtap%.new[^"]*"') then
				if code:match(EXEMPT) or previous:match(EXEMPT) then
					exempt = exempt + 1
				else
					direct[#direct + 1] = path
				end
			end
			previous = line
		end
		listing:close()
		helpers.assert_true(exempt > 0, "the scan must at least find the gate's own tap")
		helpers.assert_eq(#direct, 0, "use the event tap gate in " .. table.concat(direct, ", "))
	end)
end)
