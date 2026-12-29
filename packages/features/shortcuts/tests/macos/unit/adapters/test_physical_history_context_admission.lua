--- tests/unit/shortcuts/adapters/test_physical_history_context_admission.lua

--- ==============================================================================
--- MODULE: Accepted context construction (macOS)
--- DESCRIPTION:
--- The adapter borrows only complete capabilities: a malformed owner, timebase,
--- scope or native calendar builds no projection.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.adapters.physical_history_context_world")

--- Asserts construction raises with a message.
local function raises(w, message)
	local ok, reason = pcall(w.create)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(reason):find(message, 1, true) ~= nil, message .. " / " .. tostring(reason))
end

helpers.describe("accepted context construction: owner and timebase", function()
	helpers.it("(context-new) needs an owner object and a scope table", function()
		World.run(function(w)
			w.owner = "owner"
			raises(w, "Missing accepted native context owner")
		end)
		World.run(function(w)
			w.scopes = 4
			raises(w, "Missing accepted native context owner")
		end)
	end)

	helpers.it("(context-new) takes only a plain version 1 mach timebase", function()
		for _, case in ipairs({
			{ "Missing accepted native timebase", function(w) w.info = nil end },
			{ "Missing accepted native timebase", function(w) setmetatable(w.info, {}) end },
			{ "Invalid accepted native clock domain", function(w) w.info.version = 2 end },
			{ "Invalid accepted native clock domain", function(w) w.info.domain = "other" end },
			{ "Invalid accepted native clock timebase", function(w) w.info.numer = 0 end },
			{ "Invalid accepted native clock timebase", function(w) w.info.denom = 1.5 end },
			{ "Invalid accepted native clock timebase", function(w) w.info.numer = 4294967296 end },
			{ "Invalid accepted native clock timebase", function(w) w.info.denom = "3" end },
			{ "Invalid accepted native clock timebase", function(w) w.info.numer = math.huge end },
			{ "Invalid accepted native clock timebase", function(w) w.info.denom = 0 / 0 end },
			{ "Missing accepted native clock scale", function(w) w.info.numer = nil end },
			{ "Missing accepted native clock scale", function(w) w.info.denom = nil end },
		}) do
			World.run(function(w)
				case[2](w)
				raises(w, case[1])
			end)
		end
	end)

	helpers.it("(context-new) takes the whole 32 bit range of each scale", function()
		World.run(function(w)
			w.info.numer, w.info.denom = 1, 4294967295
			helpers.assert_true(w.create() ~= nil)
			w.info.numer, w.info.denom = 4294967295, 1
			helpers.assert_true(w.create() ~= nil)
		end)
	end)
end)

helpers.describe("accepted context construction: scopes and natives", function()
	helpers.it("(context-new) names the first missing scope port", function()
		for _, case in ipairs({
			{ "identity", function(w) w.capture.identity = nil end },
			{ "current", function(w) w.capture.current = 1 end },
			{ "admitted", function(w) w.capture.admitted = nil end },
			{ "clock", function(w) w.capture.clock = nil end },
			{ "read", function(w) w.clock.read = nil end },
			{ "resolve_interval", function(w) w.history.resolve_interval = nil end },
			{ "retained_count", function(w) w.history.retained_count = nil end },
			{ "stop", function(w) w.history.stop = nil end },
		}) do
			World.run(function(w)
				case[2](w)
				raises(w, "Missing accepted native scope port: " .. case[1])
			end)
		end
	end)

	helpers.it("(context-new) refuses an absent or wrapped scope", function()
		for _, breakage in ipairs({
			function(w) w.scopes.capture = nil end,
			function(w) w.scopes.clock = "clock" end,
			function(w) setmetatable(w.clock, {}) end,
			function(w) setmetatable(w.history, {}) end,
		}) do
			World.run(function(w)
				breakage(w)
				raises(w, "Missing actual accepted context scope")
			end)
		end
	end)

	helpers.it("(context-new) needs the three native calendar functions", function()
		for _, breakage in ipairs({
			function(w) w.timer.absoluteTime = function() return 1 end end,
			function(w) w.timer.secondsSinceEpoch = nil end,
			function(w) w.calendar.date = function() return "" end end,
			function(w) w.root.timer = nil end,
			function() rawset(_G, "hs", nil) end,
			function() rawset(_G, "os", nil) end,
		}) do
			World.run(function(w)
				breakage(w)
				local projection, reason = w.create()
				helpers.assert_eq(projection, nil)
				helpers.assert_eq(reason, "accepted_native_calendar_unavailable")
			end)
		end
	end)

	helpers.it("(context-new) needs both native identities", function()
		for _, name in ipairs({ "capture_token", "clock_token" }) do
			World.run(function(w)
				w[name] = "not an identity"
				local projection, reason = w.create()
				helpers.assert_eq(projection, nil)
				helpers.assert_eq(reason, "accepted_native_identity_unavailable")
			end)
		end
	end)
end)
