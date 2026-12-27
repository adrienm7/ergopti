--- tests/unit/diagnostics/ui/test_global_switcher_guards.lua

--- ==============================================================================
--- MODULE: Global Switcher Probe Boundaries and Attestation Guards
--- DESCRIPTION:
--- The switcher probe trusts nothing it has not attested: a pin of the wrong
--- type, a file that only looked right the second time, a helper answer one byte
--- too long or an application with no process each stops it, while the exact
--- limits it documents are still accepted.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.global_switcher_world")

local TWO_MIB = 2 * 1024 * 1024
local SAFE_INTEGER = 9007199254740991

--- A fault set that also records every status the probe publishes.
local function recording(faults)
	local history = {}
	faults.write = function(world) history[#history + 1] = world.report.status end
	return faults, history
end

--- The world's filesystem, with some answers replaced on one path.
local function attested(path, value)
	return function(_, asked)
		if asked == path then return value end
	end
end

helpers.describe("global switcher probe configuration guards", function()
	helpers.it("refuses to load when the configuration cannot be closed once", function()
		local closes = 0
		local loaded = pcall(World.start, { close = function(_, path)
			if path == World.CONFIG then
				closes = closes + 1
				return closes == 1
			end
		end })
		helpers.assert_eq(loaded, false)
	end)

	helpers.it("accepts a single pin", function()
		local _, report = World.run({ config = function(_, config) config.pins = { config.pins[2] } end })
		helpers.assert_eq(report.status, "observed")
	end)

	-- Each value is one the filesystem port confirms, so only the type check can refuse it.
	for label, case in pairs({
		["a numeric path"] = { pin = { path = 7 } },
		["a textual device"] = { pin = { dev = "7" }, seen = { mode = "file", dev = "7", ino = 2 } },
		["a textual file number"] = { pin = { ino = "2" }, seen = { mode = "file", dev = 7, ino = "2" } },
	}) do
		helpers.it("posts nothing for a pin with " .. label .. " that the file system confirms", function()
			local world, report = World.run({
				config = function(_, config)
					if case.pin.path then config.pins[1].ino = 3 end
					for key, value in pairs(case.pin) do config.pins[1][key] = value end
				end,
				attributes = case.seen and attested("/pin/source", case.seen) or nil,
			})
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(report.status, "refused")
		end)
	end

	for label, first in pairs({
		["on another device"] = { mode = "file", dev = 8, ino = 3 },
		["another file"] = { mode = "file", dev = 7, ino = 9 },
	}) do
		helpers.it("samples nothing when the pinned file was " .. label .. " before it was read", function()
			local looks = 0
			local world = World.run({ attributes = function(_, path)
				if path ~= "/pin/hardware" then return nil end
				looks = looks + 1
				if looks % 2 == 1 then return first end
			end })
			helpers.assert_eq(#world.constructed, 0)
			helpers.assert_eq(world.report.status, "refused")
		end)
	end

end)

helpers.describe("global switcher probe limits and first report", function()
	helpers.it("never asks for more than one byte past 2 MiB of a pinned file", function()
		local largest = 0
		local _, report = World.run({ prepare = function(_, env)
			local open = env.io.open
			env.io.open = function(path, mode)
				local file = open(path, mode)
				local read = file.read
				file.read = function(self, format)
					if math.type(format) == "integer" then largest = math.max(largest, format) end
					return read(self, format)
				end
				return file
			end
		end })
		helpers.assert_eq(report.status, "observed")
		helpers.assert_eq(largest, TWO_MIB + 1)
	end)

	for _, field in ipairs({ "fixture_a", "fixture_b" }) do
		local bundle = field == "fixture_a" and "fixture.a" or "fixture.b"
		helpers.it("refuses " .. field .. " with process 0 even when its bundle matches", function()
			local world, report = World.run({
				config = function(_, config) config[field] = 0 end,
				bundle = function(_, pid) if pid == 0 then return bundle end end,
			}, 1)
			helpers.assert_eq(report.reason, "native_probe_constructor_refused")
			helpers.assert_eq(#world.activations, 0)
		end)

		helpers.it("accepts " .. field .. " with process 1", function()
			local world = World.run({
				config = function(_, config) config[field] = 1 end,
				bundle = function(_, pid) if pid == 1 then return bundle end end,
			}, 1)
			helpers.assert_nil(world.report)
			helpers.assert_eq(#world.activations, 2)
		end)
	end

	helpers.it("publishes a pending report that claims no retirement", function()
		local _, report = World.run({ config = function(_, config) config.hardware = "/pin/other" end }, 3)
		helpers.assert_eq(report.status, "pending")
		helpers.assert_eq(report.reason, "hardware_source_revoked")
		helpers.assert_eq(report.tasks_retired, false)
		helpers.assert_eq(report.tap_retired, false)
		helpers.assert_eq(report.timer_retired, false)
		helpers.assert_eq(report.session_retired, false)
	end)
end)

helpers.describe("global switcher probe receipt boundaries", function()
	helpers.it("refuses a receipt of 513 bytes", function()
		local world, report = World.run({ completion = function(_, out)
			out.stdout = out.stdout .. string.rep(" ", 513 - #out.stdout)
		end })
		helpers.assert_eq(report.reason, "hardware_receipt_refused")
		helpers.assert_eq(#world.posts, 0)
	end)

	helpers.it("refuses a decoder that raises, even with a well formed value", function()
		local world, report = World.run({ decode = function()
			error({ version = 1, request = 1, source = "hid_system", held = {}, flags = 0,
				listen_access = true, post_access = true,
				session = { version = 1, request = 1, source = "combined_session", held = {}, flags = 0 } })
		end })
		helpers.assert_eq(report.reason, "hardware_receipt_refused")
		helpers.assert_eq(#world.posts, 0)
	end)

	helpers.it("refuses a session key list with a hole", function()
		local world, report = World.run({ frame = function(_, value) value.session.held = { 55, nil, 48 } end })
		helpers.assert_eq(report.reason, "session_receipt_refused")
		helpers.assert_eq(#world.posts, 0)
	end)

	helpers.it("refuses a session key past the list even when the counts agree", function()
		local world, report = World.run({ frame = function(_, value)
			value.session.held = { 55, nil, 48, [10] = 1 }
		end })
		helpers.assert_eq(report.reason, "session_receipt_refused")
		helpers.assert_eq(#world.posts, 0)
	end)

	helpers.it("reads the lowest flag bit as no modifier", function()
		local _, report = World.run({ frame = function(_, value)
			value.flags = 1
			value.session.flags = value.session.flags | 1
		end })
		helpers.assert_eq(report.status, "observed")
	end)

	helpers.it("publishes a held modifier as pending before it gives up", function()
		local faults, history = recording({ frame = function(_, value) value.held = { 55 } end })
		World.run(faults)
		helpers.assert_eq(history, { "pending", "refused" })
	end)

	helpers.it("publishes a hardware file revoked before sampling as pending first", function()
		local faults, history = recording({ config = function(_, config) config.hardware = "/pin/other" end })
		World.run(faults)
		helpers.assert_eq(history, { "pending", "refused" })
	end)

	helpers.it("stops counting samples at the largest exact integer", function()
		-- A key held after the first post keeps the probe publishing and sampling.
		local world = World.tick(World.start({ frame = function(w, value)
			if #w.posts > 0 then value.held = { 54 } end
		end }), 12)
		local sampled = #world.constructed
		world.report.hardware_sample_count = SAFE_INTEGER
		World.tick(world, 6)
		helpers.assert_true(#world.constructed > sampled, "no further sample was taken")
		helpers.assert_eq(world.report.hardware_sample_count, SAFE_INTEGER)
	end)
end)

--- Answers one property of every event with a chosen value.
local function property_of(name, value)
	return { property = function(_, _, asked) if asked == name then return value end end }
end

helpers.describe("global switcher probe event identity", function()
	for _, value in ipairs({ SAFE_INTEGER, -SAFE_INTEGER }) do
		helpers.it("records the exact integer " .. value .. " it refused", function()
			local world = World.run(property_of(2, value))
			local tuple = world.report.event_identity[1]
			helpers.assert_eq(tuple.source_pid, value)
			helpers.assert_eq(tuple.pid_available, true)
			helpers.assert_eq(world.report.reason, "native_event_identity_refused")
		end)
	end

	for _, value in ipairs({ 2 ^ 53, -(2 ^ 53), 1.5, "303" }) do
		helpers.it("records no process for " .. tostring(value), function()
			local tuple = World.run(property_of(2, value)).report.event_identity[1]
			helpers.assert_nil(tuple.source_pid)
			helpers.assert_eq(tuple.pid_available, false)
		end)
	end

	helpers.it("accepts an odd private state", function()
		local _, report = World.run(property_of(3, 7))
		helpers.assert_eq(report.status, "observed")
	end)

	helpers.it("refuses a later event from another private state", function()
		local reads = 0
		-- The state is read twice per event: once to admit it, once to record it.
		local world, report = World.run({ property = function(_, _, name)
			if name ~= 3 then return nil end
			reads = reads + 1
			return (reads == 3 or reads == 4) and 9 or 7
		end })
		helpers.assert_eq(world.owner.private_state, 7)
		helpers.assert_eq(report.reason, "native_event_identity_refused")
		-- Tab is never posted: only the Command already down is released.
		helpers.assert_eq(#world.posts, 2)
		helpers.assert_eq(world.posts[2].key, 55)
		helpers.assert_eq(world.posts[2].down, false)
	end)
end)
