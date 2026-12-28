--- tests/unit/updater/engine/check/test_review_manager_owners.lua

--- ==============================================================================
--- MODULE: Owned Update Edges A Port Can Produce (Linux)
--- DESCRIPTION:
--- A publication that fails while the download starts, an end signal sent twice,
--- an installer that raises an operation and a callback that is no function.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

--- A log whose error lines cannot be written.
local function lose_error_lines(lines)
	setmetatable(lines, { __newindex = function(list, index, line)
		if line:find("^error ") then error("the log is gone") end
		rawset(list, index, line)
	end })
end

helpers.describe("owned download edges", function()
	helpers.it("(start-raising-log) does not admit a transfer whose publication raised", function()
		World.run({ start = function(h, held)
			held.settled = true
			lose_error_lines(h.lines)
			h.terminal(nil, "checksum mismatch", "verify")
			return held.object
		end }, function(h)
			local admitted = h.download()
			setmetatable(h.lines, nil)
			helpers.assert_eq({ admitted, h.transfer.cancels, #h.answers }, { false, 1, 0 })
		end)
	end)

	helpers.it("(refusal-function) calls nothing but a function back on a refused source", function()
		World.run({}, function(h)
			local calls = 0
			local callable = setmetatable({}, { __call = function() calls = calls + 1 end })
			local admitted = h.manager.download_release(h.release, callable, function() return false end)
			helpers.assert_eq({ admitted, calls, h.dispatches }, { false, 0, 0 })
		end)
	end)
end)

helpers.describe("owned install edges", function()
	helpers.it("(install-ended-twice) asks a finished installer nothing more", function()
		World.run({}, function(h)
			h.verify()
			h.install()
			h.install_done(true)
			h.installer.ack()
			helpers.assert_eq(#h.installed, 1)
			local probes = 0
			h.installer.probe = function() probes = probes + 1 end
			h.installer.ack()
			helpers.assert_eq({ probes, #h.installed }, { 0, 1 })
		end)
	end)

	helpers.it("(install-raised-operation) never adopts what the installer raised", function()
		World.run({ install = function(_, held) error(held.object, 0) end }, function(h)
			h.verify()
			helpers.assert_eq(h.install(), false)
			helpers.assert_eq({ #h.installer.listeners, h.installer.cancels, #h.installed }, { 0, 0, 0 })
		end)
	end)
end)
