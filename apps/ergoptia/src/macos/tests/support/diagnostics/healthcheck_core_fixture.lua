--- tests/support/diagnostics/healthcheck_core_fixture.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Fixture (test support)
--- DESCRIPTION:
--- Loads diagnostics.ui.healthcheck.core over its recording world and reads
--- what the cases did to it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.support.diagnostics.healthcheck_core_contract")
local Doubles = require("tests.support.diagnostics.healthcheck_core_doubles")

local M = {}





-- ==========================
-- ==========================
-- ======= 1/ Loading =======
-- ==========================
-- ==========================

--- Runs a case over a freshly loaded core and its recording world.
--- @param body function body(core, w)
function M.with_core(body)
	local real_time = os.time
	local ok, err = xpcall(function()
		helpers.with_stub_scope(Contract.scope_names(), function()
			local previous_hs = rawget(_G, "hs")
			local w = Doubles.install()
			os.time = function() return w.now end
			local passed, failure = xpcall(function() body(require(Contract.CORE), w) end, debug.traceback)
			_G.hs = previous_hs
			if not passed then error(failure, 0) end
		end)
	end, debug.traceback)
	os.time = real_time
	if not ok then error(err, 0) end
end

--- Opens a window and runs the body on it.
--- @param body function body(core, w)
function M.with_window(body)
	M.with_core(function(core, w)
		helpers.assert_eq(core.show_window(), true)
		w.events, w.logs = {}, {}
		body(core, w)
	end)
end





-- ====================================
-- ====================================
-- ======= 2/ Reading the World =======
-- ====================================
-- ====================================

--- The logged texts of one level, in order.
--- @param w table
--- @param level string
--- @return table
function M.logged(w, level)
	local texts = {}
	for _, entry in ipairs(w.logs) do
		if entry.level == level then texts[#texts + 1] = entry.text end
	end
	return texts
end

--- Whether a level logged a line containing the fragment.
--- @param w table
--- @param level string
--- @param fragment string
--- @return boolean
function M.has_log(w, level, fragment)
	for _, text in ipairs(M.logged(w, level)) do
		if text:find(fragment, 1, true) then return true end
	end
	return false
end

--- Posts one body to the current page's handler.
--- @param w table
--- @param body any
function M.post(w, body)
	w.controller.callback({ body = body })
end

--- The last message pushed into the page.
--- @param w table
--- @return table|nil
function M.last_message(w)
	local script = w.scripts[#w.scripts]
	local index = script and script:match("receiveDiagnostics%(J(%d+)%)$")
	return index and w.encoded[tonumber(index)] or nil
end

--- How many native calls of one name the windows received.
--- @param w table
--- @param name string
--- @return integer
function M.native_count(w, name)
	local count = 0
	for _, call in ipairs(w.native) do
		if call[1] == name then count = count + 1 end
	end
	return count
end

return M
