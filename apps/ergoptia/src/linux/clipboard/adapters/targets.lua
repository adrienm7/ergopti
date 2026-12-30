--- clipboard/adapters/targets.lua

--- ==============================================================================
--- MODULE: Clipboard Targets (Linux)
--- DESCRIPTION:
--- Names the formats a clipboard offers (X11 targets, Wayland MIME types) by what
--- the clipboard adapter needs of them: the text formats of a payload it pastes,
--- the ones its text writers can give back, and the bookkeeping of a selection
--- owner.
--- ==============================================================================

local M = {}

-- The text targets a transient payload is offered under, as wl-copy and xclip
-- offer plain text, then the hint Klipper, CopyQ and GPaste read to leave an
-- item out of their history.
local TEXT_TARGETS = { "text/plain;charset=utf-8", "UTF8_STRING", "text/plain", "STRING", "TEXT" }
M.HINT = { name = "x-kde-passwordManagerHint", data = "secret" }

--- The one picture format the history of copies keeps, which every toolkit offers.
M.PICTURE = "image/png"
-- The same text targets as a set: an application that took one took the text.
M.TEXT_NAMES = {}
for _, name in ipairs(TEXT_TARGETS) do M.TEXT_NAMES[name] = true end

-- ICCCM bookkeeping an owner answers itself; it carries no saved payload.
M.BOOKKEEPING = {
	["TARGETS"] = true, ["TIMESTAMP"] = true, ["MULTIPLE"] = true, ["SAVE_TARGETS"] = true,
	["DELETE"] = true, ["INSERT_SELECTION"] = true, ["INSERT_PROPERTY"] = true,
}

-- Targets that carry the text the writer restores. Anything else (text/html,
-- image/png, a file manager's copied files...) is a format the single-type
-- writers cannot offer back alongside the text.
local RESTORED_TEXT = { ["UTF8_STRING"] = true, ["STRING"] = true, ["TEXT"] = true,
	["COMPOUND_TEXT"] = true, ["text/plain"] = true }

--- Whether one advertised target is the restored text or bookkeeping.
--- @param target string One line of the type listing.
--- @return boolean
function M.is_text_equivalent(target)
	if M.BOOKKEEPING[target] or RESTORED_TEXT[target] then return true end
	-- text/plain;charset=utf-8 and its spelling variants name the same text.
	local charset = target:lower():match("^text/plain%s*;%s*charset%s*=%s*\"?([%w%-_]+)\"?$")
	return charset == "utf-8" or charset == "utf8"
end

--- The targets of one transient payload.
--- @param text string Payload.
--- @return table targets Ordered { { name, data } }.
function M.transient(text)
	local targets = {}
	for _, name in ipairs(TEXT_TARGETS) do targets[#targets + 1] = { name = name, data = text } end
	targets[#targets + 1] = { name = M.HINT.name, data = M.HINT.data }
	return targets
end

return M
