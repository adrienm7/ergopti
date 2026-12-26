--- tests/unit/platform/input/synthetic_input/test_owner_worker_x11.lua

--- ==============================================================================
--- MODULE: The Clipboard Owner on X11
--- DESCRIPTION:
--- The child that serves a saved clipboard, over an X server double: how it takes
--- the selection and detaches, and what it answers to each request. The same
--- exchange with a real server is tests/hardware/clipboard/run_owner.lua's.
--- ==============================================================================

local h = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.platform.input.synthetic_input.native_double")
local X11 = require("tests.support.platform.input.synthetic_input.x11_double")
local Worker = require("clipboard.adapters.owner_worker")

local PROPERTY_CHANGE = 4194304
local ACQUIRED_AT = 1234
local REQUESTOR, OTHER_CLIENT = 8388610, 12582913
local TARGETS = { { name = "UTF8_STRING", data = "été" }, { name = "text/html", data = "<b>" }, { name = "TEXT", data = "t" } }

--- One event of a queue.
local function event(kind, record, fields) return { type = kind, record = "ErgoptiOwner" .. record, fields = fields } end

--- A property change on a window.
local function property_event(server, window, name, state)
	return event(28, "Property", { window = window, atom = server.atom(name), time = ACQUIRED_AT, state = state or 0 })
end

--- Another client's request for one format.
local function request(server, target, property, requestor)
	return function()
		return event(30, "Request", { requestor = requestor or REQUESTOR, selection = server.atom("CLIPBOARD"),
			target = server.atom(target), property = property and server.atom(property) or 0, time = 88 })
	end
end

--- Another client copied: the owner's life ends.
local function cleared(server, selection)
	return function() return event(29, "Clear", { window = X11.WINDOW, selection = server.atom(selection or "CLIPBOARD"), time = 0 }) end
end

