--- tests/unit/platform/input/evdev_reader/test_source_owners.lua

--- ==============================================================================
--- MODULE: evdev Reader, source owners
--- DESCRIPTION:
--- A source owner is an opaque lease on one opening of one native device. These
--- cases state who can get one, what it proves (input rights, cleanup rights, the
--- same opening), what ends each proof, and what retiring it closes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local A, B = "/dev/input/event3", "/dev/input/event4"

--- Runs a case over two keyboards, the first held in slot "a".
local function with_held(body)
	Kernel.with_reader({ [A] = {}, [B] = {} }, function(reader, kernel)
		Kernel.hold(reader, A, "a")
		body(reader, kernel)
	end)
end

--- What a lease proves with its own observer and the module's own ports.
--- @return table proofs { input, cleanup, same_open }
local function proofs(reader, lease, observer)
	return { reader.source_owner_current(lease, observer, reader.capture_source_owner, reader.source_owner_current,
		reader.retire_source) }
end

local NOTHING = { false, false, false }




-- ===================================
-- ===================================
-- ======= 1/ Capture ================
-- ===================================
-- ===================================

helpers.describe("evdev_reader source owner capture", function()
	helpers.it("leases open native devices only", function()
		with_held(function(reader, kernel)
			local lease, observer = reader.capture_source_owner("a")
			helpers.assert_eq({ lease, type(observer) }, { {}, "function" }, "the lease shows nothing of the device")
			helpers.assert_nil(reader.capture_source_owner("never opened"))
			helpers.assert_nil(reader.capture_source_owner(), "the keyboard slot is not open")
			helpers.assert_eq(reader.open(B), true)
			helpers.assert_eq(type(reader.capture_source_owner()), "table", "the keyboard is the default slot")
			local inside = "not asked"
			kernel.before.read = function() inside = reader.capture_source_owner("a") end
			reader.read_event("a")
			helpers.assert_nil(inside, "no lease from inside a system call")
			reader.close("a")
			helpers.assert_nil(reader.capture_source_owner("a"), "a closed device has no owner")
		end)
	end)

	helpers.it("leases nothing of a hand-made backend", function()
		Kernel.with_reader({}, function(reader)
			reader._set_backend({ open = function() return 3 end, ioctl = function() return true end })
			Kernel.hold(reader, A)
			helpers.assert_nil(reader.capture_source_owner())
		end)
	end)

	helpers.it("leases nothing once a close is owed", function()
		with_held(function(reader, kernel)
			Kernel.hold(reader, B, "b")
			local lease, observer = reader.capture_source_owner("b")
			kernel.faults.close = function() return -1, 5 end
			helpers.assert_eq(reader.close("a"), false)
			helpers.assert_nil(reader.capture_source_owner("a"))
			helpers.assert_nil(reader.capture_source_owner("b"), "another device's descriptor may have been reused")
			helpers.assert_eq(proofs(reader, lease, observer), NOTHING)
			helpers.assert_eq(reader.source_owner_current(lease), false)
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 2/ Proofs =================
-- ===================================
-- ===================================

helpers.describe("evdev_reader source owner proofs", function()
	helpers.it("grants input rights to a grabbed device only", function()
		with_held(function(reader)
			local lease, observer = reader.capture_source_owner("a")
			helpers.assert_eq({ reader.source_owner_current(lease) }, { true })
			helpers.assert_eq(proofs(reader, lease, observer), { true, true, true })
			reader.open(B, "watched")
			local pointer, pointer_observer = reader.capture_source_owner("watched")
			helpers.assert_eq({ reader.source_owner_current(pointer) }, { false })
			helpers.assert_eq(proofs(reader, pointer, pointer_observer), { false, true, true }, "a pointer keeps cleanup rights")
			reader.grab("watched")
			helpers.assert_eq(reader.source_owner_current(pointer), false, "a later grab does not enrich an older lease")
			helpers.assert_eq(reader.source_owner_current((reader.capture_source_owner("watched"))), true)
		end)
	end)

	helpers.it("proves nothing when any of the four witnesses is missing or foreign", function()
		with_held(function(reader)
			local lease, observer = reader.capture_source_owner("a")
			local genuine = { observer, reader.capture_source_owner, reader.source_owner_current, reader.retire_source }
			for position = 1, 4 do
				for name, witness in pairs({ foreign = function() return true end, missing = false }) do
					local given = { genuine[1], genuine[2], genuine[3], genuine[4] }
					given[position] = witness or nil
					helpers.assert_eq({ reader.source_owner_current(lease, given[1], given[2], given[3], given[4]) }, NOTHING,
						name .. " witness " .. position)
				end
				local alone = { [position] = genuine[position] }
				helpers.assert_eq({ reader.source_owner_current(lease, alone[1], alone[2], alone[3], alone[4]) }, NOTHING,
					"witness " .. position .. " alone")
			end
		end)
	end)

	helpers.it("proves nothing for a lease that was altered, forged or belongs to another device", function()
		with_held(function(reader)
			Kernel.hold(reader, B, "b")
			local lease, observer = reader.capture_source_owner("a")
			local other = reader.capture_source_owner("b")
			helpers.assert_eq(proofs(reader, other, observer), NOTHING, "another device's lease")
			helpers.assert_eq(proofs(reader, {}, observer), NOTHING, "a forged lease")
			helpers.assert_eq(reader.source_owner_current({}), false)
			lease.extra = 1
			helpers.assert_eq(proofs(reader, lease, observer), NOTHING, "a lease with a field")
			helpers.assert_eq({ reader.source_owner_current(lease), reader.retire_source(lease) }, { false, false })
			lease.extra = nil
			setmetatable(lease, {})
			helpers.assert_eq(proofs(reader, lease, observer), NOTHING, "a lease with a metatable")
			helpers.assert_eq({ reader.source_owner_current(lease), reader.retire_source(lease) }, { false, false })
			setmetatable(lease, nil)
			helpers.assert_eq(proofs(reader, lease, observer), { true, true, true }, "and all again once it is itself")
		end)
	end)
end)

helpers.describe("evdev_reader source owner lifetime", function()
	helpers.it("keeps two leases of one opening apart", function()
		with_held(function(reader)
			local first, first_observer = reader.capture_source_owner("a")
			local second, second_observer = reader.capture_source_owner("a")
			helpers.assert_eq(proofs(reader, first, second_observer), NOTHING)
			helpers.assert_eq(proofs(reader, second, second_observer), { true, true, true })
			helpers.assert_eq(first_observer(second, reader.capture_source_owner, reader.source_owner_current,
				reader.retire_source), false, "an observer knows its own lease only")
		end)
	end)

	helpers.it("proves nothing while one of the module's own ports is replaced", function()
		with_held(function(reader)
			local lease, observer = reader.capture_source_owner("a")
			local ports = { reader.capture_source_owner, reader.source_owner_current, reader.retire_source }
			local current = reader.source_owner_current
			for _, name in ipairs({ "capture_source_owner", "source_owner_current", "retire_source" }) do
				local original = reader[name]
				reader[name] = function() return true end
				helpers.assert_eq(observer(lease, ports[1], ports[2], ports[3]), false, name)
				helpers.assert_eq({ current(lease, observer, ports[1], ports[2], ports[3]) }, NOTHING, name)
				local position = name == "capture_source_owner" and 1 or name == "source_owner_current" and 2 or 3
				local given = { ports[1], ports[2], ports[3] }
				given[position] = reader[name]
				helpers.assert_eq(observer(lease, given[1], given[2], given[3]), false, name .. ", handed over as genuine")
				reader[name] = original
				helpers.assert_eq(observer(lease, ports[1], ports[2], ports[3]), true, name .. " restored")
			end
		end)
	end)

	helpers.it("ends input and cleanup rights at an ungrab, but not the opening", function()
		with_held(function(reader, kernel)
			local lease, observer = reader.capture_source_owner("a")
			local inside
			kernel.before.ioctl = function() inside = proofs(reader, lease, observer) end
			reader.ungrab("a")
			helpers.assert_eq(inside, NOTHING, "nothing is proved from inside a system call")
			kernel.before.ioctl = nil
			helpers.assert_eq(proofs(reader, lease, observer), { false, false, true })
			reader.grab("a")
			helpers.assert_eq(proofs(reader, lease, observer), { false, false, true }, "a second grab gives no old right back")
			helpers.assert_eq(reader.source_owner_current((reader.capture_source_owner("a"))), false,
				"input needs the held keys to be read again first")
		end)
	end)

	helpers.it("ends every proof at a close, whatever takes the slot next", function()
		with_held(function(reader)
			local lease, observer = reader.capture_source_owner("a")
			reader.close("a")
			helpers.assert_eq(proofs(reader, lease, observer), NOTHING)
			Kernel.hold(reader, A, "a")
			helpers.assert_eq(proofs(reader, lease, observer), NOTHING, "the same device, opened again, is another source")
			helpers.assert_eq(reader.source_owner_current(lease), false)
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Retirement =============
-- ===================================
-- ===================================

helpers.describe("evdev_reader source retirement", function()
	helpers.it("closes the leased device once and acknowledges every later request", function()
		with_held(function(reader, kernel)
			local lease = reader.capture_source_owner("a")
			reader.close = function() error("the public close is not the original") end
			helpers.assert_eq({ reader.retire_source(lease) }, { true })
			helpers.assert_nil(kernel.files[0], "the descriptor is closed")
			helpers.assert_eq(reader.is_open("a"), false)
			Kernel.hold(reader, B, "a")
			local before = #kernel.calls
			helpers.assert_eq({ reader.retire_source(lease) }, { true }, "an acknowledged close stays acknowledged")
			helpers.assert_eq(#kernel.calls, before)
			helpers.assert_eq(reader.device_path("a"), B, "the successor in the slot is untouched")
		end)
	end)

	helpers.it("acknowledges a device closed by its slot", function()
		with_held(function(reader)
			local lease = reader.capture_source_owner("a")
			reader.close("a")
			helpers.assert_eq(reader.retire_source(lease), true)
			helpers.assert_eq(reader.retire_source({}), false, "an unknown lease retires nothing")
		end)
	end)

	helpers.it("retires a device whose input rights already ended", function()
		with_held(function(reader, kernel)
			local lease = reader.capture_source_owner("a")
			reader.ungrab("a")
			helpers.assert_eq(reader.retire_source(lease), true)
			helpers.assert_nil(kernel.files[0])
		end)
	end)

	helpers.it("waits for the system call in progress", function()
		with_held(function(reader, kernel)
			local lease, inside = reader.capture_source_owner("a"), nil
			kernel.before.read = function() inside = reader.retire_source(lease) end
			reader.read_event("a")
			helpers.assert_eq(inside, false)
			helpers.assert_eq(reader.is_open("a"), true)
		end)
	end)

	helpers.it("never retries a close that was not acknowledged", function()
		with_held(function(reader, kernel)
			local lease = reader.capture_source_owner("a")
			kernel.faults.close = function() return -1, 5 end
			helpers.assert_eq({ reader.retire_source(lease) }, { false })
			kernel.faults.close = nil
			local before = #kernel.calls
			helpers.assert_eq(reader.retire_source(lease), false)
			helpers.assert_eq(#kernel.calls, before)
		end)
	end)
end)
