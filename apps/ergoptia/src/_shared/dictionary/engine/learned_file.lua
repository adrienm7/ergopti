--- _shared/dictionary/engine/learned_file.lua

--- ==============================================================================
--- MODULE: File of the Learned Words (Shared)
--- DESCRIPTION:
--- Keeps the text of learned.lua on this computer, sealed: macOS and Linux run this
--- file, Windows seals its own with the data protection of the user's account
--- (dictionary/engine/learned_words.ahk).
---
--- FEATURES & RATIONALE:
--- 1. What a person types is never written in clear. The key is random, made at the
---    first words written, and lives in the key store of the system (the Keychain, the
---    Secret Service); where there is none, nothing is written and the words last until
---    the program stops.
--- 2. The envelope is the one of the metrics vault (vault_codec.lua): encrypted, then
---    signed, so a file changed by hand is refused instead of read as something else.
--- 3. A file that cannot be read stays as it is: the key may come back.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local Envelope = require("metrics.engine.privacy.vault_data").envelope
local Logger = require("core.logger.engine.shim")

local LOG = "dictionary.learned_file"

--- What reading the file gives.
M.ABSENT = "absent"
M.READ = "read"
M.UNREADABLE = "unreadable"

--- Why no key came, in the words of the key store of the system.
--- @param reason any What the store answered: « locked », « none » where there is no store…
--- @return string
function M.refusal(reason)
	return "the key store of the system answered: " .. tostring(reason or "no key")
end

local File = {}
File.__index = File

--- @param ports table { read() -> text|nil when absent|false, reason; write(text) -> boolean; remove() -> boolean;
---   key = { get(callback(raw key|nil when none|false, reason)), put(raw key, callback(ok, reason)) };
---   random(count) -> bytes|nil; digest(bytes) -> 32 raw bytes;
---   encrypt(key hex, iv hex, text) -> base64|nil; decrypt(key hex, iv hex, base64) -> text|nil }
--- @return table file { load, save, remove }
function M.new(ports)
	for _, name in ipairs({ "read", "write", "remove", "random", "digest", "encrypt", "decrypt" }) do
		if type(ports[name]) ~= "function" then error("the learned words need the port " .. name, 2) end
	end
	if type(ports.key) ~= "table" then error("the learned words need the key store", 2) end
	return setmetatable({ ports = ports, key = nil, waiting = nil }, File)
end

--- Opens a sealed text with the key held.
--- @param sealed string
--- @return string|nil text, string|nil reason
function File:open(sealed)
	local ports, key = self.ports, self.key
	local fields, reason = Codec.unwrap(sealed, function(id)
		return id == Codec.key_id(key, ports.digest) and Codec.mac_key(key, ports.digest) or nil
	end, ports.digest)
	if not fields then return nil, reason end
	local text = ports.decrypt(Codec.to_hex(key), fields.iv_hex, fields.ciphertext_b64)
	if type(text) ~= "string" then return nil, "not decrypted" end
	return text
end

--- Reads the words kept.
--- @param on_done function Receives (M.ABSENT) or (M.READ, text) or (M.UNREADABLE, reason).
function File:load(on_done)
	local sealed, failure = self.ports.read()
	if sealed == nil then return on_done(M.ABSENT) end
	if type(sealed) ~= "string" then return on_done(M.UNREADABLE, tostring(failure)) end
	self.ports.key.get(function(key, reason)
		if not key then return on_done(M.UNREADABLE, key == nil and "its key is gone" or tostring(reason)) end
		self.key = key
		local text, refusal = self:open(sealed)
		if not text then return on_done(M.UNREADABLE, refusal) end
		on_done(M.READ, text)
	end)
end

--- Seals a text with the key held and writes it.
--- @param text string
--- @return boolean written, string|nil reason
function File:write(text)
	local ports, key = self.ports, self.key
	local iv = ports.random(Envelope.iv_bytes)
	if not iv then return false, "no random source" end
	local iv_hex = Codec.to_hex(iv)
	local payload = ports.encrypt(Codec.to_hex(key), iv_hex, text)
	if type(payload) ~= "string" then return false, "not encrypted" end
	local sealed = Codec.wrap(Codec.key_id(key, ports.digest), iv_hex, payload, Codec.mac_key(key, ports.digest), ports.digest)
	if ports.write(sealed) ~= true then return false, "not written" end
	return true
end

--- Makes the key of this computer, unless the store holds one.
--- @param on_done function Receives (ok, reason).
function File:provision(on_done)
	local store = self.ports.key
	store.get(function(held, reason)
		if held == false then return on_done(false, reason) end
		if held then
			self.key = held
			return on_done(true)
		end
		local fresh = self.ports.random(Codec.KEY_BYTES)
		if not fresh then return on_done(false, "no random source") end
		store.put(fresh, function(ok, refusal)
			if ok then
				self.key = fresh
				Logger.info(LOG, "The key of the learned words was put in the system's key store.")
			end
			on_done(ok == true, refusal)
		end)
	end)
end

--- Writes the words, over those kept.
--- @param text string
--- @param on_done function Receives (ok, reason): before this returns when the key is held. A text
---   another one replaced meanwhile is not answered.
function File:save(text, on_done)
	if self.key then return on_done(self:write(text)) end
	local asked = self.waiting ~= nil
	-- A second text while the key store answers takes the place of the first.
	self.waiting = { text = text, on_done = on_done }
	if asked then return end
	self:provision(function(ok, reason)
		local latest = self.waiting
		self.waiting = nil
		if not latest then return end
		if not ok then return latest.on_done(false, reason) end
		latest.on_done(self:write(latest.text))
	end)
end

--- Deletes the words kept, and forgets the text that waits for the key store.
--- @return boolean removed
function File:remove()
	self.waiting = nil
	return self.ports.remove() == true
end

return M
