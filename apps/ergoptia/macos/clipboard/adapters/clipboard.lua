--- clipboard/adapters/clipboard.lua

--- ==============================================================================
--- MODULE: Clipboard Adapter (Hammerspoon)
--- DESCRIPTION:
--- Hammerspoon implementation of the Clipboard port contract defined in
--- apps/ergoptia/_shared/core/ports/Clipboard.spec.js. Wraps hs.pasteboard behind
--- four canonical methods (read, write, save, restore) so domain modules can
--- interact with the system clipboard without coupling to hs APIs.
---
--- FEATURES & RATIONALE:
--- 1. Fail-safe returns: read() and save() return nil instead of crashing when
---    the clipboard is empty or contains non-text data; write() and restore()
---    return false on any error so callers can branch on the result.
--- 2. Defensive pcall: hs.pasteboard calls can raise on permission denial or
---    when the pasteboard daemon is temporarily unavailable; every call is
---    wrapped in pcall to prevent propagation.
--- 3. Nil-restore support: restore(nil) clears the clipboard rather than writing
---    a literal "nil" string, preserving the original pre-save state cleanly.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")
local TableUtil = require("core.text.engine.table_util")

local LOG = "clipboard.adapters.clipboard"





-- ==================================
-- ==================================
-- ======= 1/ Adapter Methods =======
-- ==================================
-- ==================================

--- Reads the current clipboard contents.
--- @return string|nil The clipboard text, or nil if empty or non-text.
function M.read()
	local ok, result = pcall(function()
		return hs.pasteboard.getContents()
	end)

	if not ok then
		Logger.error(LOG, "read(): pasteboard error — %s", tostring(result))
		return nil
	end

	if type(result) ~= "string" then
		return nil
	end

	return result
end

--- Reads native ownership metadata without logging or adopting a failed read.
--- This macOS-private extension does not change the four-method Clipboard port.
--- @return integer|nil count Zero is a valid native generation.
--- @return string|nil error
function M._change_count()
	local ok, count = pcall(function() return hs.pasteboard.changeCount() end)
	if not ok or math.type(count) ~= "integer" or count < 0 then
		return nil, "native clipboard change count is unavailable"
	end
	return count
end

--- Captures metadata before any diagnostic can reenter another clipboard owner.
local function capture_ownership(receipt)
	if receipt == nil then return end
	local count, detail = M._change_count()
	receipt.count, receipt.count_ok, receipt.detail = count, count ~= nil, detail
end

--- Refuses a private conditional mutation before touching a foreign pasteboard.
local function admit_ownership(receipt)
	if receipt == nil then return true end
	receipt.attempted = false
	capture_ownership(receipt)
	if receipt.count_ok ~= true then return false end
	if receipt.expected_count ~= nil and receipt.count ~= receipt.expected_count then
		receipt.detail = "native clipboard ownership changed"
		return false
	end
	receipt.attempted = true
	return true
end

