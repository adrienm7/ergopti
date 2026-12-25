--- _shared/tests/lua/platform/modifier_custody_channel_fixture.lua

--- ==============================================================================
--- MODULE: Modifier Custody Channel Fixture
--- DESCRIPTION:
--- The in-memory output channel the custody channel contracts drive. It keeps the
--- reservation, roster and write epoch rules of the Linux uinput writer, and can
--- refuse a port, run code inside a write or write behind custody's back.
--- ==============================================================================

local TableUtil = require("core.text.engine.table_util")





-- ==========================
-- ==========================
-- ======= 1/ Channel =======
-- ==========================
-- ==========================

--- Adds the output observer and the retirement acknowledgement, with the
--- writer port that captures them.
--- @param channel table Channel under construction.
local function add_observers(channel)
	local writer = channel.writer
	channel.observations, channel.retired = {}, false
	function channel.observer(capability, cursor, expected)
		channel.observations[#channel.observations + 1] = { cursor, expected }
		if channel.on_observe then channel.on_observe() end
		if channel.refuse.observer then return channel.refuse.observer() end
		return capability == channel.capability and cursor == channel.epoch
			and TableUtil.deep_equal(expected, TableUtil.sorted_keys(channel.down))
	end
	function channel.retirement(capability)
		if channel.on_observe then channel.on_observe() end
		if channel.refuse.retirement then return channel.refuse.retirement() end
		return capability == channel.capability and channel.retired
	end
	function writer.capture_output_observer(capability, getter)
		channel.captured = { capability, getter }
		return channel.observer, channel.retirement
	end
end

--- Builds one channel. `refuse[name]` makes a port refuse, `during` runs once
--- inside the next write, `foreign(code)` writes behind custody's back.
--- @return table channel { writer, capability, log, refuse, during, foreign }
local function new_channel()
	local channel = { capability = {}, log = {}, refuse = {}, epoch = 0, down = {} }
	local writer, token = {}, nil
	channel.writer = writer
	local function note(...) channel.log[#channel.log + 1] = { ... } end
	local function write(code, value)
		note("write", code, value)
		channel.epoch = channel.epoch + 1
		local during = channel.during
		channel.during = nil
		if during then during() end
		if channel.refuse.write and channel.refuse.write(code, value) then return false end
		if value == 1 then channel.down[code] = true elseif value == 0 then channel.down[code] = nil end
		return true
	end
	function channel.foreign(code) channel.down[code], channel.epoch = true, channel.epoch + 1 end
	function writer.output_view(capability)
		if capability ~= channel.capability or channel.refuse.output_view then return nil end
		return { write_epoch = channel.epoch, down = TableUtil.sorted_keys(channel.down) }
	end
	function writer.acquire_transaction(capability)
		if capability ~= channel.capability or token or channel.refuse.acquire then return nil end
		token = {}
		channel.token = token
		return token
	end
	function writer.transaction_current(candidate) return token ~= nil and candidate == token and not channel.refuse.current end
	function writer.transaction_view(candidate)
		if token == nil or candidate ~= token or channel.refuse.transaction_view then return nil end
		return { write_epoch = channel.epoch, down = TableUtil.sorted_keys(channel.down) }
	end
	function writer.transaction_emit(candidate, code, value)
		return token ~= nil and candidate == token and write(code, value)
	end
	function writer.dispatch_transaction(candidate, callback, code, value)
		return token ~= nil and candidate == token and callback(code, value) == true and write(code, value)
	end
	function writer.commit_transaction(candidate, expected)
		if token == nil or candidate ~= token or channel.refuse.commit
			or not TableUtil.deep_equal(expected, TableUtil.sorted_keys(channel.down)) then return false end
		token = nil
		return true
	end
	function writer.retire_transaction(candidate)
		note("retire", candidate)
		return channel.refuse.retire or true
	end
	function writer.close_owned(capability)
		note("close", capability)
		return channel.refuse.close or true
	end
	function writer.capture_output() end
	add_observers(channel)
	return channel
end





-- ===========================================
-- ===========================================
-- ======= 2/ Custody Over the Channel =======
-- ===========================================
-- ===========================================

--- Opens custody over a fresh channel.
--- @param ... any The captured observers custody is given.
--- @return table broker
--- @return table channel
local function open(...)
	local channel = new_channel()
	local Custody = require("platform.input.modifier_custody")
	return assert(Custody.new(channel.writer, channel.capability, ...)), channel
end

--- Accepts every forwarded edge; the channel does the write.
--- @return boolean
local function accept() return true end

--- The writes of a channel as { code, value } rows.
--- @param channel table
--- @return table
local function writes(channel)
	local rows = {}
	for _, row in ipairs(channel.log) do
		if row[1] == "write" then rows[#rows + 1] = { row[2], row[3] } end
	end
	return rows
end

--- The Linux evdev codes of the two modifiers and of the plain key the contracts use.
return { SHIFT = 42, ALT = 56, KEY = 30, new_channel = new_channel, open = open, accept = accept, writes = writes }
