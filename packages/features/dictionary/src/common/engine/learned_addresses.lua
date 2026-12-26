--- _shared/dictionary/engine/learned_addresses.lua

--- ==============================================================================
--- MODULE: Learned Addresses (Shared)
--- DESCRIPTION:
--- The e-mail addresses the user types: remembered whole, the last one first, in
--- the list `addresses` of what learned.lua keeps. Written in the same small Lua,
--- and turned into AutoHotkey and Java by the same codegen-learned.cjs. Nothing is
--- predicted nor corrected inside a word with « @ »: only these are offered.
--- ==============================================================================

local Host = require("dictionary.engine.learned_host")

local M = {}

local DIGITS = "0123456789"
local NOT_IN_ADDRESSES = " \t\r\n,;:<>()\""
local SHORTEST_ENDING = 2

--- The letters of charset.txt, as each language holds them.
--- @class Letters

--- Whether a text is a whole e-mail address.
--- @param text string
--- @return boolean
function M.is_address(text)
	local at = Host.find(text, "@")
	if at < 2 or Host.has_any(text, NOT_IN_ADDRESSES) then return false end
	local parts = Host.split(Host.rest(text, at), ".")
	if #parts < 2 or Host.find(Host.rest(text, at), "@") > 0 then return false end
	for _, part in ipairs(parts) do
		if part == "" then return false end
	end
	local ending = Host.item(parts, #parts)
	return Host.length(ending) >= SHORTEST_ENDING and not Host.has_any(ending, DIGITS)
end

--- Forgets an address.
--- @param addresses list<string>
--- @param address string
function M.forget(addresses, address)
	for at = 1, #addresses do
		if Host.item(addresses, at) == address then
			Host.remove_at(addresses, at)
			return
		end
	end
end

--- Remembers an address, the last one typed first.
--- @param addresses list<string>
--- @param most integer
--- @param address string
function M.learn(addresses, most, address)
	if not M.is_address(address) then return end
	M.forget(addresses, address)
	Host.insert(addresses, 1, address)
	while #addresses > most do Host.remove_at(addresses, #addresses) end
end

--- The addresses that what is typed begins: the known ones, then what is before
--- the « @ » with the domains of the known ones and the common ones.
--- @param addresses list<string>
--- @param letters Letters
--- @param typed string
--- @param domains list<string>
--- @param most integer
--- @return list<string>
function M.starting(addresses, letters, typed, domains, most)
	local offered = {} --- @type list<string>
	local start = Host.lower(letters, typed)
	for _, address in ipairs(addresses) do
		if #offered >= most then return offered end
		if Host.starts(Host.lower(letters, address), start) and Host.length(address) > Host.length(typed) then
			Host.add(offered, address)
		end
	end
	local at = Host.find(typed, "@")
	if at < 2 then return offered end
	local candidates = {} --- @type list<string>
	for _, address in ipairs(addresses) do
		Host.add_new(candidates, Host.rest(address, Host.find(address, "@")))
	end
	for _, domain in ipairs(domains) do Host.add_new(candidates, domain) end
	-- The capital a sentence gave the first letter is not meant; another one is.
	local own = Host.first(typed, at)
	if Host.rest(own, 1) == Host.lower(letters, Host.rest(own, 1)) then own = Host.lower(letters, own) end
	local begun = Host.rest(start, at)
	for _, domain in ipairs(candidates) do
		if #offered >= most then return offered end
		if Host.starts(domain, begun) and domain ~= begun then Host.add_new(offered, own .. domain) end
	end
	return offered
end

return M
