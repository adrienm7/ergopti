--- tests/unit/shortcuts/adapters/test_physical_history_context_revocation.lua

--- ==============================================================================
--- MODULE: Accepted context answers and revocation (macOS)
--- DESCRIPTION:
--- A permitted press gets the app and the native local date. Any change of the
--- borrowed natives, identities, lease or timebase stops the history for good;
--- a capture not yet admitted only denies, without stopping anything.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.adapters.physical_history_context_world")

local ALLOWED = { allowed = true, app = "Original" }
local DENIED = { allowed = false }

--- Asserts a permitted press and its exact accepted date.
local function assert_permitted(w, projection)
	local expected = os.date("%Y-%m-%d %H:%M:%S", 1000) .. ".250"
	helpers.assert_eq(projection.context("20"), { allowed = true, app = ALLOWED.app, timestamp = expected })
end

--- Denied, stopped once on the capture identity, and never revived.
local function assert_revoked(w, projection, restore)
	helpers.assert_eq(projection.context("20"), DENIED)
	helpers.assert_eq(w.stops[1], "capture")
	if restore then restore() end
	helpers.assert_eq(projection.context("20"), DENIED)
	helpers.assert_eq(projection.context_interval("20", "30"), DENIED)
	helpers.assert_eq(#w.stops, 1, "a revoked context asks nothing more of its history")
end

helpers.describe("accepted context answers", function()
	helpers.it("(context-read) gives the app and the local date of the accepted press", function()
		World.run(function(w)
			local projection = w.project()
			assert_permitted(w, projection)
			helpers.assert_eq(w.resolved, { true, true, 20, 20 })
			helpers.assert_eq(w.read_identity, true)
			helpers.assert_eq(projection.context_interval("20", "30"), { allowed = true })
			helpers.assert_eq(w.resolved, { true, true, 20, 30 })
			helpers.assert_eq(w.stops, {})
		end)
	end)

	helpers.it("(context-read) denies, without stopping, a capture not yet admitted or clocked", function()
		for _, case in ipairs({
			function(w) w.admitted = nil end,
			function(w) w.observed = nil end,
		}) do
			World.run(function(w)
				local projection = w.project()
				local admitted, observed = w.admitted, w.observed
				case(w)
				helpers.assert_eq(projection.context("20"), DENIED)
				helpers.assert_eq(w.stops, {})
				w.admitted, w.observed = admitted, observed
				assert_permitted(w, projection)
			end)
		end
	end)

	helpers.it("(context-read) revokes when an admitted lease is withdrawn or replaced", function()
		for _, change in ipairs({
			function(w) w.admitted = nil end,
			function(w) w.admitted = {} end,
			function(w) w.convert = function(ticks) return tonumber(ticks) end end,
		}) do
			World.run(function(w)
				local projection = w.project()
				assert_permitted(w, projection)
				local admitted, convert = w.admitted, w.convert
				change(w)
				assert_revoked(w, projection, function() w.admitted, w.convert = admitted, convert end)
			end)
		end
	end)

	helpers.it("(context-read) revokes on a withdrawn identity, scope or timebase", function()
		for _, change in ipairs({
			function(w) w.capture_token = {} end,
			function(w) w.clock_token = {} end,
			function(w) w.clock_live = false end,
			function(w) w.capture_live = false end,
			function(w) w.observed = "clock" end,
			function(w) w.convert = "convert" end,
			function(w) w.observed.version = 2 end,
			function(w) w.observed.domain = "other" end,
			function(w) w.observed.numer = 1 end,
			function(w) w.observed.denom = 1 end,
		}) do
			World.run(function(w)
				local projection = w.project()
				change(w)
				helpers.assert_eq(projection.context("20"), DENIED)
				helpers.assert_eq(#w.stops >= 1, true)
			end)
		end
	end)
end)

helpers.describe("accepted context native bindings", function()
	helpers.it("(context-binding) revokes for good when a native is swapped", function()
		for _, swap in ipairs({
			function(w) rawset(_G, "hs", { timer = w.timer }) return function() rawset(_G, "hs", w.root) end end,
			function(w) w.root.timer = { absoluteTime = w.absolute, secondsSinceEpoch = w.seconds }
				return function() w.root.timer = w.timer end end,
			function(w) w.timer.absoluteTime = os.time return function() w.timer.absoluteTime = w.absolute end end,
			function(w) w.timer.secondsSinceEpoch = os.time
				return function() w.timer.secondsSinceEpoch = w.seconds end end,
			function(w) local copy = {} for k, v in pairs(w.calendar) do copy[k] = v end rawset(_G, "os", copy)
				return function() rawset(_G, "os", w.calendar) end end,
			function(w) w.calendar.date = os.time return function() w.calendar.date = w.date end end,
		}) do
			World.run(function(w)
				local projection = w.project()
				local restore = swap(w)
				assert_revoked(w, projection, restore)
			end)
		end
	end)

	helpers.it("(context-binding) rechecks everything after reading the capture clock", function()
		for _, during in ipairs({
			function(w) w.timer.absoluteTime = os.time end,
			function(w) w.clock_live = false end,
			function(w) w.capture_live = false end,
			function(w) w.admitted = {} end,
		}) do
			World.run(function(w)
				local projection = w.project()
				w.hooks.capture_clock = function() during(w) end
				helpers.assert_eq(projection.context("20"), DENIED)
				helpers.assert_eq(w.stops[1], "capture")
			end)
		end
	end)
end)

--- Reenters the projection from inside one native port, once.
local function reentering(name, body)
	World.run(function(w)
		local projection = w.project()
		w.hooks[name] = function()
			w.hooks[name] = nil
			w.inner = projection.context("20")
			w.at_reentry = {}
			for key, count in pairs(w.calls) do w.at_reentry[key] = count end
		end
		body(w, projection)
	end)
end

helpers.describe("accepted context reentry", function()
	helpers.it("(context-reentry) asks nothing more of a scope once a port reentered it", function()
		for _, case in ipairs({
			{ port = "clock_identity", next = "clock_current", skip = 2 },
			{ port = "admitted", next = "capture_clock" },
			{ port = "capture_clock", next = "clock_current" },
		}) do
			World.run(function(w)
				local projection = w.project()
				local seen
				w.hooks[case.port] = function(count)
					if count < (case.skip or 1) then return end
					w.hooks[case.port] = nil
					helpers.assert_eq(projection.context("20"), DENIED)
					seen = w.calls[case.next] or 0
				end
				helpers.assert_eq(projection.context("20"), DENIED)
				helpers.assert_eq(w.calls[case.next] or 0, seen, case.port)
				helpers.assert_eq(w.stops[1], "capture")
			end)
		end
	end)

	helpers.it("(context-reentry) does not revive after a reentry", function()
		reentering("wall", function(w, projection)
			helpers.assert_eq(pcall(projection.context, "20"), false)
			helpers.assert_eq(w.inner, DENIED)
			helpers.assert_eq(projection.context("20"), DENIED)
		end)
	end)
end)

helpers.describe("accepted context revocation at every step", function()
	helpers.it("(context-sweep) never dates a press revoked at any step, and says where", function()
		local messages = {}
		for step = 1, 40 do
			World.run(function(w)
				local projection = w.project()
				w.hooks.clock_current = function(count) if count == step then w.clock_live = false end end
				local ok, answer = pcall(projection.context, "20")
				if ok and (w.calls.clock_current or 0) >= step then helpers.assert_eq(answer, DENIED, "step " .. step) end
				if not ok then messages[(tostring(answer):match("[^:]*$"):gsub("^ Accepted native context was ", ""):gsub("^ ", ""))] = true end
			end)
		end
		helpers.assert_eq(messages, {
			["revoked"] = true,
			["revoked before reading"] = true,
			["revoked during reading"] = true,
			["revoked during wall sampling"] = true,
			["revoked during local formatting"] = true,
			["Accepted native calendar binding changed"] = true,
			["Accepted native capture is unavailable"] = true,
			["Invalid accepted original native timestamp"] = true,
		})
	end)
end)

helpers.describe("accepted context native samples", function()
	local function refused(message, change)
		World.run(function(w)
			local projection = w.project()
			change(w)
			local ok, reason = pcall(projection.context, "20")
			helpers.assert_eq(ok, false, message)
			helpers.assert_true(tostring(reason):find(message, 1, true) ~= nil, message .. " / " .. tostring(reason))
			helpers.assert_eq(w.stops, { "capture" })
		end)
	end

	helpers.it("(context-sample) refuses an unusable clock sample with the clock's own reason", function()
		refused("Invalid accepted native observation clock", function(w) w.now = -1 end)
		refused("Invalid accepted native observation clock", function(w) w.now = 1.5 end)
		refused("clock_subscription_revoked", function(w) w.now, w.read_reason = nil, "clock_subscription_revoked" end)
	end)

	helpers.it("(context-sample) refuses a wall clock or calendar that cannot date the press", function()
		refused("Invalid accepted native wall sample", function(w) w.wall = -1 end)
		refused("Invalid accepted native wall sample", function(w) w.wall = math.huge end)
		refused("Invalid accepted native wall sample", function(w) w.wall = "now" end)
		refused("Accepted native calendar binding changed", function(w)
			w.hooks.read = function(count) if count == 2 then w.now = 499 end end
		end)
		World.run(function(w)
			w.calendar.date = World.native(function() return nil end)
			local ok, reason = pcall(w.project().context, "20")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("Invalid accepted native local calendar", 1, true) ~= nil,
				tostring(reason))
		end)
	end)

	helpers.it("(context-sample) dates a press at the epoch and at an unmoved clock", function()
		World.run(function(w)
			w.wall = 0
			local decision = w.project().context("20")
			helpers.assert_eq(decision.timestamp, os.date("%Y-%m-%d %H:%M:%S", 0) .. ".000")
		end)
		World.run(function(w)
			w.now = 0
			helpers.assert_eq(w.project().context("20").allowed, true)
		end)
	end)

	helpers.it("(context-sample) refuses an original timestamp the capture cannot convert", function()
		for _, value in ipairs({ -1, 2.5, "9" }) do
			World.run(function(w)
				w.convert = function() return value end
				local ok, reason = pcall(w.project().context, "20")
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(reason):find("Invalid accepted", 1, true) ~= nil, tostring(reason))
			end)
		end
	end)
end)

