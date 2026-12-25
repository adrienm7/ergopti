--- tests/support/core/document_lease_fixture.lua

--- ==============================================================================
--- MODULE: Document Lease Fixture (Linux)
--- DESCRIPTION:
--- A document lease owner over fully controlled native ports, which logs every
--- port call and hands each timer to the case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Lease = require("core.ui.engine.webview.document_lease")

local M = {}

M.PAGE = string.rep("0f", 18)
local PAGE = M.PAGE
local serial = 0

local function token()
	serial = serial + 1
	return "Z+/" .. string.format("%021d", serial)
end

local function new_timer(s, options, at, expire)
	local w = { started = true, settled = false, at = at, expire = expire, listeners = {}, cancellations = 0,
		cancel_answer = true }
	function w:is_settled() return self.settled end
	function w:on_settled(callback) self.listeners[#self.listeners + 1] = callback; return true end
	function w:cancel() self.cancellations = self.cancellations + 1; if self.on_cancel then self.on_cancel() end return self.cancel_answer end
	function w:close_ack()
		self.settled = true
		for _, callback in ipairs(self.listeners) do callback() end
	end
	if options.work then options.work(w) end
	s.works[#s.works + 1] = w
	return w
end

local function controlled_ports(s, record, options)
	return {
		timeout_ms = options.timeout_ms or 5000, uri = "file:///",
		clock = function() record("clock"); return s.now end,
		current = function() record("current"); if s.current_answer ~= nil then return s.current_answer end return s.live end,
		read_document = function() record("read_document"); return s.uri, s.loading end,
		nonce = function() record("nonce"); if s.next_token then return s.next_token end s.last_token = token(); return s.last_token end,
		deadline = function(at, expire) record("deadline"); return new_timer(s, options, at, expire) end,
		read_nonce = function(done) record("read_nonce"); s.reads[#s.reads + 1] = done; return true end,
		challenge = function(generation, value, page)
			record("challenge")
			s.challenges[#s.challenges + 1] = { generation = generation, token = value, page_nonce = page }
			return true
		end,
		confirm = function(generation, value, page)
			record("confirm")
			s.confirmations[#s.confirmations + 1] = { generation, value, page }
			return true
		end,
		on_refused = function(rec, reason) record("on_refused"); s.refusals[#s.refusals + 1] = { record = rec, reason = reason } end,
	}
end

local function add_drivers(s)
	function s.challenge()
		helpers.assert_eq(s.owner.start_load(), true)
		helpers.assert_eq(s.owner.finished_load(), true)
		s.reads[#s.reads](PAGE)
		return s.challenges[#s.challenges]
	end
	function s.confirming()
		local m = s.challenge()
		helpers.assert_eq(s.owner.ack(m), true)
		s.works[#s.works]:close_ack()
		return m
	end
	function s.ready()
		local m = s.confirming()
		local lease = s.owner.admit(m, "ready")
		helpers.assert_eq(type(lease), "table")
		return m, lease
	end
end

--- A lease owner over fully controlled ports.
--- @param options table|nil { timeout_ms, work = function(w) adjusts each timer }
--- @return table state
function M.new(options)
	options = options or {}
	local s = { now = 100, uri = "file:///", loading = false, live = true, log = {}, refusals = {},
		reads = {}, challenges = {}, confirmations = {}, works = {} }
	local function record(name)
		s.log[#s.log + 1] = name
		if s.hook then s.hook(name, #s.log) end
	end
	local ports = controlled_ports(s, record, options)
	s.ports = ports
	s.owner = Lease.new(ports)
	add_drivers(s)
	function s.reason() return s.refusals[#s.refusals] and s.refusals[#s.refusals].reason end
	return s
end

return M
