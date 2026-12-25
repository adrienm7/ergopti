--- tests/unit/core/process/test_lifecycle_polls.lua

--- ==============================================================================
--- MODULE: Focus and Program Polls
--- DESCRIPTION:
--- What test_lifecycle.lua leaves open: what a focus poll answers and compares,
--- when a poll reads the process table, how one record of it is read, and what a
--- stop forgets.
--- ==============================================================================

local h = require("tests.helpers")

local LIFECYCLE, WINDOWS = "core.process.adapters.lifecycle", "platform.focus.window_info"
local DIRECTORY, LOGGER = "core.fs.engine.native_directory", "core.logger.engine.shim"

--- Runs a case over a scripted focused window and process table.
--- @param body function Receives (lifecycle, world): world.window is the snapshot's
---   answer, world.table = { [pid] = stat line, or errno }.
local function with_polls(body)
	local world = { window = { { appId = "editor", windowTitle = "a" }, "w1" }, table = { ["1"] = "1 (init) S 0 " }, logs = {}, listed = 0 }
	local restore, open = h.keep_loaded({ WINDOWS, DIRECTORY, LOGGER }), io.open
	package.loaded[WINDOWS] = { focused_snapshot = function()
		if world.on_focus then world.on_focus() end
		return world.window[1], world.window[2]
	end }
	package.loaded[DIRECTORY] = { entries = function(root)
		world.root, world.listed = root, world.listed + 1
		if not world.table then return nil, "refused" end
		local entries = { { name = "sys", kind = "directory" }, { name = "stat", kind = "file" } }
		for pid in pairs(world.table) do entries[#entries + 1] = { name = pid, kind = "directory" } end
		return entries
	end }
	local logger = h.make_logger_stub()
	for _, level in ipairs({ "debug", "warn" }) do
		logger[level] = function(source, text, ...)
			assert(source == LIFECYCLE, "the log names its module")
			world.logs[#world.logs + 1] = text:format(...)
		end
	end
	package.loaded[LOGGER] = logger
	io.open = function(path, mode)
		local pid = path:match("^/proc/([^/]+)/stat$")
		if not pid then return open(path, mode) end
		local record = world.table[pid]
		if record == nil then return nil, "ENOTDIR", 20 end
		if type(record) == "number" then return nil, "refused", record end
		if type(record) == "string" then record = { line = record } end
		return { read = function() return record.line, "refused", record.errno end, close = function() if record.close ~= nil then return record.close end; return true end }
	end
	local ok, err = pcall(function() body(h.fresh_module(LIFECYCLE), world) end)
	io.open = open
	restore()
	if not ok then error(err, 0) end
end

--- Records every launch and quit.
local function observed(lifecycle)
	local events = {}
	lifecycle.onAppLaunch(function(name) events[#events + 1] = "+" .. name end)
	lifecycle.onAppQuit(function(name) events[#events + 1] = "-" .. name end)
	return events
end

h.describe("focus polls", function()
	h.it("(lifecycle-polls) answer the focused window, empty when it is unknown", function()
		with_polls(function(lifecycle, world)
			h.assert_eq(lifecycle.getForegroundApp(), { appId = "editor", windowTitle = "a" })
			for _, window in ipairs({ { nil }, { "text" }, { {} }, { { appId = 7, windowTitle = false } } }) do
				world.window = window
				h.assert_eq(lifecycle.getForegroundApp(), { appId = "", windowTitle = "" })
			end
			world.on_focus = function() error("no display") end
			h.assert_eq(lifecycle.getForegroundApp(), { appId = "", windowTitle = "" })
		end)
	end)

	h.it("(lifecycle-polls) tell a move from a new title, field by field", function()
		with_polls(function(lifecycle, world)
			local events = {}
			lifecycle.onFocusChange(function(...) events[#events + 1] = { ... } end)
			lifecycle.start()
			local function poll(app, title, native)
				world.window = { { appId = app, windowTitle = title }, native }
				lifecycle.tick(1)
				local event = events[1]
				events = {}
				return event
			end
			h.assert_nil(poll("editor", "a", "w1"))
			h.assert_eq(poll("editor", "b", "w1"), { "editor", "b", false })
			h.assert_eq(poll("editor", "b", "w2"), { "editor", "b", true })
			h.assert_eq(poll("shell", "b", "w2"), { "shell", "b", true })
			h.assert_eq(poll("shell", "b", nil), { "shell", "b", true })
			h.assert_nil(poll("shell", "b", 7), "an identity that is no text is none")
			-- The same bytes cut elsewhere are another window.
			poll("1", "", "1")
			h.assert_eq(poll("", "1", "11:"), { "", "1", true })
			poll("11:x", "", "")
			h.assert_eq(poll("x", "", "01"), { "x", "", true })
			local long = ("x"):rep(18)
			poll("", long .. "0:", "1c")
			h.assert_eq(poll("", "", "c0:" .. long), { "", "", true })
			poll("1c", long .. "xx", "")
			h.assert_eq(poll("c" .. long .. "xx", "", ""), { "c" .. long .. "xx", "", true })
		end)
	end)
end)

h.describe("focus polls: what they cannot ask or call", function()
	h.it("(lifecycle-polls) take a window they cannot ask about as one without a name", function()
		with_polls(function(lifecycle, world)
			local events = 0
			lifecycle.onFocusChange(function() events = events + 1 end)
			world.window = { nil }
			lifecycle.start()
			world.window = { { appId = "", windowTitle = "" }, "" }
			lifecycle.tick(1)
			h.assert_eq(events, 0)
		end)
	end)

	h.it("(lifecycle-polls) do not run inside one of their own answers", function()
		with_polls(function(lifecycle, world)
			local events = {}
			lifecycle.onFocusChange(function(name)
				events[#events + 1] = name
				world.window = { { appId = name .. "!", windowTitle = "" }, "" }
				if #events < 3 then lifecycle.tick(1) end
			end)
			lifecycle.start()
			world.window = { { appId = "x", windowTitle = "" }, "" }
			lifecycle.tick(1)
			h.assert_eq(events, { "x" })
			lifecycle.tick(1)
			h.assert_eq(events, { "x", "x!" })
		end)
	end)

	h.it("(lifecycle-polls) refuse a listener that cannot be called, by its registration", function()
		with_polls(function(lifecycle, world)
			for _, method in ipairs({ "onFocusChange", "onAppLaunch", "onAppQuit" }) do
				lifecycle[method]("x")
				h.assert_eq(world.logs[#world.logs], method .. "(): argument is not a function — ignored.")
			end
			lifecycle.start()
			h.assert_eq(world.listed, 0, "a refused listener wants no table")
		end)
	end)
end)

h.describe("focus polls: their life", function()
	h.it("(lifecycle-polls) run between a start and a stop, once each", function()
		with_polls(function(lifecycle, world)
			local events = 0
			lifecycle.onFocusChange(function() events = events + 1 end)
			local function move() world.window = { { appId = "x" .. math.random(), windowTitle = "" }, "" }; lifecycle.tick(1) end
			move(); lifecycle.stop()
			h.assert_eq({ events, world.logs }, { 0, {} })
			lifecycle.start(); lifecycle.start()
			h.assert_eq(world.logs, { "start(): polling adapters started (call M.tick() at 0.25 s)." })
			move(); lifecycle.start(); lifecycle.tick(2)
			h.assert_eq(events, 1, "a second start is no new baseline")
			lifecycle.stop(); lifecycle.stop(); move()
			h.assert_eq({ events, #world.logs, world.logs[2] }, { 1, 2, "stop(): polling adapters stopped." })
			lifecycle.start(); lifecycle.tick(1)
			h.assert_eq(events, 1, "a new start looks again before it compares")
		end)
	end)

	h.it("(lifecycle-polls) report a poll that raised", function()
		with_polls(function(lifecycle, world)
			observed(lifecycle)
			lifecycle.start()
			lifecycle.tick(nil)
			h.assert_contains(world.logs[2], "tick(): poll error — ")
			h.assert_contains(world.logs[2], "arithmetic")
			lifecycle.tick(1)
			h.assert_eq(#world.logs, 2, "the next poll runs")
		end)
	end)
end)

h.describe("program polls", function()
	h.it("(lifecycle-polls) read the kernel's table every eighth tick, for any listener", function()
		for _, method in ipairs({ "onAppLaunch", "onAppQuit" }) do
			with_polls(function(lifecycle, world)
				lifecycle[method](function() end)
				lifecycle.start()
				h.assert_eq({ world.root, world.listed }, { "/proc", 1 })
				for tick = 1, 16 do
					lifecycle.tick(tick)
					h.assert_eq(world.listed, 1 + math.floor(tick / 8), method .. " tick " .. tick)
				end
			end)
		end
	end)

	h.it("(lifecycle-polls) tell what appeared and what went", function()
		with_polls(function(lifecycle, world)
			local events = observed(lifecycle)
			lifecycle.start()
			world.table["2"] = "2 (a (b) c) R 1 "
			lifecycle.tick(8)
			world.table["2"] = nil
			lifecycle.tick(16)
			lifecycle.tick(24)
			h.assert_eq(events, { "+a (b) c", "-a (b) c" })
		end)
	end)
end)

h.describe("program polls: one record and what is left of it", function()
	h.it("(lifecycle-polls) leave out what exited, is unnamed or went meanwhile", function()
		with_polls(function(lifecycle, world)
			local events = observed(lifecycle)
			lifecycle.start()
			for pid, record in pairs({ ["2"] = "2 (zombie) Z 1 ", ["3"] = "3 (dead) X 1 ", ["4"] = "4 (dying) x 1 ", ["5"] = "5 () S 1 ", ["6"] = 2, ["7"] = 3,
				["8"] = { errno = 3 }, ["9"] = "9 (stopped) t 1 " }) do world.table[pid] = record end
			lifecycle.tick(8)
			h.assert_eq(events, { "+stopped" })
		end)
	end)

	h.it("(lifecycle-polls) learn nothing from a table they could not read whole", function()
		for name, spoil in pairs({
			listing = function(world) world.table = nil end, refused = function(world) world.table["2"] = 13 end,
			["read error"] = function(world) world.table["2"] = { errno = 5 } end, close = function(world) world.table["2"] = { line = "2 (b) S 1 ", close = false } end,
			empty = function(world) world.table["2"] = "" end, unnamed = function(world) world.table["2"] = "2 b S 1 " end, cut = function(world) world.table["2"] = "2 (b" end,
			stateless = function(world) world.table["2"] = "2 (b)" end, ["bad state"] = function(world) world.table["2"] = "2 (b) q 1" end,
			glued = function(world) world.table["2"] = "2 (b)S 1" end, reversed = function(world) world.table["2"] = "2 )b( S" end, nobody = function(world) world.table = {} end,
		}) do
			with_polls(function(lifecycle, world)
				local events = observed(lifecycle)
				world.table["2"] = "2 (b) S 1 "
				lifecycle.start()
				spoil(world)
				lifecycle.tick(8)
				h.assert_eq(events, {}, name)
				world.table = { ["1"] = "1 (init) S 0 ", ["3"] = "3 (new) S 1 " }
				lifecycle.tick(16)
				h.assert_eq(events, { "+new", "-b" }, name .. ": the last whole table stays the reference")
			end)
		end
	end)

	h.it("(lifecycle-polls) only learn the first table they can read", function()
		with_polls(function(lifecycle, world)
			local events, table_read = observed(lifecycle), world.table
			world.table = nil
			lifecycle.start()
			world.table = table_read
			lifecycle.tick(8)
			h.assert_eq({ events, #world.logs }, { {}, 1 }, "and raise nothing for having none before")
			world.table["2"] = "2 (b) S 1 "
			lifecycle.tick(16)
			h.assert_eq(events, { "+b" })
		end)
	end)

	h.it("(lifecycle-polls) stop telling once a listener stopped them", function()
		with_polls(function(lifecycle, world)
			local told = {}
			lifecycle.onFocusChange(function() lifecycle.stop() end)
			lifecycle.onAppLaunch(function(name) told[#told + 1] = name end)
			lifecycle.start()
			world.window = { { appId = "other", windowTitle = "" }, "w2" }
			world.table["2"] = "2 (b) S 1 "
			local listed = world.listed
			lifecycle.tick(8)
			h.assert_eq({ told, world.listed }, { {}, listed }, "a stopped poll reads nothing more")
		end)
	end)
end)