helpers.describe("accepted context during one check", function()
	helpers.it("(context-recheck) revokes on a change that is gone by the next check", function()
		for label, change in pairs({
			binding = { function(w) w.timer.absoluteTime = os.time end, function(w) w.timer.absoluteTime = w.absolute end },
			clock = { function(w) w.clock_live = false end, function(w) w.clock_live = true end },
			capture = { function(w) w.capture_live = false end, function(w) w.capture_live = true end },
			lease = { function(w) w.kept, w.admitted = w.admitted, {} end, function(w) w.admitted = w.kept end },
		}) do
			World.run(function(w)
				local projection = w.project()
				w.hooks.capture_clock = function()
					w.hooks.capture_clock = nil
					change[1](w)
					w.hooks.capture_identity = function() w.hooks.capture_identity = nil change[2](w) end
				end
				helpers.assert_eq(projection.context("20"), DENIED, label)
				helpers.assert_eq(w.stops[1], "capture", label)
			end)
		end
	end)

	helpers.it("(context-recheck) revokes a dead scope even while nothing is admitted", function()
		for _, change in ipairs({ "clock_live", "capture_live" }) do
			World.run(function(w)
				local projection = w.project()
				w[change], w.admitted = false, nil
				helpers.assert_eq(projection.context("20"), DENIED)
				helpers.assert_eq(w.stops, { "capture" }, change)
			end)
		end
	end)

	helpers.it("(context-recheck) samples nothing more once a port reentered the projection", function()
		for _, port in ipairs({ "admitted", "capture_clock" }) do
			for step = 1, 40 do
				World.run(function(w)
					local projection = w.project()
					local reads
					w.hooks[port] = function(count)
						if count ~= step then return end
						helpers.assert_eq(projection.context("20"), DENIED)
						reads = { w.calls.read or 0, w.calls.wall or 0 }
					end
					pcall(projection.context, "20")
					if reads then helpers.assert_eq({ w.calls.read or 0, w.calls.wall or 0 }, reads, port .. " " .. step) end
				end)
			end
		end
	end)

	helpers.it("(context-recheck) keeps the milliseconds of an odd second and a zero timestamp", function()
		World.run(function(w)
			w.wall = 1001.9995
			local decision = w.project().context("20")
			helpers.assert_eq(decision.timestamp, os.date("%Y-%m-%d %H:%M:%S", 1001) .. ".999")
		end)
		World.run(function(w)
			helpers.assert_eq(w.project().context("0").allowed, true)
		end)
	end)
end)
