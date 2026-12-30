--- _shared/ai/engine/api/access_tokens.lua

--- ==============================================================================
--- MODULE: Remote Access Tokens
--- DESCRIPTION:
--- The access tokens of the providers that exchange the stored key (auth in
--- api_providers.json): one slot per provider and key, one exchange at a time,
--- its waiters told once it settles, and a refused exchange retried only after
--- a pause so a refused key does not reach the token service on every keystroke.
---
--- FEATURES & RATIONALE:
--- 1. One owner on both Lua drivers: the macOS and Linux remote backends each
---    carried the slot, the exchange and its staged answer. Each driver passes
---    what differs: its clock, JSON decoder, HTTP client, timer and logger.
--- 2. A service-account key's assertion is signed one slice per timer tick
---    (token_exchange.drive): the pure-Lua signature takes a few hundred
---    milliseconds, which would otherwise hold the keyboard's event loop.
--- 3. The answer may arrive while the HTTP constructor still runs: it is staged
---    and replayed once the dispatch outcome is known, so a request is never
---    both answered and reported unsent.
--- 4. A constructor that throws leaves the transport state unknown: the slot is
---    marked uncertain and never retried, since no retry could prove the
---    previous request retired.
--- 5. Slots live in memory only and are never logged.
--- ==============================================================================

local TokenExchange = require("ai.engine.api.token_exchange")

local M = {}

-- Seconds before a failed exchange is tried again.
M.RETRY_SECONDS = 60





-- ========================
-- ========================
-- ======= 1/ Owner =======
-- ========================
-- ========================

--- Builds the access-token owner of one driver.
--- @param ports table { now() -> seconds of any steady clock, epoch() -> the Unix time a signed
---   assertion carries, decode(text) -> table, post(url, headers, body, answer) -> dispatched,
---   schedule(fn) -> committed, logger, tag, notify(waiter, ok, reason) }.
--- @return table owner { slot, refresh, token, reset }
function M.new(ports)
	assert(type(ports) == "table", "access tokens need their ports")
	for _, name in ipairs({ "now", "epoch", "decode", "post", "schedule", "notify" }) do
		assert(type(ports[name]) == "function", "access tokens need the port " .. name)
	end
	assert(type(ports.logger) == "table" and type(ports.tag) == "string", "access tokens need their logger")
	local logger, tag = ports.logger, ports.tag
	local slots = {}
	local owner = {}

	--- The slot of a provider and stored key: { token, expires_at, pending,
	--- waiters, failure, retry_at, failure_status, uncertain }.
	--- @param provider_id string
	--- @param key string The stored key.
	--- @return table slot
	function owner.slot(provider_id, key)
		local id = tostring(provider_id) .. "\0" .. tostring(key)
		slots[id] = slots[id] or { waiters = {} }
		return slots[id]
	end

	--- Exchanges a stored key for an access token, once at a time;
	--- on_done(ok, reason) runs when the exchange settles.
	--- @param provider_id string
	--- @param auth table The provider's auth block.
	--- @param key string The stored key.
	--- @param on_done function|nil
	function owner.refresh(provider_id, auth, key, on_done)
		local slot = owner.slot(provider_id, key)
		if type(on_done) == "function" then slot.waiters[#slot.waiters + 1] = on_done end
		if slot.pending then return end
		local function settle(ok, reason)
			slot.pending = false
			local waiters = slot.waiters
			slot.waiters = {}
			for _, waiter in ipairs(waiters) do ports.notify(waiter, ok, reason) end
		end
		local name = tostring(provider_id)
		slot.pending = true
		TokenExchange.drive(TokenExchange.begin(auth, key, ports.epoch()), ports.schedule, function(request, reason)
			if not request then
				slot.failure, slot.retry_at = reason, ports.now() + M.RETRY_SECONDS
				logger.error(tag, "Access token of provider '%s' cannot be asked: %s.", name, reason)
				return settle(false, reason)
			end
			logger.start(tag, "Exchanging the key of provider '%s' for an access token…", name)
			local constructing, received, staged_received, staged = true, false, false, nil
			local function answer(result)
				if received or slot.uncertain then return end
				if constructing then
					if not staged_received then staged_received, staged = true, result end
					return
				end
				received = true
				result = type(result) == "table" and result or {}
				local raw = type(result.body) == "string" and result.body ~= "" and result.body or result.error_body
				local decoded_ok, decoded = pcall(ports.decode, type(raw) == "string" and raw or "")
				local token, why = TokenExchange.read(auth, result.status, decoded_ok and decoded or nil, ports.now(),
					{ key, request.assertion })
				if token then
					slot.token, slot.expires_at, slot.failure, slot.retry_at = token.token, token.expires_at, nil, nil
					slot.failure_status = nil
					logger.success(tag, "Access token of provider '%s' received (valid %d s).", name,
						math.floor(token.expires_at - ports.now()))
					return settle(true, nil)
				end
				slot.failure, slot.retry_at = why, ports.now() + M.RETRY_SECONDS
				-- The exchange's own HTTP status, for the requests it fails.
				local status = tonumber(result.status)
				slot.failure_status = status and status ~= 200 and { status = status, reason = why } or nil
				logger.error(tag, "Access token of provider '%s' refused: %s.", name, why)
				return settle(false, why)
			end
			local called, dispatched = pcall(ports.post, request.url, request.headers, request.body, answer)
			constructing = false
			if not called then
				slot.uncertain, slot.failure = true, "the token exchange transport state is unknown"
				logger.error(tag, "Access token of provider '%s' cannot be asked: transport state is unknown.", name)
				local waiters = slot.waiters
				slot.waiters = {}
				for _, waiter in ipairs(waiters) do
					local notified = pcall(waiter, false, slot.failure)
					if not notified then logger.error(tag, "Access token waiter failed.") end
				end
				return
			end
			if staged_received and (dispatched == true or type(staged) ~= "table" or staged.status ~= 200) then
				return answer(staged)
			end
			if not dispatched then
				received = true
				slot.failure = "the token exchange could not be sent"
				slot.retry_at = ports.now() + M.RETRY_SECONDS
				logger.error(tag, "Access token of provider '%s' cannot be asked: the request was not sent.", name)
				return settle(false, slot.failure)
			end
		end)
	end

	--- The usable access token of a provider and key, starting an exchange when
	--- it is due and no refusal pause holds.
	--- @param provider_id string
	--- @param auth table The provider's auth block.
	--- @param key string The stored key.
	--- @return string|nil token
	--- @return string|nil reason Why no token is usable yet.
	function owner.token(provider_id, auth, key)
		local slot = owner.slot(provider_id, key)
		local now = ports.now()
		local usable, refresh = TokenExchange.state(auth, slot.token and slot or nil, now)
		if refresh and not slot.pending and (slot.retry_at == nil or now >= slot.retry_at) then
			owner.refresh(provider_id, auth, key)
		end
		if usable then return slot.token, nil end
		return nil, slot.failure or "the access token is being fetched: try again in a moment"
	end

	--- Forgets every slot.
	function owner.reset()
		slots = {}
	end

	return owner
end

return M
