--- tests/support/platform/keyboard_hook_lifecycle/reader.lua

--- ==============================================================================
--- MODULE: Modelled Evdev Reader For The Hook Lifecycle
--- DESCRIPTION:
--- The device reader's contract without a descriptor: which slot is open, which
--- one is grabbed, what the kernel would answer about its keys and lights, and
--- the ownership leases the hook retires a source with.
---
--- FEATURES & RATIONALE:
--- 1. A lease names one opening. Closing the slot ends it, an ungrab only ends
---    its input right, and a wrong observer or port proves nothing, as in the
---    real reader.
--- 2. Every port records itself in the world's trail and can be replaced for one
---    case through world.on[port], which receives the modelled port first.
--- ==============================================================================

local EvdevCapabilities = require("tests.support.evdev_capabilities_fixture")

local M = {}

-- EV_SYN, EV_KEY, EV_MSC, EV_LED and EV_REP: a plain keyboard.
local KEYBOARD_MASK = 0x120013

--- Copies the codes of a set the kernel can report below a limit.
--- @param set table|nil code -> true.
--- @param max_code integer Highest code asked for.
--- @return table
local function reported(set, max_code)
	local copy = {}
	for code in pairs(set or {}) do if code <= max_code then copy[code] = true end end
	return copy
end

--- Adds the descriptor operations to a model.
--- @param model table Port name to function.
--- @param world table The session's shared state.
local function add_descriptors(model, world)
	local kernel = world.kernel

	function model.open(path, slot)
		if kernel[slot] then return true end
		if world.refused.open[slot] then return false, "permission denied" end
		world.note("open " .. slot)
		kernel[slot] = { path = path, generation = 0, grabbed = false, synchronized = true }
		return true
	end

	function model.close(slot)
		if not kernel[slot] then return true end
		world.note("close " .. slot)
		kernel[slot] = nil
		return true
	end

	function model.grab(slot)
		if not kernel[slot] or world.refused.grab[slot] then return false end
		world.note("grab " .. slot)
		kernel[slot].grabbed, kernel[slot].recovered = true, not kernel[slot].synchronized
		return true
	end

	function model.ungrab(slot)
		local opening = kernel[slot]
		if not opening or not opening.grabbed then return true end
		if world.refused.ungrab[slot] then return false end
		world.note("ungrab " .. slot)
		opening.grabbed, opening.synchronized, opening.recovered = false, false, false
		opening.generation = opening.generation + 1
		return true
	end

	function model.is_open(slot) return kernel[slot] ~= nil end
	function model.is_grabbed(slot) return kernel[slot] ~= nil and kernel[slot].grabbed end
	function model.is_available(path)
		if world.refused.available[path] then return false, path .. " is not readable" end
		return true
	end
end

--- Adds the questions the hook asks the kernel about an open device.
--- @param model table Port name to function.
--- @param world table The session's shared state.
local function add_queries(model, world)
	local kernel = world.kernel

	function model.event_capabilities(slot)
		if not kernel[slot] then return nil, "device is not open" end
		return world.masks[kernel[slot].path] or KEYBOARD_MASK
	end

	function model.device_identity(slot)
		if not kernel[slot] then return nil, "device is not open" end
		return "13:" .. kernel[slot].path
	end

	function model.pressed_keys(slot, max_code)
		if not kernel[slot] then return nil, "device is not open" end
		return reported(world.held[kernel[slot].path], max_code)
	end

	function model.active_leds(slot, max_code)
		if not kernel[slot] then return nil, "device is not open" end
		return reported(world.leds[kernel[slot].path], max_code)
	end
end

--- Adds the event queue of each open device.
--- @param model table Port name to function.
--- @param world table The session's shared state.
local function add_events(model, world)
	local kernel = world.kernel

	function model.read_event(slot)
		local queue = kernel[slot] and world.queues[kernel[slot].path] or {}
		return table.remove(queue, 1)
	end

	function model.drain(handler, slot)
		local drained = 0
		local event = model.read_event(slot)
		while event do
			drained = drained + 1
			handler(event)
			event = model.read_event(slot)
		end
		return drained, "empty"
	end

	function model.wait_any_readable() return false end
	function model.capture_event() return nil end
	function model.event_view() return nil end
	function model.event_current() return false end
	function model.retain_event() return nil end
	function model.source_current() return false end
	function model.has_native_origin_debt() return false end
	function model.use_ffi_backend() return true end
	function model._set_backend() return nil end
	function model._reset_backend() return nil end
