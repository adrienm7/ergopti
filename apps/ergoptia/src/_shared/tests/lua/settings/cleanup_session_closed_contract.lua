--- tests/lua/settings/cleanup_session_closed_contract.lua

--- ==============================================================================
--- MODULE: Cleanup Session Closed While It Cleans
--- DESCRIPTION:
--- Adopting the cleaned configuration can close the page. The session then owes
--- that page no answer, and still answers a page that stayed open.
--- ==============================================================================

local M = {}

--- Registers the contract with one driver's test helpers.
--- @param helpers table
function M.register(helpers)
	local Session = require("settings.engine.migration.cleanup_session")

	--- Cleans one unused key and returns what the page is answered.
	--- @param on_removed function Receives the session once the key is gone.
	--- @return table|nil answer
	local function clean(on_removed)
		local path = "/trusted/config.toml"
		local files = { [path] = '[script]\nlocale = "en"\n[obsolete]\nold = "x"\n' }
		local session
		session = Session.new({
			path = path, stamp = "20261224_120000",
			collect = function(_, mark) mark("script", "locale") end,
			read = function(target) return files[target], files[target] and "ok" or "absent" end,
			create_backup = function(target, content) files[target] = content; return true end,
			publish = function(target, content) files[target] = content; return true end,
			on_removed = function() on_removed(session) end,
		})
		local preview = session:handle("ready")
		return session:handle({ action = "clean", session = preview.session })
	end

	helpers.describe("cleanup session closed by its own adoption", function()
		helpers.it("answers nothing to the page that closed (lua-success-errors)", function()
			helpers.assert_eq(clean(function(session) session:close() end), nil)
		end)

		helpers.it("answers the outcome to a page that stayed open (lua-success-errors)", function()
			helpers.assert_eq(clean(function() end).status, "removed")
		end)
	end)
end

return M
