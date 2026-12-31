--- tests/unit/platform/input/evdev_reader/test_reconciliation.lua

--- ==============================================================================
--- MODULE: evdev Reader, reconciliation after lost input
--- DESCRIPTION:
--- After an ungrab or a queue the kernel dropped, the held keys are unknown.
--- reconcile_sources() reads them again for a whole set of devices, hands them to
--- the caller, and gives input rights back to all of them or to none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local A, B = "/dev/input/event3", "/dev/input/event4"

--- Runs a case over two held keyboards, "a" regrabbed and so in need of recovery.
--- @param body function Called with (reader, kernel, leases): the owners captured before.
local function with_recovery(body)
	local devices = {
		[A] = { leds = { 0, 15 }, queue = {} },
		[B] = { leds = { 1 }, queue = {} },
	}
	Kernel.with_reader(devices, function(reader, kernel)
		Kernel.hold(reader, A, "a"); Kernel.hold(reader, B, "b")
		local leases = { (reader.capture_source_owner("a")), (reader.capture_source_owner("b")) }
		helpers.assert_eq({ reader.ungrab("a"), reader.grab("a") }, { true, true })
		-- Pressed once the keyboards are taken: those held before are released first.
		devices[A].keys, devices[B].keys = { 0, 29, 0x2ff }, { 42 }
		body(reader, kernel, leases)
	end)
end

--- Whether a device may give input now.
local function admitted(reader, slot)
	local lease = reader.capture_source_owner(slot)
	return lease ~= nil and reader.source_owner_current(lease)
end

--- Checks that a reconciliation is refused before anything is asked or restored.
local function assert_refused(reader, kernel, message, ...)
	local before = #kernel.calls
	helpers.assert_eq(reader.reconcile_sources(...), false, message)
	helpers.assert_eq(#kernel.calls, before, message .. ": nothing is asked of the kernel")
	helpers.assert_eq(admitted(reader, "a"), false, message .. ": no input right is given")
end

local function not_restored() error("a refused reconciliation restored something") end
local function accept() return true end




-- ===================================
-- ===================================
-- ======= 1/ Requests ===============
-- ===================================
-- ===================================

helpers.describe("evdev_reader reconciliation requests", function()
	helpers.it("takes a dense list of distinct open slots and a function", function()
		with_recovery(function(reader, kernel)
			local calls = 0
			local tagged = setmetatable({ "a", "b" }, { __index = function() calls = calls + 1 end })
			for message, slots in pairs({
				["not a table"] = "a", ["a number"] = 5, ["a table with a metatable"] = tagged, ["an empty list"] = {},
				["a named entry"] = { "a", "b", extra = "b" }, ["entry zero"] = { [0] = "b", "a" },
				["a fractional entry"] = { "a", "b", [1.5] = "b" }, ["a slot twice"] = { "a", "a" },
				["an unknown slot"] = { "a", "never opened" }, ["a far entry"] = { "a", "b", [40] = "b" },
			}) do assert_refused(reader, kernel, message, slots, not_restored) end
			assert_refused(reader, kernel, "no restore function", { "a", "b" }, true)
			helpers.assert_eq(calls, 0, "no metamethod of the caller runs")
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, accept), true, "and the plain request is served")
		end)
	end)

	helpers.it("takes one original owner per slot, in the same order", function()
		with_recovery(function(reader, kernel, leases)
			local a, b = leases[1], leases[2]
			for message, originals in pairs({
				["not a table"] = 5, ["a table with a metatable"] = setmetatable({ a, b }, {}), ["too few"] = { a },
				["too many"] = { a, b, b }, ["a named entry"] = { a, b, extra = b }, ["entry zero"] = { a, b, [0] = b },
				["a fractional entry"] = { a, b, [1.5] = b }, ["a far entry"] = { a, b, [40] = b },
				["swapped"] = { b, a }, ["forged"] = { a, {} }, ["the same owner twice"] = { a, a },
			}) do assert_refused(reader, kernel, message, { "a", "b" }, not_restored, originals) end
			b.extra = 1
			assert_refused(reader, kernel, "an altered owner", { "a", "b" }, not_restored, leases)
			b.extra = nil
			setmetatable(b, {})
			assert_refused(reader, kernel, "an owner with a metatable", { "a", "b" }, not_restored, leases)
			setmetatable(b, nil)
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, accept, leases), true)
		end)
	end)

	helpers.it("refuses the owner of an earlier opening", function()
		with_recovery(function(reader, kernel, leases)
			reader.close("b")
			Kernel.hold(reader, B, "b")
			assert_refused(reader, kernel, "a reopened device", { "a", "b" }, not_restored, leases)
		end)
	end)
