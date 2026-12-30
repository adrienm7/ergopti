--- clipboard/adapters/own_writes.lua

--- ==============================================================================
--- MODULE: Own Clipboard Writes (macOS)
--- DESCRIPTION:
--- Remembers which pasteboard change this process made, so the clipboard history
--- never records what the driver copied: a borrowed payload, the user's clipboard
--- it gave back, or a copy picked from the history itself.
---
--- FEATURES & RATIONALE:
--- 1. Every writer at once: the clipboard is written from ten modules, some
---    through the Clipboard adapter and some through hs.pasteboard. The native
---    functions are watched, so a writer added later is covered without a change.
--- 2. A clipboard given back carries no marker and is the user's own content,
---    maybe a secret copied in an application the history leaves out: only the
---    change count tells it from a new copy.
--- 3. Fails closed: a write whose count cannot be read makes the next count seen
---    ours, so at worst one copy is missed.
--- ==============================================================================

local M = {}

-- The functions of hs.pasteboard that change the clipboard.
local WRITERS = { "clearContents", "setContents", "writeAllData", "writeArchiverDataForUTI", "writeDataForUTI", -- system-api: hs.pasteboard
	"writeObjects", "writePListForUTI" }

-- Writer name -> { native, watched } while installed.
local _watched = nil
-- The change count of this process's latest write, and whether one went unread.
local _own_count, _unread = nil, false





-- =============================
-- =============================
-- ======= 1/ Public API =======
-- =============================
-- =============================

--- The change count of the general pasteboard.
--- @return integer|nil count Nil when the system does not say it.
local function change_count()
	local ok, count = pcall(hs.pasteboard.changeCount)
	return ok and math.type(count) == "integer" and count or nil
end

--- Watches the writers. A second start is a defect of the caller.
function M.install()
	if _watched then error("The clipboard writes are already watched.", 2) end
	_watched = {}
	for _, name in ipairs(WRITERS) do
		local native = hs.pasteboard[name]
		if type(native) == "function" then
			local function watched(...)
				local before = change_count()
				local results = table.pack(pcall(native, ...))
				local after = change_count()
				-- A refused write may have changed the clipboard before it refused.
				if after == nil then _unread = true
				elseif after ~= before then _own_count = after end
				if not results[1] then error(results[2], 0) end
				return table.unpack(results, 2, results.n)
			end
			_watched[name] = { native = native, watched = watched }
			hs.pasteboard[name] = watched
		end
	end
end

--- Gives the native functions back.
function M.uninstall()
	for name, pair in pairs(_watched or {}) do
		if hs.pasteboard[name] == pair.watched then hs.pasteboard[name] = pair.native end
	end
	_watched, _own_count, _unread = nil, nil, false
end

--- Whether a change of the pasteboard is this process's latest write.
--- @param count integer The change count.
--- @return boolean
function M.is_own(count)
	if _unread then _own_count, _unread = count, false end
	return count == _own_count
end

return M