--- Runs the owner over a saved clipboard and a queue of events.
--- @param options table { targets, report, server (changes), world (changes), events = fn(server) -> list }
--- @return any status, table server, table world
local function own(options)
	local server = X11.new({ records = true })
	for name, value in pairs(options.server or {}) do server[name] = value end
	local world = Native.new({ [X11.SONAME] = server.library })
	for name, value in pairs(options.world or {}) do world[name] = value end
	server.events = { event(12, "Clear", {}), property_event(server, X11.WINDOW, "ERGOPTI_OWNER_STAMP") }
	for _, one in ipairs(options.events and options.events(server) or {}) do server.events[#server.events + 1] = one end
	server.events[#server.events + 1] = cleared(server)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(Worker.encode(options.targets or TARGETS)); file:close()
	local status = Native.run(world, function() return Worker.run({ "own", "x11", X11.SONAME, path, options.report }) end)
	h.assert_nil(io.open(path, "rb"), "the snapshot is removed once read")
	return status, server, world
end

--- The changes and answers one request made, after the ownership's own change.
local function answers_to(options)
	local status, server, world = own(options)
	h.assert_eq(status, 0)
	table.remove(server.changes, 1)
	return server.changes, server.sent, world, server
end

h.describe("X11 clipboard owner: taking the selection", function()
	h.it("takes it at the server's time, from a window of its own", function()
		local status, server, world = own({})
		h.assert_eq(status, 0)
		h.assert_eq(server.created, { X11.ROOT, 0, 0, 1, 1, 0, 0, 0 })
		h.assert_eq(server.selected, { { X11.WINDOW, PROPERTY_CHANGE } })
		h.assert_eq(server.changes, { { window = X11.WINDOW, property = "ERGOPTI_OWNER_STAMP", kind = "INTEGER", format = 8,
			mode = 2, value = "" } })
		h.assert_eq(server.acquired, { "CLIPBOARD", X11.WINDOW, ACQUIRED_AT })
		h.assert_eq({ world.loaded, world.jit_off }, { X11.SONAME, true })
		h.assert_eq(world.signals, { { 13, 1 } }, "a reader that leaves ends no owner")
		h.assert_eq(world.callbacks[1](), 0, "a requestor that vanished is no fatal error")
		h.assert_true(server.error_handler ~= nil)
	end)

	h.it("detaches without the daemon's descriptors", function()
		local _, _, world = own({})
		h.assert_eq({ world.forks, world.sessions, world.child_exit, world.exit }, { 1, 1 })
		h.assert_eq(world.opens, { { "/dev/null", 2 } })
		h.assert_eq(world.dups, { { 9, 0 }, { 9, 1 }, { 9, 2 } })
		for fd = 0, 4097 do
			local expected = nil
			if fd >= 3 and fd <= 4096 and fd ~= X11.CONNECTION then expected = fd == 9 and 2 or 1 end
			h.assert_eq(world.closed[fd], expected, "descriptor " .. fd)
		end
		_, _, world = own({ world = { descriptors = { ["/dev/null"] = 2 } } })
		h.assert_eq({ world.dups[3], world.closed[2] }, { { 2, 2 } })
		_, _, world = own({ world = { descriptors = { ["/dev/null"] = 3 } } })
		h.assert_eq(world.closed[3], 2)
		_, _, world = own({ world = { descriptors = {} } })
		h.assert_eq(world.dups, {})
		_, _, world = own({ world = { descriptors = { ["/dev/null"] = 0 } } })
		h.assert_eq({ #world.dups, world.closed[0] }, { 3 })
	end)

	h.it("tells the daemon the selection is taken, or that no child could start", function()
		local status, server, world = own({ world = { pid = 41 } })
		h.assert_eq({ status, world.child_exit, world.sessions, server.flushes }, { nil, 0, 0, 1 })
		h.assert_eq(select(3, own({ world = { pid = 1 } })).child_exit, 0)
		status, _, world = own({ world = { pid = -1 } })
		h.assert_eq({ status, world.exit, world.child_exit, world.sessions }, { nil, 70, nil, 0 })
	end)

	h.it("refuses without a library, a display or the ownership", function()
		for name, case in pairs({ display = { { no_display = true }, 69 }, ownership = { { refuses_owner = true }, 70 } }) do
			local status, _, world = own({ server = case[1] })
			h.assert_eq({ status, world.forks }, { case[2], 0 }, name)
		end
	end)
end)

h.describe("X11 clipboard owner: answering", function()
	--- The answer every served request gets.
	local function reply(target, property, requestor)
		return { window = requestor or REQUESTOR, propagate = 0, mask = 0, type = 31, send_event = 1, requestor = requestor or REQUESTOR,
			selection = "CLIPBOARD", target = target, property = property, time = 88 }
	end

	h.it("each saved format with its exact bytes", function()
		local changes, sent, _, server = answers_to({ events = function(server)
			return { request(server, "UTF8_STRING", "DEST"), request(server, "text/html"), request(server, "TEXT", "DEST") }
		end })
		h.assert_eq(changes, {
			{ window = REQUESTOR, property = "DEST", kind = "UTF8_STRING", format = 8, mode = 0, value = "été" },
			{ window = REQUESTOR, property = "text/html", kind = "text/html", format = 8, mode = 0, value = "<b>" },
			{ window = REQUESTOR, property = "DEST", kind = "UTF8_STRING", format = 8, mode = 0, value = "t" },
		})
		h.assert_eq(sent, { reply("UTF8_STRING", "DEST"), reply("text/html", "text/html"), reply("TEXT", "DEST") })
		h.assert_eq(server.flushes, 4, "each answer leaves at once")
	end)

	h.it("the list of formats and its own timestamp", function()
		local changes, sent, _, server = answers_to({ events = function(server)
			return { request(server, "TARGETS", "DEST"), request(server, "TIMESTAMP", "DEST") }
		end, targets = { { name = "TARGETS", data = "saved" }, { name = "TIMESTAMP", data = "1" }, { name = "MULTIPLE", data = "2" },
			{ name = "text/html", data = "<b>" } } })
		local list = {}
		for index, atom in ipairs(changes[1].value) do list[index] = server.name(atom) end
		h.assert_eq(list, { "TARGETS", "TIMESTAMP", "text/html" }, "the saved bookkeeping is not offered back")
		changes[1].value = nil
		h.assert_eq(changes[1], { window = REQUESTOR, property = "DEST", kind = "ATOM", format = 32, mode = 0 })
		h.assert_eq(changes[2], { window = REQUESTOR, property = "DEST", kind = "INTEGER", format = 32, mode = 0, value = { ACQUIRED_AT } })
		h.assert_eq(sent, { reply("TARGETS", "DEST"), reply("TIMESTAMP", "DEST") })
	end)

	h.it("no to a format it does not hold", function()
		local changes, sent = answers_to({ events = function(server)
			return { request(server, "image/png", "DEST"), request(server, "MULTIPLE", "DEST") }
		end })
		h.assert_eq(changes, {})
		h.assert_eq(sent, { reply("image/png", "None"), reply("MULTIPLE", "None") })
	end)

	h.it("until another client copies, whatever else is cleared", function()
		local _, sent = answers_to({ events = function(server)
			return { cleared(server, "PRIMARY"), event(12, "Clear", {}), event(29, "Clear", { selection = 0 }), request(server, "TEXT", "DEST") }
		end })
		h.assert_eq(#sent, 1)
	end)
end)

h.describe("X11 clipboard owner: a payload larger than one request", function()
	-- 7 words leave (7 - 6) * 4 = 4 bytes for each piece.
	local SMALL = { request_words = 7 }

	h.it("goes in pieces, each once the last was taken, then an empty one", function()
		local changes, sent, _, server = answers_to({ server = SMALL, targets = { { name = "UTF8_STRING", data = "123456789" } },
			events = function(server)
				local function took(state) return property_event(server, REQUESTOR, "DEST", state) end
				return { request(server, "UTF8_STRING", "DEST"), took(0), took(1), property_event(server, REQUESTOR, "OTHER", 1),
					property_event(server, OTHER_CLIENT, "DEST", 1), took(1), took(1), took(1), took(1) }
			end })
		h.assert_eq(changes[1], { window = REQUESTOR, property = "DEST", kind = "INCR", format = 32, mode = 0, value = { 9 } })
		local pieces = {}
		for index = 2, #changes do
			h.assert_eq({ changes[index].window, changes[index].property, changes[index].kind, changes[index].format, changes[index].mode },
				{ REQUESTOR, "DEST", "UTF8_STRING", 8, 0 })
			pieces[#pieces + 1] = changes[index].value
		end
		h.assert_eq(pieces, { "1234", "5678", "9", "" })
		h.assert_eq(#sent, 1)
		h.assert_eq(server.selected[2], { REQUESTOR, PROPERTY_CHANGE }, "it watches the reader's window")
	end)

	h.it("goes on only when the last piece was taken", function()
		local changes = answers_to({ server = SMALL, targets = { { name = "UTF8_STRING", data = "123456789" } }, events = function(server)
			local taken = property_event(server, REQUESTOR, "DEST", 1)
			return { request(server, "UTF8_STRING", "DEST"), property_event(server, REQUESTOR, "DEST", 0), { type = 12, record = taken.record, fields = taken.fields }, taken }
		end })
		h.assert_eq({ #changes, changes[2].value }, { 2, "1234" })
	end)

	h.it("is only what does not fit", function()
		local changes = answers_to({ server = SMALL, targets = { { name = "TEXT", data = "1234" } },
			events = function(server) return { request(server, "TEXT", "DEST") } end })
		h.assert_eq({ #changes, changes[1].value }, { 1, "1234" })
	end)
end)

h.describe("X11 clipboard owner: the report of a paste", function()
	--- Serves one text to a client and answers what was reported.
	local function reported(changes, requestor, world_changes)
		local world = { descriptors = { ["/dev/null"] = 9, ["/report"] = 30 } }
		for name, value in pairs(world_changes or {}) do world[name] = value end
		local _, _, seen, server = answers_to({ report = "/report", server = changes, world = world,
			events = function(server) return { request(server, "UTF8_STRING", "DEST", requestor) } end })
		return seen.written[30], seen, server
	end

	h.it("names a format the focused application took", function()
		local text, world = reported({ focus = REQUESTOR + 5 })
		h.assert_eq(text, "UTF8_STRING\n")
		h.assert_eq(world.opens[1], { "/report", 1217, 384 })
		h.assert_nil(world.closed[30], "the serving child keeps it")
		h.assert_nil(reported({ focus = OTHER_CLIENT }), "a clipboard manager is not the paste")
		h.assert_nil(reported({ focus = REQUESTOR - 11 }), "nor the client next to it")
	end)

	h.it("tells clients of two ids apart", function()
		h.assert_eq((reported({ focus = REQUESTOR + 1, id_mask = 1 })), "UTF8_STRING\n")
		h.assert_nil((reported({ focus = REQUESTOR + 2, id_mask = 1 })))
	end)

	h.it("needs a descriptor the child keeps", function()
		h.assert_eq(select(2, reported({ focus = REQUESTOR }, nil, { descriptors = { ["/report"] = 3 } })).written[3], "UTF8_STRING\n")
		h.assert_nil(select(2, reported({ focus = REQUESTOR }, nil, { descriptors = { ["/report"] = 2 } })).written[2], "the standard ones are replaced")
	end)

	h.it("is whole however little each write takes, and stops at a reader that left", function()
		h.assert_eq((reported({ focus = REQUESTOR }, nil, { write_answers = { 3, 1 } })), "UTF8_STRING\n")
		h.assert_eq((reported({ focus = REQUESTOR }, nil, { write_answers = { -1, 4 }, errno = 4 })), "UTF8_STRING\n")
		h.assert_eq((reported({ focus = REQUESTOR }, nil, { write_answers = { 3, -1 }, errno = 32 })), "UTF")
		h.assert_eq((reported({ focus = REQUESTOR }, nil, { write_answers = { 3, 0 }, errno = 32 })), "UTF")
	end)

	h.it("is not made when it cannot tell applications apart", function()
		for name, changes in pairs({ connection = { connection = 6 }, ["no span"] = { id_mask = 0 }, ["one id"] = { id_mask = 0, window = 4194304 },
			["odd span"] = { id_mask = 2097150, id_base = 4194302, window = 4194303 }, ["odd base"] = { id_base = 4194305 }, window = { window = 8388609 } }) do
			changes.focus = REQUESTOR
			local text, world, server = reported(changes)
			h.assert_nil(text, name)
			h.assert_eq({ #world.opens, server.focus_reads }, { 1, 0 }, name)
		end
	end)

	h.it("is not made without a file, and a large payload is not a paste taken", function()
		local text, world, server = reported({ focus = REQUESTOR }, nil, { descriptors = { ["/dev/null"] = 9 } })
		h.assert_eq({ text, server.focus_reads, world.opens[1][1] }, { nil, 0, "/report" })
		text = reported({ focus = REQUESTOR, request_words = 7 })
		h.assert_eq(text, nil)
	end)
end)