--- Writes text to the clipboard.
--- @param text string The text to place on the clipboard.
--- @param receipt table|nil Private macOS conditional ownership receipt.
--- @return boolean True on success, false on error.
function M.write(text, receipt)
	if not admit_ownership(receipt) then
		Logger.error(LOG, "write(): ownership check refused — %s", tostring(receipt.detail))
		return false, receipt
	end
	local ok, result = pcall(function()
		return hs.pasteboard.setContents(text)
	end)
	capture_ownership(receipt)

	if not ok or result ~= true then
		Logger.error(LOG, "write(): pasteboard error — %s", tostring(result))
		return false, receipt
	end

	Logger.debug(LOG, "write(): %d char(s) written to clipboard", #tostring(text))
	return true, receipt
end

-- The nspasteboard.org markers clipboard managers (Maccy, Raycast, Alfred,
-- Paste) read to leave an item out of their history: transient, since the
-- driver restores the user's clipboard right after the paste, and concealed,
-- since an expansion or an LLM answer may hold private text.
-- The marker a password manager (1Password, Bitwarden, KeePassXC) puts on a copied secret.
local CONCEALED_TYPE = "org.nspasteboard.ConcealedType"
local TRANSIENT_TYPES = { "org.nspasteboard.TransientType", CONCEALED_TYPE }

--- Reads the clipboard for a window that shows it (the hotstring palette's New
--- form): never a password manager's secret, which carries the concealed
--- marker. A pasteboard whose types cannot be read is not shown either.
--- @return table preview { text? } or { concealed = true }; {} when unreadable.
function M.read_for_preview()
	local ok, types = pcall(hs.pasteboard.contentTypes)
	if not ok or type(types) ~= "table" then return {} end
	for _, uti in ipairs(types) do
		if uti == CONCEALED_TYPE then return { concealed = true } end
	end
	local text = M.read()
	if text == nil or text == "" then return {} end
	return { text = text }
end

--- Adds the transient markers to the payload the caller has just written. The
--- add form keeps the payload and the change count; NSPasteboard refuses it
--- once another process has written the pasteboard, so a marker never lands on
--- a user's copy. A refusal leaves the paste valid, only visible to managers.
--- @return boolean marked True when every marker was added.
function M.mark_transient()
	for _, uti in ipairs(TRANSIENT_TYPES) do
		local ok, added = pcall(hs.pasteboard.writeDataForUTI, uti, "", true)
		if not ok or added ~= true then
			Logger.warn(LOG, "Transient pasteboard marker %s was not added (%s).", uti, tostring(added))
			return false
		end
	end
	return true
end

--- Writes a temporary paste payload: write() plus the transient markers.
--- @param text string The text to place on the clipboard.
--- @param receipt table|nil Private macOS conditional ownership receipt.
--- @return boolean True on success, false on error.
function M.write_transient(text, receipt)
	local written, returned = M.write(text, receipt)
	if written == true then M.mark_transient() end
	return written, returned
end

--- Whether the pasteboard carries one of the nspasteboard.org markers.
--- @return boolean|nil concealed Nil when its types cannot be read.
local function concealed()
	-- One type list per pasteboard item.
	local ok, items = pcall(function() return hs.pasteboard.allContentTypes() end)
	if not ok or type(items) ~= "table" then return nil end
	for _, types in ipairs(items) do
		for _, uti in ipairs(types) do
			for _, marker in ipairs(M.TRANSIENT_TYPES) do
				if uti == marker then return true end
			end
		end
	end
	return false
end

--- Reads the clipboard to show it to the user, never a password manager's.
--- The types are checked before the text, so a secret is never read, and again
--- after it, since another application may have copied in between.
--- @return string|nil text
--- @return string|nil reason "empty", "concealed" or "unreadable".
function M.read_for_display()
	local before = concealed()
	if before ~= false then return nil, before and "concealed" or "unreadable" end
	local text = M.read()
	local after = concealed()
	if after ~= false then return nil, after and "concealed" or "unreadable" end
	if text == nil or text == "" then return nil, "empty" end
	return text
end

--- Saves ALL current clipboard data (all pasteboard types: text, images, files, etc.).
--- Uses readAllData() so non-text content (images, RTF, file URLs) is preserved.
--- Returns nil when the clipboard is empty; a truthy table otherwise.
--- @param quiet boolean|nil Suppress synchronous diagnostics in event callbacks.
--- @return table|nil Pasteboard data table, or nil if empty/error.
--- @return boolean read_ok True when nil means an empty clipboard, false on error.
--- @return integer|nil count Native generation captured with the snapshot.
function M.save(quiet)
	local function report(level, ...)
		if not quiet then Logger[level](LOG, ...) end
	end
	-- Hammerspoon's readAllData() snapshots only the first pasteboard item.
	-- Refuse known multi-item content so a later restore cannot discard items.
	if not hs or not hs.pasteboard or type(hs.pasteboard.allContentTypes) ~= "function" then
		report("error", "save(): pasteboard item enumeration is unavailable.")
		return nil, false
	end
	local before = M._change_count()
	if before == nil then
		report("error", "save(): pasteboard generation is unavailable.")
		return nil, false
	end
	local checked, items = pcall(hs.pasteboard.allContentTypes)
	if not checked or type(items) ~= "table" or #items > 1 then
		report("error", "save(): cannot preserve every pasteboard item.")
		return nil, false
	end
	local ok, result = pcall(function()
		return hs.pasteboard.readAllData()
	end)

	if not ok then
		report("error", "save(): pasteboard error — %s", tostring(result))
		return nil, false
	end

	if type(result) ~= "table" then
		report("error", "save(): pasteboard returned %s instead of a data table", type(result))
		return nil, false
	end
	local after = M._change_count()
	if after == nil or after ~= before then
		report("error", "save(): pasteboard changed or became unavailable during the snapshot.")
		return nil, false
	end
	-- Hammerspoon's readAllData() omits a type when its native data provider
	-- returns nil. Restoring that partial table would silently lose that type.
	if #items == 1 then
		if type(items[1]) ~= "table" then
			report("error", "save(): pasteboard item types are unavailable.")
			return nil, false
		end
		for _, uti in ipairs(items[1]) do
			if type(uti) ~= "string" or type(result[uti]) ~= "string" then
				report("error", "save(): a pasteboard type could not be preserved.")
				return nil, false
			end
		end
	elseif next(result) ~= nil then
		report("error", "save(): pasteboard changed during the snapshot.")
		return nil, false
	end
	-- readAllData() returns an empty table when clipboard is empty.
	if next(result) == nil then
		return nil, true, after
	end

	-- readAllData() is a UTI-string-keyed HASH table, not an array, so `#result`
	-- always reports 0. Count with pairs() so the diagnostic is truthful (F-I3).
	local n = TableUtil.count(result)
	report("debug", "save(): clipboard snapshot taken (%d type(s)).", n)
	return result, true, after
end

--- Restores the clipboard to a previously saved value.
--- Clears the clipboard when saved is nil.
--- Uses writeAllData() to restore all pasteboard types, not just text.
--- @param saved table|nil The pasteboard data to restore, or nil to clear.
--- @param receipt table|nil Private macOS conditional ownership receipt.
--- @return boolean True on success, false on error.
function M.restore(saved, receipt)
	if not admit_ownership(receipt) then
		Logger.error(LOG, "restore(): ownership check refused — %s", tostring(receipt.detail))
		return false, receipt
	end
	local ok, result = pcall(function()
		if saved == nil then
			hs.pasteboard.clearContents()
			return true
		else
			return hs.pasteboard.writeAllData(saved)
		end
	end)
	capture_ownership(receipt)

	if not ok or result ~= true then
		Logger.error(LOG, "restore(): pasteboard error — %s", tostring(result))
		return false, receipt
	end

	Logger.debug(LOG, "restore(): clipboard %s", saved == nil and "cleared" or "restored")
	return true, receipt
end

return M
