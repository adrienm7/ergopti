--- clipboard/adapters/own_use.lua

--- ==============================================================================
--- MODULE: Ergopti's Own Clipboard Use (Linux)
--- DESCRIPTION:
--- Remembers what the driver itself last put on the clipboard, so the history of
--- copies never takes it for something the user copied: a pasted hotstring, a
--- selection it read, a copy picked in the history, the user's own clipboard it
--- gives back.
---
--- FEATURES & RATIONALE:
--- 1. A digest, not a flag: the change is announced later than the write, and
---    another application may have copied in between. What is compared is what
---    the clipboard holds then.
--- 2. What was put there is only kept as its digest, so no private text stays in
---    memory for this.
--- 3. A Ctrl+C the driver sends itself is answered by the application, in its
---    own time: what comes during a short moment after it is not the user's.
--- ==============================================================================

local M = {}

local Monotonic = require("core.logger.engine.monotonic")

--- What the clipboard holds, for the history: text Ergopti wrote, or the user's
--- clipboard given back.
M.KIND = { WRITTEN = "written", RESTORED = "restored" }

-- Whether a history compares anything: without one, a paste pays nothing here.
local _followed = false
-- What was put there last: { kind, digest }, and the digest of what was put
-- there to stay, which a later paste gives back.
local _last, _staying = nil, nil
-- Moves at each use, so a reader knows that one happened while it was reading.
local _generation = 0
local _probed_until_ms = 0

--- What tells one content from another, without keeping it.
--- @param content string
--- @return string
function M.digest(content)
	-- Without the system's library the bytes themselves are compared: nothing is
	-- then written to the disk either (history_cipher.lua).
	return require("core.network.engine.openssl_digest").sha256(content) or content
end

local function put(kind, content)
	if not _followed then return end
	_last = { kind = kind, digest = M.digest(content) }
	_generation = _generation + 1
end

--- A history starts or stops comparing what the clipboard holds.
--- @param followed boolean
function M.follow(followed)
	_last, _staying, _probed_until_ms = nil, nil, 0
	_followed = followed
end

--- The driver writes this on the clipboard, for the user: it stays there.
--- @param content string A text or the bytes of a picture.
function M.wrote(content)
	put(M.KIND.WRITTEN, content)
	_staying = _last and _last.digest
end

--- The driver borrows the clipboard for this, and gives it back after.
--- @param content string
function M.borrowed(content) put(M.KIND.WRITTEN, content) end

--- The driver puts back what was there. That may be a text it wrote itself.
--- @param content string
function M.gave_back(content)
	put(M.KIND.RESTORED, content)
	if _last and _last.digest == _staying then _last.kind = M.KIND.WRITTEN end
end

--- The driver has just asked the application to copy, for itself.
--- @param answer_ms number How long the application may take to answer.
function M.probed(answer_ms)
	if not _followed then return end
	_generation = _generation + 1
	_probed_until_ms = Monotonic.now_ms() + answer_ms
end

--- Whether what the application copies now answers the driver.
--- @return boolean
function M.is_probing()
	return Monotonic.now_ms() < _probed_until_ms
end

--- How many times the driver used the clipboard.
--- @return integer
function M.generation() return _generation end

--- Whose a content is.
--- @param digest string Of M.digest.
--- @return string|nil kind One of M.KIND, or nil for another application's.
function M.kind_of(digest)
	return _last and _last.digest == digest and _last.kind or nil
end

--- Another application copied: the same text copied again later is the user's.
function M.replaced() _last, _staying = nil, nil end

--- Forgets everything (test seam).
function M._reset_for_tests()
	M.follow(false)
	_generation = 0
end

return M
