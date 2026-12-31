--- common/tests/lua/clipboard_history_leftover_contract.lua

--- ==============================================================================
--- MODULE: Clipboard History Leftover Contract
--- DESCRIPTION:
--- What becomes of a history the disk or the key store holds on to: what the user
--- forgot never comes back, and what a refused write left is written at the stop.
--- ==============================================================================

local M = {}

--- @param helpers table The driver's test helpers.
--- @param with_copy function(run) Runs `run(desk)` on a history that wrote one copy to the disk.
---   `desk.owner()` is the running history, `desk.settle()` lets its writes end, `desk.restart()`
---   stops the driver and starts it again on the same disk.
function M.register(helpers, with_copy)
	local function count(desk) return #desk.owner().service().history.clips end

	helpers.it("does not bring back what it forgot when neither its file nor its key could be deleted", function()
		with_copy(function(desk)
			local service = desk.owner().service()
			local ports = service.ports
			local delete, forget = ports.delete, ports.keys.forget
			ports.delete = function() return false end
			ports.keys.forget = function(done) done(false) end
			service:forget()
			helpers.assert_eq(count(desk), 0, "the copies do not come back")
			ports.delete, ports.keys.forget = delete, forget
			desk.settle()
			desk.restart()
			helpers.assert_eq(count(desk), 0, "the next write took the place of the file")
		end)
	end)

	helpers.it("writes at the stop what a refused write left", function()
		with_copy(function(desk)
			local service = desk.owner().service()
			local ports = service.ports
			local write = ports.write
			ports.write = function() return false end
			helpers.assert_eq(service:save(), false, "the disk refuses")
			ports.write = write
			service:clear()
			-- No timer is left to write it: only the stop can.
			ports.cancel(service.saving)
			service.saving = nil
			desk.restart()
			helpers.assert_eq(count(desk), 0, "the stop wrote what the refused write could not")
		end)
	end)
end

return M
