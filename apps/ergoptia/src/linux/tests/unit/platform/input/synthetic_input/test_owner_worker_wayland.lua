--- tests/unit/platform/input/synthetic_input/test_owner_worker_wayland.lua

--- ==============================================================================
--- MODULE: The Clipboard Owner on Wayland
--- DESCRIPTION:
--- The child that serves a saved clipboard, over a compositor double: the
--- data-control protocol it speaks, how it takes the selection and detaches, and
--- what it writes to each reader.
--- ==============================================================================

local h = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.platform.input.synthetic_input.native_double")
local Wayland = require("tests.support.platform.input.synthetic_input.wayland_double")
local Worker = require("clipboard.adapters.owner_worker")

local TARGETS = { { name = "text/plain", data = "été" }, { name = "text/html", data = "" } }
local EXT, WLR = "ext_data_control_manager_v1", "zwlr_data_control_manager_v1"
local SEAT = { 3, "wl_seat", 8 }

--- Another client copied.
local function cancelled(compositor) compositor.listeners.source[2](nil, nil) end

--- A reader asks for one format on a descriptor.
local function asked(format, fd)
	return function(compositor) compositor.listeners.source[1](nil, nil, format, fd) end
end

--- Runs the owner over a saved clipboard and what the compositor does.
--- @param changes table|nil The compositor's; `world` changes the native calls; `report` names a report.
--- @return any status, table compositor, table world
local function own(changes)
	changes = changes or {}
	local compositor = Wayland.new(changes)
	compositor.dispatches[#compositor.dispatches + 1] = cancelled
	local world = Native.new({ [Wayland.SONAME] = compositor.library })
	for name, value in pairs(changes.world or {}) do world[name] = value end
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(Worker.encode(TARGETS)); file:close()
	local status = Native.run(world, function() return Worker.run({ "own", "wayland", Wayland.SONAME, path, changes.report }) end)
	return status, compositor, world
end

h.describe("Wayland clipboard owner: taking the selection", function()
	h.it("offers each format, then sets the selection of the seat", function()
		for _, protocol in ipairs({ { EXT, "ext_data_control" }, { WLR, "zwlr_data_control" } }) do
			local status, compositor, world = own({ globals = { SEAT, { 4, protocol[1], 2 }, { 9, "wl_seat", 1 } } })
			h.assert_eq(status, 0)
			h.assert_eq(compositor.requests, {
				{ "bind", 4, protocol[1], 1, 0, 1 }, { "bind", 3, "wl_seat", 1, 0, 1 },
				{ "manager.source", 0, nil, 1 }, { "manager.device", 0, "seat", 1 },
				{ "source", 0, "text/plain" }, { "source", 0, "text/html" }, { "device", 0, "source" },
			})
			h.assert_eq({ world.loaded, world.jit_off, world.forks }, { Wayland.SONAME, true, 1 })
			local prefix = protocol[2]
			h.assert_eq(compositor.interfaces.manager, { name = protocol[1], version = 1, requests = {
				"create_data_source n " .. prefix .. "_source_v1", "get_data_device no " .. prefix .. "_device_v1,wl_seat",
				"destroy  " }, events = {} })
			h.assert_eq(compositor.interfaces.source, { name = prefix .. "_source_v1", version = 1,
				requests = { "offer s -", "destroy  " }, events = { "send sh -,-", "cancelled  " } })
			h.assert_eq(compositor.interfaces.offer, { name = prefix .. "_offer_v1", version = 1, requests = { "receive sh -,-", "destroy  " },
				events = { "offer s -" } })
			local source, offer = prefix .. "_source_v1", prefix .. "_offer_v1"
			h.assert_eq(compositor.interfaces.device, { name = prefix .. "_device_v1", version = 1,
				requests = { "set_selection ?o " .. source, "destroy  ", "set_primary_selection ?o " .. source },
				events = { "data_offer n " .. offer, "selection ?o " .. offer, "finished  ", "primary_selection ?o " .. offer } })
		end
	end)

	h.it("prefers the newer protocol of a compositor that has both", function()
		local _, compositor = own({ globals = { { 5, WLR, 1 }, SEAT, { 4, EXT, 1 } } })
		h.assert_eq(compositor.requests[1], { "bind", 4, EXT, 1, 0, 1 })
	end)

	h.it("detaches with its connection", function()
		local _, _, world = own()
		h.assert_eq({ world.sessions, world.closed[Wayland.CONNECTION], world.closed[Wayland.CONNECTION + 1] }, { 1, nil, 1 })
		local status, _, parent = own({ world = { pid = 41 } })
		h.assert_eq({ status, parent.child_exit }, { nil, 0 })
	end)

	h.it("is unavailable without data-control, a seat or a display", function()
		for name, changes in pairs({ display = { no_display = true }, registry = { missing = "registry" }, lost = { roundtrips = { -1 } },
			["no data control"] = { globals = { SEAT } }, ["no seat"] = { globals = { { 4, EXT, 1 } } } }) do
			local status, compositor, world = own(changes)
			h.assert_eq({ status, #compositor.requests, world.forks }, { 69, 0, 0 }, name)
		end
	end)

	h.it("is refused when an object, the round trip or the selection fails", function()
		for name, changes in pairs({ manager = { missing = "manager" }, seat = { missing = "seat" }, source = { missing = "source" },
			device = { missing = "device" }, lost = { roundtrips = { 0, -1 } }, replaced = { roundtrips = { 0, cancelled } } }) do
			local status, _, world = own(changes)
			h.assert_eq({ status, world.forks }, { 70, 0 }, name)
		end
	end)
end)

h.describe("Wayland clipboard owner: serving", function()
	h.it("writes each reader its format and closes the pipe", function()
		local _, _, world = own({ dispatches = { asked("text/plain", 40), asked("text/html", 41), asked("image/png", 42) } })
		h.assert_eq({ world.written[40], world.written[41], world.written[42] }, { "été" })
		h.assert_eq(world.closed[42], 2, "once as an inherited descriptor, once as the reader's")
	end)

	h.it("ends when another client copies or the connection is lost", function()
		local status, compositor = own({ dispatches = { cancelled, asked("text/plain", 40) } })
		h.assert_eq({ status, #compositor.dispatches }, { 0, 2 })
		status, compositor = own({ dispatches = { function() return -1 end } })
		h.assert_eq({ status, #compositor.dispatches }, { 0, 1 })
	end)

	h.it("reports each format a reader took whole", function()
		local descriptors = { ["/dev/null"] = 9, ["/report"] = 30 }
		local _, _, world = own({ report = "/report", world = { descriptors = descriptors },
			dispatches = { asked("text/plain", 40), asked("image/png", 41), asked("text/html", 42) } })
		h.assert_eq(world.written[30], "text/plain\ntext/html\n")
		h.assert_eq(world.opens[1], { "/report", 1217, 384 })
		h.assert_nil(world.closed[30])
		_, _, world = own({ report = "/report", world = { descriptors = descriptors, write_answers = { -1 }, errno = 32 },
			dispatches = { asked("text/plain", 40) } })
		h.assert_nil(world.written[30], "a reader that left took nothing")
		_, _, world = own({ dispatches = { asked("text/plain", 40) } })
		h.assert_eq(#world.opens, 1, "no report is made unasked")
	end)

	h.it("keeps what the library points to for as long as it serves", function()
		local kept = {}
		local _, _, world = own({ dispatches = { function()
			for _, kind in ipairs({ "struct wl_interface[1]", "const struct wl_interface *[?]", "struct wl_message[?]", "void *[2]" }) do
				kept[kind] = { Native.kept(Native.current(), kind) }
			end
		end } })
		h.assert_true(world ~= nil)
		for kind, counts in pairs(kept) do h.assert_eq(counts[1], counts[2], kind) end
		h.assert_eq(kept["struct wl_interface[1]"], { 4, 4 })
	end)

	h.it("reports nothing read before the daemon knows the selection is taken", function()
		local _, _, world = own({ report = "/report", world = { descriptors = { ["/report"] = 30 } },
			roundtrips = { 0, function(compositor) asked("text/plain", 40)(compositor) end } })
		h.assert_eq({ world.written[40], world.written[30] }, { "été" })
	end)
end)
