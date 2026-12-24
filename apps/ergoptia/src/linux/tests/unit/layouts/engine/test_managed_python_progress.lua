--- tests/unit/layouts/engine/test_managed_python_progress.lua

--- ==============================================================================
--- MODULE: Ergopti's Own Python, Transfer Ownership And Progress (Linux)
--- DESCRIPTION:
--- The download is owned until its process, pipes and destination are proved
--- retired, and the window only watches: whatever a window or a size watch does,
--- the installation and every caller waiting for it get their one answer. These
--- cases break each native receipt and each window call in turn.
--- ==============================================================================

local helpers = require("tests.helpers")
local Trace = require("tests.support.layouts.engine.managed_python_trace")

local STARTED = { "confirm 100", "stage " .. Trace.ROOT }
local DONE = "done true " .. Trace.INTERPRETER .. " nil"
local SETTLED = { ok = true, status = 200 }

local function raises() error("refused by the fixture", 0) end

--- A window that writes each call it gets.
--- @param seen table
--- @param overrides table|nil
--- @return table port
local function window(seen, overrides)
	local port = {}
	for _, name in ipairs({ "transfer", "step", "finished" }) do
		port[name] = function(...)
			local words = { name }
			for index = 1, select("#", ...) do words[#words + 1] = tostring((select(index, ...))) end
			seen[#seen + 1] = table.concat(words, " ")
		end
	end
	for name, call in pairs(overrides or {}) do port[name] = call end
	return port
end

local function ownership()
	helpers.it("keeps the staging folder reserved when the download's ownership is unproved", function()
		local function answers(...)
			local values = { n = select("#", ...), ... }
			return function() return values[1], values[2] end
		end
		local cases = {
			raised = raises, no_status = answers(nil, Trace.operation(SETTLED, { closed = true })),
			no_operation = answers(true, nil),
			vague_status = answers("yes", Trace.operation(SETTLED, { started = "yes", closed = true })),
			disagreeing = answers(true, Trace.operation(SETTLED, { started = false, closed = true })),
		}
		for _, method in ipairs({ "is_settled", "on_settled", "settled_result" }) do
			cases[method] = answers(true, Trace.operation(SETTLED, { closed = true, [method] = "absent" }))
		end
		for name, download in pairs(cases) do
			local stopped = 0
			local trace, _, _, logged = Trace.install({ download = download, progress = function() return window({}) end,
				watch_size = function() return function() stopped = stopped + 1 end end })
			helpers.assert_eq(trace, STARTED, name)
			helpers.assert_eq(#logged.error, 1, name .. ": a folder kept for ever is reported")
			local proved = name ~= "raised" and name ~= "no_status" and name ~= "vague_status"
			helpers.assert_eq(stopped, proved and 1 or 0, name .. ": a watch that started is stopped")
		end
	end)

	helpers.it("keeps it reserved when the settlement cannot be followed", function()
		for name, subscribe in pairs({ raised = raises, refused = function() return false end,
			vague = function() return "yes" end }) do
			local stopped = 0
			local operation = Trace.operation(SETTLED, { closed = true, on_settled = subscribe })
			local trace, _, _, logged = Trace.install({ download = function() return true, operation end,
				progress = function() return window({}) end,
				watch_size = function() return function() stopped = stopped + 1 end end })
			helpers.assert_eq(trace, STARTED, name)
			helpers.assert_eq({ stopped, #logged.error }, { 1, 1 }, name)
		end
	end)

	helpers.it("waits for an exact settlement and takes it once", function()
		local closed = false
		local operation = Trace.operation(SETTLED, { is_settled = function()
			if closed == "raise" then raises() end
			return closed
		end })
		local trace = Trace.install({ download = function() return true, operation end })
		for _, unproved in ipairs({ false, "raise", "closed" }) do
			closed = unproved
			operation.listener()
			helpers.assert_eq(trace, STARTED, tostring(unproved))
		end
		closed = true
		operation.listener()
		operation.listener()
		helpers.assert_eq(Trace.from(trace, "done"), { DONE }, "a second notice installs nothing again")
	end)

	helpers.it("refuses a transfer that was not admitted or whose result is lost", function()
		for name, operation in pairs({
			refused = Trace.operation(SETTLED, { started = false, closed = true }),
			lost = Trace.operation(nil, { closed = true, settled_result = raises }),
		}) do
			local trace = Trace.install({ download = function() return operation.started, operation end })
			helpers.assert_eq(Trace.from(trace, "remove"), { "remove /stage",
				"done false python_download_failed the download was not admitted or did not return a settled result" }, name)
		end
	end)
end

local function progress()
	helpers.it("tells the window every byte count the archive can have, never more", function()
		local seen, grow = {}, nil
		local operation = Trace.operation(SETTLED)
		local _, _, _, logged = Trace.install({ download = function() return true, operation end,
			progress = function(total) seen[1] = "open " .. total; return window(seen) end,
			watch_size = function(path, on_bytes) seen[#seen + 1] = "watch " .. path; grow = on_bytes; return function() end end })
		for _, bytes in ipairs({ 0, 40, -1, "50", 100, 101 }) do grow(bytes) end
		operation.retire()
		helpers.assert_eq(seen, { "open 100", "step download", "transfer 0 100", "watch /stage/archive.tar.gz",
			"transfer 0 100", "transfer 40 100", "transfer 100 100", "transfer 100 100",
			"step verify", "step unpack", "finished true " .. Trace.INTERPRETER .. " nil" })
		helpers.assert_eq(#logged.error, 0, "a watch that stops is no fault")
	end)

	helpers.it("tells the window why the install failed", function()
		local seen = {}
		Trace.install({ progress = function() return window(seen) end, size = function() return 1 end })
		helpers.assert_eq(seen[#seen], "finished false python_download_failed the archive is not 100 bytes")
	end)

	helpers.it("installs whatever the window or the size watch does, and logs each refusal", function()
		-- Each case and the errors it leaves: the window is told of three steps, one transfer and one end.
		local cases = {
			unopened = { { progress = raises }, 1 }, headless = { { progress = function() return "no window" end }, 0 },
			unwatched = { { watch_size = raises }, 1 }, unstoppable = { { watch_size = function() return "no stop" end }, 1 },
			stuck = { { watch_size = function() return raises end }, 1 },
		}
		for call, errors in pairs({ transfer = 1, step = 3, finished = 1 }) do
			cases[call] = { { progress = function() return window({}, { [call] = raises }) end }, errors }
		end
		for name, case in pairs(cases) do
			case[1].progress = case[1].progress or function() return window({}) end
			local trace, _, _, logged = Trace.install(case[1])
			helpers.assert_eq(Trace.from(trace, "done"), { DONE }, name)
			helpers.assert_eq(#logged.error, case[2], name)
		end
	end)

	helpers.it("says a size watch cannot be followed as soon as it is refused", function()
		local operation = Trace.operation(SETTLED)
		for name, watch_size in pairs({ raised = raises, vague = function() return "no stop" end }) do
			local _, _, _, logged = Trace.install({ download = function() return true, operation end,
				progress = function() return window({}) end, watch_size = watch_size })
			helpers.assert_eq(#logged.error, 1, name)
		end
	end)

	helpers.it("forgets the install in flight with its waiters and window on a reset", function()
		local seen, operation = {}, Trace.operation(SETTLED)
		local trace, Managed, deps = Trace.install({ download = function() return true, operation end,
			progress = function() return window(seen) end })
		Managed._reset_for_test()
		local told, second = #seen, {}
		deps.progress = nil
		deps.download = function() return true, Trace.operation(SETTLED, { closed = true }) end
		Managed.ensure(deps, Trace.recorder(second))
		helpers.assert_eq({ second, #seen }, { { DONE }, told })
		helpers.assert_eq(Trace.from(trace, "done"), {})
	end)

	helpers.it("logs a waiting caller that fails and still answers the next one", function()
		local operation = Trace.operation(SETTLED)
		local trace, Managed, deps, logged = Trace.install({ download = function() return true, operation end })
		local last = {}
		Managed.ensure(deps, raises)
		Managed.ensure(deps, Trace.recorder(last))
		operation.retire()
		helpers.assert_eq({ trace[#trace], last[1] }, { DONE, DONE })
		helpers.assert_eq(#logged.error, 1)
	end)
end

local function watching()
	helpers.it("watches the archive only for a window and a transfer that started", function()
		local watched = 0
		local function watch_size() watched = watched + 1; return function() end end
		Trace.install({ watch_size = watch_size })
		helpers.assert_eq(watched, 0, "nobody is looking")
		Trace.install({ watch_size = watch_size, progress = function() return window({}) end,
			download = function() return false, Trace.operation(SETTLED, { started = false, closed = true }) end })
		helpers.assert_eq(watched, 0, "nothing is being written")
	end)

	helpers.it("shares one install, then starts afresh with no window left over", function()
		local seen, operation = {}, Trace.operation({ ok = false, status = 500 })
		local trace, Managed, deps = Trace.install({ download = function() return true, operation end,
			progress = function() return window(seen) end })
		local second = {}
		Managed.ensure(deps, Trace.recorder(second))
		helpers.assert_eq(trace, STARTED)
		operation.retire()
		helpers.assert_eq(second, { "done false python_download_failed 500" })
		helpers.assert_eq(trace[#trace], second[1])
		local count = #seen
		deps.progress = nil
		deps.download = function() return true, Trace.operation(SETTLED, { closed = true }) end
		Managed.ensure(deps, Trace.recorder(second))
		helpers.assert_eq(second[2], DONE, "a failed install can be tried again")
		helpers.assert_eq(#second, 2)
		helpers.assert_eq(#seen, count, "the closed window is told nothing more")
	end)
end

helpers.describe("managed Python transfer: ownership", ownership)
helpers.describe("managed Python transfer: progress", progress)
helpers.describe("managed Python transfer: size watch and later installs", watching)
