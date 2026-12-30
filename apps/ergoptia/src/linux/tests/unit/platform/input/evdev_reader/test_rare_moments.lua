--- tests/unit/platform/input/evdev_reader/test_rare_moments.lua

--- ==============================================================================
--- MODULE: evdev Reader, rare moments
--- DESCRIPTION:
--- What the reader still promises when a device is lost, collected, asked twice
--- or changed between two steps: a right that ended is never given again, and the
--- current event keeps its proof for as long as it is the current one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local A, B = "/dev/input/event3", "/dev/input/event4"
local DROPPED, REPORT = Kernel.event(0, 3, 0), Kernel.event(0, 0, 0)

--- Runs a case over two devices, the first held in slot "a".
local function with_held(queue, body)
	local devices = { [A] = { queue = queue or {}, keys = { 30 } }, [B] = { queue = {}, keys = { 42 }, number = 0x0d43 } }
	Kernel.with_reader(devices, function(reader, kernel)
		Kernel.hold(reader, A, "a")
		body(reader, kernel, devices)
	end)
end

--- Four places of which the second is empty: the length still counts four.
local function holed(first)
	local list = {}
	for _, value in ipairs({ first, 1, 1, 1 }) do list[#list + 1] = value end
	list[2] = nil
	helpers.assert_eq(#list, 4, "the hole is inside the list")
	return list
end

--- Collects everything nothing holds any more.
local function collect()
	-- Compiled traces hold what they inlined, whoever dropped it.
	if type(jit) == "table" then jit.flush() end
	collectgarbage(); collectgarbage()
end





-- ====================================
-- ====================================
-- ======= 1/ The Current Event =======
-- ====================================
-- ====================================

helpers.describe("evdev_reader current event", function()
	helpers.it("keeps its proof while the caller holds it, whatever is collected", function()
		local stamp = 1764612345 * 1000000 + 987654
		with_held({ Kernel.event(1, 30, 1, stamp) }, function(reader)
			local event = reader.read_event("a")
			collect()
			local receipt = reader.capture_event(event, "a")
			helpers.assert_eq(type(receipt), "table", "the event is still the one that was read")
			helpers.assert_eq(reader.event_view(receipt).timestamp_us, stamp)
		end)
	end)

	helpers.it("proves nothing more once it was altered, not even with its device's owner", function()
		with_held({ Kernel.event(1, 30, 1) }, function(reader)
			local event = reader.read_event("a")
			local receipt = reader.capture_event(event, "a")
			local lease, observer = reader.capture_source_owner("a")
			local function proved()
				return reader.source_current(receipt, lease, observer, reader.capture_source_owner,
					reader.source_owner_current, reader.retire_source)
			end
			helpers.assert_eq(proved(), true)
			event.code = 31
			helpers.assert_eq(proved(), false)
		end)
	end)

	helpers.it("leaves no held-key receipt behind once its owner dropped it", function()
		with_held(nil, function(reader)
			local kept = setmetatable({}, { __mode = "v" })
			;(function() kept[1] = reader.capture_pressed_keys("a", 40) end)()
			collect()
			helpers.assert_nil(kept[1])
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Recovery ===============
-- ===================================
-- ===================================

helpers.describe("evdev_reader recovery", function()
	helpers.it("still waits for the report when a dropped queue is grabbed again", function()
		with_held({ DROPPED }, function(reader, kernel)
			reader.ungrab("a")
			reader.read_event("a")
			helpers.assert_eq(reader.grab("a"), true)
			helpers.assert_eq(reader.reconcile_sources({ "a" }, function() return true end), false, "the queue is still being dropped")
			kernel.devices[A].queue[1] = REPORT
			reader.read_event("a")
			helpers.assert_eq(reader.reconcile_sources({ "a" }, function() return true end), true)
		end)
	end)

	helpers.it("trusts no keyboard the kernel refused to give back, until it is taken again", function()
		with_held({ DROPPED, REPORT }, function(reader, kernel)
			kernel.faults.ioctl = function(_, request) if request == reader.EVIOCGRAB then return -1, Kernel.ERRNO.EINVAL end end
			helpers.assert_eq(reader.ungrab("a"), false)
			kernel.faults.ioctl = nil
			reader.read_event("a"); reader.read_event("a")
			local function restore() return true end
			helpers.assert_eq(reader.reconcile_sources({ "a" }, restore), false, "who holds the keyboard is not known")
			helpers.assert_eq({ reader.ungrab("a"), reader.grab("a") }, { true, true })
			helpers.assert_eq(reader.reconcile_sources({ "a" }, restore), true)
		end)
	end)

	helpers.it("refuses a list with a hole inside its length", function()
		with_held(nil, function(reader)
			local lease = reader.capture_source_owner("a")
			reader.ungrab("a"); reader.grab("a")
			local restored = 0
			local function restore() restored = restored + 1; return true end
			helpers.assert_eq(reader.reconcile_sources(holed("a"), restore), false)
			helpers.assert_eq(reader.reconcile_sources({ "a", "a", "a", "a" }, restore, holed(lease)), false)
			helpers.assert_eq(restored, 0)
		end)
	end)

	helpers.it("is refused once any port it relies on was replaced", function()
		with_held(nil, function(reader)
			reader.ungrab("a"); reader.grab("a")
			for _, name in ipairs({ "capture_source_owner", "source_owner_current", "retire_source", "reconcile_sources",
				"capture_pressed_keys", "pressed_keys_view", "pressed_keys_current" }) do
				local original = reader[name]
				local reconcile = reader.reconcile_sources
				reader[name] = function() end
				helpers.assert_eq(reconcile({ "a" }, function() return true end), false, name)
				reader[name] = original
			end
			helpers.assert_eq(reader.reconcile_sources({ "a" }, function() return true end), true)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Questions ==============
-- ===================================
-- ===================================

helpers.describe("evdev_reader questions", function()
	helpers.it("answers a second grab like the first one", function()
		with_held(nil, function(reader, kernel)
			local before = #kernel.calls
			helpers.assert_eq(reader.grab("a"), true)
			helpers.assert_eq(#kernel.calls, before, "the kernel is not asked again")
		end)
	end)

	helpers.it("does not name a device while the close of another one is owed", function()
		with_held(nil, function(reader, kernel)
			reader.open(B, "b")
			helpers.assert_eq(reader.device_identity("b"), tostring(0x0d43))
			local identify = package.loaded.luv.fs_fstat
			package.loaded.luv.fs_fstat = function(fd)
				kernel.faults.close = function() return -1, Kernel.ERRNO.EBADF end
				reader.close("a")
				return identify(fd)
			end
			local device, reason = reader.device_identity("b")
			package.loaded.luv.fs_fstat = identify
			helpers.assert_nil(device)
			helpers.assert_contains(reason, "changed")
		end)
	end)

	helpers.it("does not name a device its backend was bound again under", function()
		with_held(nil, function(reader)
			reader.close("a")
			local backend = { open = function() return 7 end, close = function() return true end }
			backend.device_number = function() reader._set_backend(backend); return 0x0d43 end
			reader._set_backend(backend)
			reader.open("/dev/input/event9", "t")
			local device, reason = reader.device_identity("t")
			helpers.assert_nil(device, "the place it was asked about is empty now")
			helpers.assert_contains(reason, "changed")
		end)
	end)

	helpers.it("passes on what a raising port said", function()
		with_held(nil, function(reader)
			helpers.assert_eq(reader._set_backend({ open = function() return 7 end, close = function() return true end,
				read_abs = function() error("the axis is gone", 0) end,
				read_mt_slots = function() error("the slots are gone", 0) end }), false, "a native device is open")
			reader.close("a")
			reader._set_backend({ open = function() return 7 end, close = function() return true end,
				read_abs = function() error("the axis is gone", 0) end,
				read_mt_slots = function() error("the slots are gone", 0) end })
			reader.open("/dev/input/event9", "t")
			helpers.assert_eq({ reader.abs_info("t", 0) }, { nil, "the axis is gone" })
			helpers.assert_eq({ reader.mt_slot_values("t", 0x35, 2) }, { nil, "the slots are gone" })
		end)
	end)

	helpers.it("lets no other device open while one opens", function()
		with_held(nil, function(reader, kernel)
			local inside
			kernel.before.open = function()
				kernel.before.open = nil
				inside = { reader.open(B, "c"), reader.is_open("c") }
			end
			helpers.assert_eq(reader.open(B, "b"), true)
			helpers.assert_eq(inside, { false, false })
		end)
	end)

	helpers.it("keeps its backend once a close is owed", function()
		with_held(nil, function(reader, kernel)
			kernel.faults.close = function() return -1, Kernel.ERRNO.EBADF end
			helpers.assert_eq(reader.close("a"), false)
			helpers.assert_eq(reader._set_backend({}), false, "its descriptor may still be open")
		end)
	end)
end)

helpers.describe("evdev_reader waits of a hand-made backend", function()
	helpers.it("needs a port that waits, and an answer that is yes or no", function()
		with_held(nil, function(reader)
			reader.close("a")
			local begun = 0
			local companion = { begin = function() begun = begun + 1 end, finish = function() end }
			local backend = { open = function() return 7 end, close = function() return true end }
			reader._set_backend(backend)
			reader.open("/dev/input/event9", "t")
			helpers.assert_nil(reader.wait_any_readable(5, { companion }))
			helpers.assert_eq(begun, 0, "no companion is opened for a wait that cannot be")
			backend.poll_many = function() return 1, true end
			helpers.assert_eq({ reader.wait_any_readable(5) }, {}, "a count is no answer")
			backend.poll_many = function() return true, true end
			helpers.assert_eq({ reader.wait_any_readable(5) }, { true, true })
			local inside
			backend.poll_many = function() inside = reader._reset_backend(); return true, true end
			reader.wait_any_readable(5)
			helpers.assert_eq({ inside, reader.is_open("t") }, { false, true }, "a wait under way keeps its backend")
		end)
	end)
end)
