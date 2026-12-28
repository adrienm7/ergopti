--- tests/unit/updater/ui/download_window/test_pending_queue_edges.lua

--- ==============================================================================
--- MODULE: Download Pending Queue Edges
--- DESCRIPTION:
--- A drain leaves a queue as good as new, and only a queue this owner built is
--- accepted, each refusal saying which contract was broken.
--- ==============================================================================

local helpers = require("tests.helpers")
local Queue = require("updater.ui.download_window.pending_queue")

--- Asserts that a call raises with a message.
local function refuses(fn, message)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(err):find(message, 1, true) ~= nil, tostring(err))
end

helpers.describe("download pending queue edges", function()
	helpers.it("replays nothing of a drained burst into the next one", function()
		local queue = Queue.new()
		Queue.push(queue, "setKind", "kind")
		Queue.push(queue, "addLog", "old")
		Queue.drain(queue)
		helpers.assert_eq({ Queue.drain(queue) }, { {}, 0 })
		for index = 1, 200 do Queue.push(queue, "addLog", tostring(index)) end
		local codes, dropped = Queue.drain(queue)
		helpers.assert_eq(dropped, 0, "a drained queue holds a whole ring again")
		helpers.assert_eq(#codes, 200)
		helpers.assert_eq(codes[1], "1")
		helpers.assert_eq(codes[200], "200")
	end)

	helpers.it("refuses a look-alike table it did not build", function()
		local function lookalike()
			return { state = {}, sequence = 0, logs = {}, log_head = 1, log_count = 0, dropped = 0 }
		end
		local message = "pending presentation queue must be created by new()"
		refuses(function() Queue.push(lookalike(), "setKind", "code") end, message)
		refuses(function() Queue.push(setmetatable(lookalike(), {}), "setKind", "code") end, message)
		refuses(function() Queue.drain(lookalike()) end, message)
		refuses(function() Queue.push("queue", "setKind", "code") end, message)
	end)

	helpers.it("names the refused key or command", function()
		local queue = Queue.new()
		refuses(function() Queue.push(queue, "unknown", "code") end, "unknown pending presentation key")
		refuses(function() Queue.push(queue, "setKind", "") end,
			"presentation command must be a non-empty string")
	end)
end)
