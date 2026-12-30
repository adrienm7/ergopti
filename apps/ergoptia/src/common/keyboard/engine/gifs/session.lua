--- keyboard/engine/gifs/session.lua

--- ==============================================================================
--- MODULE: GIF Search Session
--- DESCRIPTION:
--- The page contract of the search of GIFs and memes (common/ui/gif_search) for macOS
--- and Linux: the search turned on or off, the site chosen, the user's own key of a
--- site, a search, and a picture taken to the clipboard. Windows keeps the same
--- contract (keyboard/engine/gifs/window.ahk) over the same vectors
--- (common/tests/corpus/keyboard/gif_session_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. Off until the user turns it on: nothing goes on the network before.
--- 2. A key stays in the key store of the system. The page may give one and never gets
---    one back; the file of the choices holds a reference only.
--- 3. The page reads the answers of the sites: this module forwards them with their HTTP
---    status, so the three systems share one reader. Imgflip is never told the words.
--- 4. Neither the words searched, nor a key, nor an address is ever logged.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Utils = require("core.text.engine.utils_core")

local LOG = "keyboard.gifs"

M.APP_ID = "gif_search"
M.BRIDGE_NAME = "gif_search_bridge"
M.RECEIVE = "receiveGifSearch"
M.NAME = "GIF search"

local PORTS = { "load", "save", "seal", "open", "erase", "fetch", "copy", "visit", "language", "push" }
local _sequence = 0

local Session = {}
Session.__index = Session





-- ===================================
-- ===================================
-- ======= 1/ Pictures ===============
-- ===================================
-- ===================================

--- Whether a page names one whole address of the scheme.
--- @param address any
--- @param scheme string
--- @return boolean
local function is_whole_address(address, scheme)
	return type(address) == "string" and address:sub(1, #scheme) == scheme and address:match("^%S+$", #scheme + 1) ~= nil
end

--- What a picture is, by its first bytes: a site may answer with a page instead.
--- @param bytes string
--- @param catalog table gif_sites.json.
--- @return string|nil kind "gif", "webp", "png" or "jpeg".
function M.kind_of(bytes, catalog)
	local start = bytes:sub(1, catalog.picture_start_bytes):gsub(".", function(byte)
		return string.format("%02x", byte:byte())
	end)
	for _, picture in ipairs(catalog.pictures) do
		for _, known in ipairs(picture.starts) do
			if start:find(known) then return picture.kind end
		end
	end
	return nil
end





-- ===================================
-- ===================================
-- ======= 2/ Choices ================
-- ===================================
-- ===================================

--- What the user chose, over the defaults of the catalog.
--- @param kept any What the file holds, nil when there is none.
--- @param catalog table gif_sites.json.
local function choices_of(kept, catalog)
	kept = type(kept) == "table" and kept or {}
	local choices = { on = catalog.defaults.on, safe = catalog.defaults.safe, site = "", keys = {} }
	if type(kept.on) == "boolean" then choices.on = kept.on end
	if type(kept.safe) == "boolean" then choices.safe = kept.safe end
	if type(kept.site) == "string" then choices.site = kept.site end
	for name, reference in pairs(type(kept.keys) == "table" and kept.keys or {}) do
		if type(name) == "string" and type(reference) == "string" then choices.keys[name] = reference end
	end
	return choices
end

--- @param ports table {
---   catalog = gif_sites.json,
---   load = function() -> table|nil, what the file of the choices holds,
---   save = function(choices) -> boolean,
---   seal = function(name, key, done(reference|nil)) keeps a key in the system's store,
---   open = function(reference, done(key|nil)), erase = function(reference),
---   fetch = function(purpose, address, done(status, body)): a "search" or a "picture" of the
---   catalog's limits, a new one in place of the last of its kind; status 0 for no answer,
---   copy = function(bytes, kind) -> boolean, puts a picture on the clipboard,
---   visit = function(address) opens a page of a site in the browser,
---   language = function() -> string, push = function(state) hands the page a state later }
--- @return table session { handle(payload) -> reply|nil, close, close() }
function M.new(ports)
	for _, name in ipairs(PORTS) do
		if type(ports[name]) ~= "function" then error("the GIF search needs the port " .. name, 2) end
	end
	_sequence = _sequence + 1
	local session = setmetatable({ ports = ports, token = M.APP_ID .. "-" .. _sequence, closed = false, opened = {} }, Session)
	session.choices = choices_of(ports.load(), ports.catalog)
	return session
end

--- The site of an id, or nil.
function Session:site(id)
	for _, site in ipairs(self.ports.catalog.sites) do
		if site.id == id then return site end
	end
	return nil
end

--- Whether a site may be asked: it needs no key, or the user gave one.
function Session:is_ready(site)
	return site.key == nil or self.choices.keys[site.key] ~= nil
end

--- The state the page draws.
--- @param notice string|nil What just happened, by its id.
--- @return table
function Session:state(notice)
	local sites, chosen = {}, self:site(self.choices.site)
	for index, site in ipairs(self.ports.catalog.sites) do
		sites[index] = { id = site.id, name = site.name, kind = site.kind, credit = site.credit,
			hint = site.hint, needs_key = site.key ~= nil, ready = self:is_ready(site), rated = site.rating.safe ~= "" }
		-- Without a choice, the first site that answers without a key.
		if chosen == nil and site.key == nil then chosen = site end
	end
	return { session = self.token, on = self.choices.on, safe = self.choices.safe, site = chosen.id, sites = sites,
		notice = notice }
end

--- Keeps the choices, and tells the page what became of them.
--- @param notice string|nil
--- @return table state
function Session:keep(notice)
	if self.ports.save(self.choices) then return self:state(notice) end
	Logger.warn(LOG, "The choices of the GIF search could not be written: they last until the window closes.")
	return self:state("not_kept")
end

--- Hands the page something later, unless its window closed meanwhile.
function Session:tell(state)
	if not self.closed then self.ports.push(state) end
end





-- ===================================
-- ===================================
-- ======= 3/ Requests ===============
-- ===================================
-- ===================================

--- Gives a site the key of the user, or takes it away.
--- @param site table
--- @param key string "" to take it away.
function Session:give_key(site, key)
	local keys, name = self.choices.keys, site.key
	self.opened[name] = nil
	if key == "" then
		local reference = keys[name]
		keys[name] = nil
		if reference then self.ports.erase(reference) end
		return self:tell(self:keep("key_removed"))
	end
	self.ports.seal(name, key, function(reference)
		if type(reference) ~= "string" then return self:tell(self:state("key_refused")) end
		-- The store may name the new key anew: the former one would stay there for nothing.
		if keys[name] and keys[name] ~= reference then self.ports.erase(keys[name]) end
		keys[name], self.opened[name] = reference, key
		self:tell(self:keep("key_kept"))
	end)
end

--- The key of a site, read once from the system's store.
--- @param site table
--- @param done function done(key|nil), "" for a site that needs none.
function Session:key_of(site, done)
	if site.key == nil then return done("") end
	if self.opened[site.key] then return done(self.opened[site.key]) end
	self.ports.open(self.choices.keys[site.key], function(key)
		if type(key) == "string" and key ~= "" then self.opened[site.key] = key else key = nil end
		done(key)
	end)
end

--- The address of a search, or of what is liked now when nothing is asked.
--- @param site table
--- @param key string
--- @param words string
--- @return string
function Session:address(site, key, words)
	local values = { key = key, words = words, language = self.ports.language(),
		rating = self.choices.safe and site.rating.safe or site.rating.open }
	return ((words == "" and site.liked or site.search):gsub("{(%l+)}", function(name)
		return Utils.percent_encode(values[name])
	end))
end

--- Asks for something of the network, within the size the catalog allows.
--- @param purpose string "search" or "picture".
--- @param address string
--- @param done function done(status, body), "" for anything but a whole answer.
function Session:fetch(purpose, address, done)
	self.ports.fetch(purpose, address, function(status, body)
		if self.closed then return end
		local whole = status == self.ports.catalog.answered and type(body) == "string" and #body <= self.ports.catalog.limits.bytes[purpose]
		done(status, whole and body or "")
	end)
end

--- Asks a site, and forwards its answer.
--- @param site table
--- @param words string
--- @param number number The page's number for this search.
function Session:search(site, words, number)
	self:key_of(site, function(key)
		if self.closed then return end
		if key == nil then
			return self:tell({ session = self.token, answer = { number = number, status = 0, body = "", key_lost = true } })
		end
		self:fetch("search", self:address(site, key, words), function(status, body)
			if status ~= self.ports.catalog.answered then Logger.info(LOG, "%s answered a search with HTTP %d.", site.name, status) end
			self:tell({ session = self.token, answer = { number = number, status = status, body = body } })
		end)
	end)
end

--- Brings a picture to the clipboard.
--- @param address string
--- @param number number The page's number for this picture.
function Session:take(address, number)
	self:fetch("picture", address, function(status, body)
		local kind = M.kind_of(body, self.ports.catalog)
		local copied = kind ~= nil and self.ports.copy(body, kind)
		if not copied then Logger.warn(LOG, "A picture did not reach the clipboard (HTTP %d, %s).", status, kind or "no picture") end
		self:tell({ session = self.token, taken = { number = number, ok = copied } })
	end)
end





-- ===================================
-- ===================================
-- ======= 4/ Messages ===============
-- ===================================
-- ===================================

--- What each message does: it answers the page's next state, or nothing.
local ACTIONS = {
	turn = function(self, message)
		if type(message.on) ~= "boolean" then return nil end
		self.choices.on = message.on
		return self:keep()
	end,
	safe = function(self, message)
		if type(message.on) ~= "boolean" then return nil end
		self.choices.safe = message.on
		return self:keep()
	end,
	site = function(self, _, site)
		if not site then return nil end
		self.choices.site = site.id
		return self:keep()
	end,
	key = function(self, message, site)
		if site and site.key and type(message.key) == "string" then self:give_key(site, Utils.trim(message.key)) end
	end,
	search = function(self, message, site)
		if self.choices.on and site and self:is_ready(site) and type(message.words) == "string" then
			self:search(site, message.words, message.number)
		end
	end,
	take = function(self, message)
		if self.choices.on and is_whole_address(message.address, self.ports.catalog.picture_scheme) then
			self:take(message.address, message.number)
		end
	end,
	visit = function(self, message, site)
		local address = site and site[message.page == "key" and "key_page" or "home"]
		if address then self.ports.visit(address) end
	end,
}

--- Handles one page message.
--- @param payload any "ready", or { action, session, ... }.
--- @return table|nil reply The page's next state.
--- @return boolean close Whether the window closes.
function Session:handle(payload)
	if self.closed then return nil, false end
	if payload == "ready" then return self:state(), false end
	if type(payload) ~= "table" then return nil, false end
	-- A page that never received its token may still close.
	if payload.action == "cancel" and (payload.session == self.token or payload.session == "") then return nil, true end
	local run = payload.session == self.token and ACTIONS[payload.action]
	if not run then return nil, false end
	return run(self, payload, self:site(payload.site)), false
end

--- Ends the session: a late answer is ignored, and the keys read are dropped.
function Session:close()
	self.closed, self.opened = true, {}
end

return M
