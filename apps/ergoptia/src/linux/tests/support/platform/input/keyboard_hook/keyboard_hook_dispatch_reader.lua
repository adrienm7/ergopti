--- tests/support/platform/input/keyboard_hook/keyboard_hook_dispatch_reader.lua

--- ==============================================================================
--- MODULE: Scripted Evdev Reader For The Hook's Dispatch Tests
--- DESCRIPTION:
--- An in-memory reader with the real reader's ports, arities and nil returns:
--- one queue per open slot, one opaque receipt per captured key event and one
--- opaque lease per open descriptor. A test replaces any port for one session
--- through `on[name](base, ...)`; the exported function itself never changes, so
--- the hook's identity checks see the port they captured.
--- ==============================================================================

local M = {}

local InputEvent = require("platform.input.event")

local EV_KEY = 1
local KEYBOARD_MASK, MOUSE_MASK = 0x120013, 0x7

--- Wraps each port so a session can answer in its place.
--- @param ports table name -> function or constant.
--- @param on table name -> function(base, ...).
--- @return table module
function M.replaceable(ports, on)
	local module = {}
	for name, base in pairs(ports) do
		if type(base) == "function" then
			module[name] = function(...)
				local double = on[name]
				if double then return double(base, ...) end
				return base(...)
			end
		else
			module[name] = base
		end
	end
	return module
end

--- The descriptor ports: opening, grabbing and reading.
local function descriptor_ports(state)
	local slots = state.slots
	return {
		MAX_EVENTS_PER_DRAIN = 16,
		is_available = function() return true end,
		open = function(path, slot)
			slots[slot] = { path = path, grabbed = false }
			state.queues[slot] = state.queues[slot] or {}
			return true
		end,
		close = function(slot) slots[slot] = nil; return true end,
		is_open = function(slot) return slots[slot] ~= nil end,
		grab = function(slot)
			state.grabs[#state.grabs + 1] = "grab " .. slot
			slots[slot].grabbed = true
			return true
		end,
		ungrab = function(slot)
			state.grabs[#state.grabs + 1] = "ungrab " .. slot
			slots[slot].grabbed = false
			return true
		end,
		event_capabilities = function(slot, event_type)
			if event_type == 4 then return state.misc end
			return slot:sub(1, 8) == "pointer:" and (state.masks[slot] or MOUSE_MASK) or KEYBOARD_MASK
		end,
		pressed_keys = function(slot)
			local keys = {}
			for code in pairs(state.down[slot] or {}) do keys[code] = true end
			return keys
		end,
		active_leds = function() return {} end,
		device_identity = function() return "1" end,
		read_event = function(slot)
			if not slots[slot] then return nil, "closed", "device is not open" end
			local event = table.remove(state.queues[slot], 1)
			if event == nil then return nil, "would_block" end
			if event.fatal then
				slots[slot] = nil
				return nil, "fatal", event.fatal
			end
			if event.type == EV_KEY then
				state.down[slot] = state.down[slot] or {}
				state.down[slot][event.code] = event.value ~= 0 or nil
			end
			return event, "event", nil
		end,
		-- The stream _test_drive replays goes through its own backend.
		drain = function(handler)
			local count = 0
			while true do
				local data = state.replay and state.replay.read()
				if not data then return count, "would_block" end
				count = count + 1
				handler(InputEvent.decode(data, #data))
			end
		end,
		wait_any_readable = function() return false, false end,
		use_ffi_backend = function() return true end,
		_set_backend = function(backend) state.replay = backend end,
		_reset_backend = function() state.replay = nil end,
	}
end

--- The ports that issue receipts for events and leases for descriptors.
local function authority_ports(state)
	local slots = state.slots
	local function lease_open(record) return record ~= nil and slots[record.slot] == record.opening end
	local ports = {
		capture_event = function(event, slot)
			if event.type ~= EV_KEY or not slots[slot] or not slots[slot].grabbed then return nil end
			local receipt = {}
			state.receipts[receipt] = { event = event, slot = slot, opening = slots[slot] }
			return receipt
		end,
		event_current = function(receipt) return lease_open(state.receipts[receipt]) end,
		-- No later read ends a scripted receipt, so nothing needs to be kept.
		retain_event = function() return nil end,
		event_view = function(receipt)
			local record = state.receipts[receipt]
			if not lease_open(record) then return nil end
			return { source = record.opening.path, slot = record.slot, origin = "native-evdev",
				type = record.event.type, code = record.event.code, value = record.event.value }
		end,
		-- A held event stays the same one: this reader never revokes it by reading on.
		retain_event = function(receipt) assert(state.receipts[receipt], "an event of this reader") end,
		source_current = function(receipt) return lease_open(state.receipts[receipt]) end,
		capture_source_owner = function(slot)
			if not slots[slot] then return nil end
			local lease = {}
			local record = { slot = slot, opening = slots[slot] }
			state.leases[lease] = record
			return lease, function() return lease_open(record) end
		end,
		source_owner_current = function(lease)
			local record = state.leases[lease]
			local open = lease_open(record)
			return open and record.opening.grabbed, open, open
		end,
		retire_source = function(lease)
			local record = state.leases[lease]
			if lease_open(record) then slots[record.slot] = nil end
			return record ~= nil
		end,
		has_native_origin_debt = function() return false end,
	}
	ports.reconcile_sources = function(asked, restore)
		local snapshots = {}
		for index, slot in ipairs(asked) do
			local lease, observer = ports.capture_source_owner(slot)
			local keys = {}
			for code in pairs(state.down[slot] or {}) do keys[code] = true end
			snapshots[index] = { slot = slot, source = slots[slot].path, keys = keys, leds = {}, held = {},
				lease = lease, observer = observer, current = function() return true end }
		end
		return restore(snapshots) == true
	end
	return ports
end

--- The held-key receipts the position capture reads.
local function held_key_ports(state)
	local receipts = {}
	return {
		capture_pressed_keys = function(slot)
			if not state.slots[slot] then return nil end
			local down = {}
			for code in pairs(state.down[slot] or {}) do down[#down + 1] = code end
			table.sort(down)
			local receipt = {}
			receipts[receipt] = { source = state.slots[slot].path, slot = slot, down = down, origin = "native-evdev" }
			return receipt
		end,
		pressed_keys_view = function(receipt) return receipts[receipt] end,
		pressed_keys_current = function(receipt) return receipts[receipt] ~= nil end,
	}
end

--- Builds one reader.
--- @param on table Port replacements, read at each call.
--- @return table reader The module the hook loads.
--- @return table state { slots, queues, down, masks, misc, grabs, receipts, leases }
function M.new(on)
	local state = { slots = {}, queues = {}, down = {}, masks = {}, misc = 0x10, grabs = {},
		receipts = setmetatable({}, { __mode = "k" }), leases = {} }
	local ports = {}
	for _, group in ipairs({ descriptor_ports(state), authority_ports(state), held_key_ports(state) }) do
		for name, port in pairs(group) do ports[name] = port end
	end
	return M.replaceable(ports, on), state
end

return M