end

--- Adds the leases that own one opening each.
--- @param model table Port name to function.
--- @param world table The session's shared state.
--- @param ports table The exported ports, whose identity a lease checks.
local function add_leases(model, world, ports)
	local kernel, records = world.kernel, {}

	function model.capture_source_owner(slot)
		local opening = kernel[slot]
		if not opening or world.refused.lease[slot] then return nil end
		local lease, observer = {}, function() return true end
		records[lease] = { slot = slot, opening = opening, generation = opening.generation, observer = observer }
		return lease, observer
	end

	--- What still holds of a lease: its input right, its opening's state, its opening.
	local function currency(record)
		if not record or kernel[record.slot] ~= record.opening then return false, false, false end
		local opening = record.opening
		local cleanup = record.generation == opening.generation
		return cleanup and opening.grabbed and opening.synchronized, cleanup, true
	end

	--- Whether a lease is asked about with its own observer and the original ports.
	local function genuine(record, observer, capture, current, retire)
		return record ~= nil and record.observer == observer and capture == ports.capture_source_owner
			and current == ports.source_owner_current and retire == ports.retire_source
	end

	function model.source_owner_current(lease, observer, capture, current, retire)
		local input, cleanup, same_open = currency(records[lease])
		if observer == nil and capture == nil and current == nil and retire == nil then return input end
		if not genuine(records[lease], observer, capture, current, retire) then return false, false, false end
		return input, cleanup, same_open
	end

	function model.retire_source(lease)
		local record = records[lease]
		if not record then return false end
		if record.retired then return true end
		if kernel[record.slot] ~= record.opening or world.refused.retire[record.slot] then return false end
		world.note("retire " .. record.slot)
		kernel[record.slot], record.retired = nil, true
		return true
	end

	--- The kernel's answer about one source, nil when it is not the original one.
	local function snapshot(slot, original)
		local opening = kernel[slot]
		if not opening or not records[original] or records[original].opening ~= opening or not opening.grabbed then return nil end
		local lease, observer = model.capture_source_owner(slot)
		return { slot = slot, source = opening.path, lease = lease, observer = observer, held = {},
			keys = reported(world.held[opening.path], 0x2ff), leds = reported(world.leds[opening.path], 15),
			current = function() return world.revoked ~= true end }
	end

	function model.reconcile_sources(slots, restore, originals)
		local snapshots, recovering = {}, false
		for index, slot in ipairs(slots) do
			snapshots[index] = snapshot(slot, originals[index])
			if not snapshots[index] then return false end
			recovering = recovering or not kernel[slot].synchronized
		end
		if not recovering or restore(snapshots) ~= true then return false end
		for _, slot in ipairs(slots) do kernel[slot].synchronized = true end
		return true
	end
end

--- Builds the reader module a cold hook loads.
--- @param world table The session's shared state.
--- @return table module
function M.new(world)
	local ports = { KEYBOARD = "keyboard", EVIOCGLED_NR = 0x19, MAX_EVENTS_PER_DRAIN = 64 }
	local model = {}
	add_descriptors(model, world)
	add_queries(model, world)
	add_events(model, world)
	add_leases(model, world, ports)
	for name, modelled in pairs(model) do
		ports[name] = function(...)
			local replacement = world.on[name]
			if replacement then return replacement(modelled, ...) end
			return modelled(...)
		end
	end
	return ports
end

--- The device finder over the same world: which nodes exist and what they are.
--- @param world table The session's shared state.
--- @return table module
function M.finder(world)
	local finder = {}
	local function usable(path)
		if world.refused.kind[path] then return false, "no key event" end
		return true
	end
	function finder.find_devices() return world.keyboards, world.pointers end
	function finder.find_pointers() return world.pointers end
	function finder.is_key_device(path) world.validated[#world.validated + 1] = "key " .. path; return usable(path) end
	function finder.is_interceptable_key_device(path)
		world.validated[#world.validated + 1] = "interceptable " .. path
		return usable(path)
	end
	finder.is_interceptable_event_mask = EvdevCapabilities.policy
	function finder.physical_sources(paths)
		local rows = {}
		for index, path in ipairs(paths) do
			rows[index] = { path = path, sysfs = "/devices" .. path, name = "keyboard " .. path,
				keyboard = world.names[path], physical = not world.virtual[path] }
		end
		return rows
	end
	return finder
end

return M
