--- clipboard/adapters/paste_report.lua

--- ==============================================================================
--- MODULE: What an Application Took of a Paste (Linux)
--- DESCRIPTION:
--- Reads the report the clipboard owner (clipboard/adapters/owner_worker.lua)
--- writes for a payload the driver pastes, one line per format an application
--- took, and turns it into the paste's waits: the keyboard is held until the
--- text is taken, not for a fixed delay.
---
--- FEATURES & RATIONALE:
--- 1. The report file loses its name as soon as both ends hold it, so nothing
---    is left behind.
--- 2. Without a report (the session's own writer) every wait keeps the fixed
---    delay a paste always had.
--- ==============================================================================

local M = {}

--- Opens the owner's report and removes its name.
--- @param path string
--- @return table|nil report { taken = fn() -> table, close = fn() }; nil when
---   the owner could not report.
function M.open(path)
	local file = io.open(path, "rb")
	os.remove(path)
	if not file then return nil end
	return {
		--- The formats an application took since the last call, in order.
		taken = function()
			local names = {}
			-- Reading at the end of a file sets its end flag: seek clears it.
			file:seek("cur", 0)
			for name in (file:read("*a") or ""):gmatch("[^\n]+") do names[#names + 1] = name end
			return names
		end,
		close = function() file:close() end,
	}
end

--- Forgets what was taken so far: a read before the paste chord, the driver's
--- own or a clipboard manager's, is not the application's paste. Called right
--- before that chord, which a field's report (field_report.lua) is told of.
--- @param report table|nil
function M.discard(report)
	if not report then return end
	report.taken()
	if report.announce then report.announce() end
end

--- Gives the session time to see a new clipboard before the paste chord. The
--- X11 owner has already read its ownership back from the server, which every
--- later request of any application goes through: it needs none.
--- @param report table|nil
--- @param session table { wait = fn(ms) -> boolean (false when refused), wayland,
---   settle_ms, delay_ms (the fixed delay), poll_ms, wanted (set of the formats
---   that carry the text) }.
--- @return boolean waited
function M.settle(report, session)
	if report and not session.wayland then return true end
	return session.wait(session.settle_ms)
end

--- Whether one of the formats taken since the last look is wanted.
local function took(report, wanted)
	for _, name in ipairs(report.taken()) do
		if wanted[name] then return true end
	end
	return false
end

--- Waits until an application took the pasted text, at most the fixed delay a
--- paste without a report needs.
--- @param report table|nil
--- @param session table As for settle().
--- @return boolean waited False when a wait was refused.
--- @return number left_ms Milliseconds left of the delay, 0 when it ran out.
function M.wait_taken(report, session)
	local wait, delay_ms, waited_ms = session.wait, session.delay_ms, 0
	if not report then return wait(delay_ms), 0 end
	while waited_ms < delay_ms do
		if not wait(session.poll_ms) then return false, 0 end
		waited_ms = waited_ms + session.poll_ms
		if took(report, session.wanted) then
			-- On X11 the answer is already in the application's own queue. A
			-- Wayland reader has the bytes in its pipe but may not have read them,
			-- unless its field already shows them.
			if session.wayland and not report.inserted then
				if not wait(session.settle_ms) then return false, 0 end
				waited_ms = waited_ms + session.settle_ms
			end
			return true, math.max(0, delay_ms - waited_ms)
		end
	end
	return true, 0
end

return M