end)

helpers.describe("evdev_reader reconciliation preconditions", function()
	helpers.it("needs every device open, grabbed and native", function()
		with_recovery(function(reader, kernel)
			helpers.assert_eq(reader.close("b"), true)
			assert_refused(reader, kernel, "a closed device", { "a", "b" }, not_restored)
			reader.open(B, "b")
			assert_refused(reader, kernel, "a watched device", { "a", "b" }, not_restored)
			reader.grab("b"); reader.ungrab("b")
			assert_refused(reader, kernel, "a released device", { "a", "b" }, not_restored)
		end)
	end)

	helpers.it("has nothing to do for devices that lost nothing", function()
		with_recovery(function(reader, kernel)
			local before = #kernel.calls
			helpers.assert_eq(reader.reconcile_sources({ "b" }, not_restored), false)
			helpers.assert_eq(#kernel.calls, before)
			helpers.assert_eq(admitted(reader, "b"), true, "and they keep their rights")
		end)
	end)

	helpers.it("waits for the report that ends a dropped queue", function()
		with_recovery(function(reader, kernel)
			reader.reconcile_sources({ "a" }, accept)
			local queue = kernel.devices[A].queue
			for _, event in ipairs({ Kernel.event(0, 3, 0), Kernel.event(1, 30, 1), Kernel.event(1, 0, 0), Kernel.event(0, 2, 0) }) do
				queue[1] = event
				reader.read_event("a")
				assert_refused(reader, kernel, "a queue still being dropped", { "a" }, not_restored)
			end
			reader.ungrab("a")
			queue[1] = Kernel.event(0, 0, 0)
			reader.read_event("a")
			assert_refused(reader, kernel, "a released device after its report", { "a" }, not_restored)
			reader.grab("a")
			helpers.assert_eq(reader.reconcile_sources({ "a" }, accept), true)
			queue[1], queue[2] = Kernel.event(0, 3, 0), Kernel.event(0, 0, 0)
			reader.read_event("a"); reader.read_event("a")
			helpers.assert_eq(reader.reconcile_sources({ "a" }, accept), true, "the report opens the way")
			queue[1] = Kernel.event(0, 3, 0)
			reader.read_event("a")
			reader.ungrab("a"); reader.grab("a")
			helpers.assert_eq(reader.reconcile_sources({ "a" }, accept), true, "so does a fresh grab")
		end)
	end)

	helpers.it("is refused inside a system call and once a close is owed", function()
		with_recovery(function(reader, kernel)
			local inside
			kernel.before.read = function() inside = reader.reconcile_sources({ "a" }, not_restored) end
			reader.read_event("b")
			helpers.assert_eq(inside, false)
			kernel.faults.close = function() return -1, 5 end
			reader.close("b")
			assert_refused(reader, kernel, "a close is owed", { "a" }, not_restored)
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 2/ Snapshots ==============
-- ===================================
-- ===================================

helpers.describe("evdev_reader reconciliation snapshots", function()
	helpers.it("hands over the held keys and LEDs of each device, the healthy one included", function()
		with_recovery(function(reader)
			local seen
			helpers.assert_eq(reader.reconcile_sources({ "b", "a" }, function(snapshots) seen = snapshots; return true end), true)
			helpers.assert_eq(#seen, 2)
			local plain = {}
			for index, snapshot in ipairs(seen) do
				plain[index] = { snapshot.slot, snapshot.source, snapshot.keys, snapshot.leds }
			end
			helpers.assert_eq(plain, { { "b", B, { [42] = true }, { [1] = true } },
				{ "a", A, { [0] = true, [29] = true, [0x2ff] = true }, { [0] = true, [15] = true } } })
			helpers.assert_eq(reader.pressed_keys_view(seen[2].held), { source = A, slot = "a", generation = 3, read_epoch = 0,
				query_epoch = 3, max_code = 0x2ff, down = { 0, 29, 0x2ff }, origin = "native-evdev" })
			helpers.assert_eq(reader.pressed_keys_view(seen[1].held).down, { 42 })
		end)
	end)

	helpers.it("holds its leases back until every device is restored", function()
		with_recovery(function(reader)
			local seen, during
			local function rights()
				local proved = {}
				for index, snapshot in ipairs(seen) do
					proved[index] = { reader.source_owner_current(snapshot.lease), reader.pressed_keys_current(snapshot.held) }
				end
				return proved
			end
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, function(snapshots)
				seen = snapshots
				during = rights()
				helpers.assert_eq(snapshots[1].current(), true, "the snapshot is fresh while it is restored")
				return true
			end), true)
			helpers.assert_eq(during, { { false, false }, { false, false } })
			helpers.assert_eq(rights(), { { true, true }, { true, true } })
			local ports = { reader.capture_source_owner, reader.source_owner_current, reader.retire_source }
			helpers.assert_eq({ reader.source_owner_current(seen[1].lease, seen[1].observer, ports[1], ports[2], ports[3]) },
				{ true, true, true })
			helpers.assert_eq({ admitted(reader, "a"), admitted(reader, "b") }, { true, true })
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, not_restored), false, "one recovery is enough")
		end)
	end)

	helpers.it("ends an older held-key receipt, even when it is refused", function()
		with_recovery(function(reader)
			local receipt = reader.capture_pressed_keys("b")
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, function() return false end), false)
			helpers.assert_eq(reader.pressed_keys_current(receipt), false, "the keys were asked again since")
			helpers.assert_eq(reader.pressed_keys_view(reader.capture_pressed_keys("b")).query_epoch, 4)
		end)
	end)

	helpers.it("lets key events through again", function()
		with_recovery(function(reader, kernel)
			local queue = kernel.devices[A].queue
			queue[1] = Kernel.event(1, 30, 1)
			helpers.assert_nil(reader.capture_event(reader.read_event("a"), "a"), "not before")
			helpers.assert_eq(reader.reconcile_sources({ "a" }, accept), true)
			queue[1] = Kernel.event(1, 30, 0)
			helpers.assert_eq(type(reader.capture_event(reader.read_event("a"), "a")), "table")
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Refusals ===============
-- ===================================
-- ===================================

helpers.describe("evdev_reader reconciliation refusals", function()
	helpers.it("gives nothing back unless the restoration answers a plain true", function()
		with_recovery(function(reader)
			for message, restore in pairs({
				["false"] = function() return false end, ["nothing"] = function() end,
				["a truthy value"] = function() return 1 end, ["an error"] = function() error("restore raised") end,
				["a raised true"] = function() error(true) end,
			}) do
				helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, restore), false, message)
				helpers.assert_eq({ admitted(reader, "a"), admitted(reader, "b") }, { false, true }, message)
			end
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, accept), true, "a later try is still possible")
		end)
	end)

	helpers.it("restores nothing when one device cannot be read in full", function()
		for _, number in ipairs({ 0x18, 0x19 }) do
			for message, answer in pairs({ short = 1, refused = -1 }) do
				with_recovery(function(reader, kernel)
					kernel.faults.ioctl = function(fd, request)
						if fd == 1 and request % 0x100 == number then return answer, 5 end
					end
					helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, not_restored), false, message)
					helpers.assert_eq(admitted(reader, "a"), false, message)
					kernel.faults.ioctl = nil
					helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, accept), true, message .. ", then in full")
				end)
			end
		end
	end)

	helpers.it("gives nothing back when a port, the codec or an owner changes during the restoration", function()
		with_recovery(function(reader, _, leases)
			local codec = require("platform.input.event")
			local reconcile, current = reader.reconcile_sources, nil
			local function refused(message, owner, field)
				local original = owner[field]
				helpers.assert_eq(reconcile({ "a", "b" }, function(snapshots)
					current = snapshots[1].current
					owner[field] = function() return true end
					helpers.assert_eq(current(), false, message .. ": the snapshot knows")
					return true
				end, leases), false, message)
				owner[field] = original
			end
			for _, name in ipairs({ "capture_source_owner", "source_owner_current", "retire_source", "reconcile_sources",
				"capture_pressed_keys", "pressed_keys_view", "pressed_keys_current" }) do refused(name, reader, name) end
			refused("the codec", codec, "decode")
			refused("an owner", leases[2], "extra")
			helpers.assert_eq(reconcile({ "a", "b" }, function()
				setmetatable(leases[1], {})
				return true
			end, leases), false, "an owner's metatable")
			setmetatable(leases[1], nil)
			helpers.assert_eq(reconcile({ "a", "b" }, accept, leases), true)
		end)
	end)

	helpers.it("checks again between two devices, before it restores", function()
		with_recovery(function(reader, kernel, leases)
			kernel.before.ioctl = function(fd) if fd == 1 then leases[1].extra = 1 end end
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, not_restored, leases), false)
			kernel.before.ioctl, leases[1].extra = nil, nil
			helpers.assert_eq(reader.reconcile_sources({ "a", "b" }, accept, leases), true)
		end)
	end)
end)
