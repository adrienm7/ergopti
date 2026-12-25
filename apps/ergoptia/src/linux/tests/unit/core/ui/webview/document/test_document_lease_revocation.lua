--- tests/unit/core/ui/webview/document/test_document_lease_revocation.lua

--- ==============================================================================
--- MODULE: Native Document Lease Revocation (Linux)
--- DESCRIPTION:
--- A revocation at each single native call of a whole admission.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.document_lease_fixture")

local PAGE = Fixture.PAGE
local fixture = Fixture.new

--- Walks a whole admission; answers what still got through.
local function walk(s)
	local owner = s.owner
	local out = {}
	owner.start_load()
	owner.finished_load()
	if s.reads[1] then s.reads[1](PAGE) end
	local m = s.challenges[1]
	if m then
		owner.ack(m)
		s.works[1]:close_ack()
		out.lease = owner.admit(m, "ready")
	end
	return out
end
local reference = fixture()
helpers.assert_eq(type(walk(reference).lease), "table")
local calls = #reference.log
-- The deadline ends with the admission, at the last clock read.
local last_clock = 0
for index, name in ipairs(reference.log) do if name == "clock" then last_clock = index end end

local revocations = {
	close = function(s) s.owner.close() end,
	not_current = function(s) s.current_answer = false end,
	other_document = function(s) s.uri = "file:///other" end,
	still_loading = function(s) s.loading = true end,
	expired = function(s) s.now = 5100 end,
}

helpers.describe("document lease revocation at any native call", function()
	for name, revoke in pairs(revocations) do
		helpers.it("admits nothing after " .. name .. " at any call", function()
			-- The first clock read is the start the deadline counts from.
			for at = name == "expired" and 2 or 1, calls do
				local s = fixture()
				local closed_at
				s.hook = function(_, n)
					if n == at then closed_at = n; revoke(s) end
				end
				local out = walk(s)
				-- A change of a native fact may come after the last read of it; the
				-- admitted document then still has to report it.
				if name == "close" or (name == "expired" and at <= last_clock) then
					helpers.assert_nil(out.lease, name .. " at call " .. at .. " (" .. reference.log[at] .. ")")
				end
				if name == "close" then
					local later = {}
					for index = closed_at + 1, #s.log do later[#later + 1] = s.log[index] end
					helpers.assert_eq(later, {}, "no native call after close at " .. at .. " (" .. reference.log[at] .. ")")
				end
				if name ~= "close" and name ~= "expired" and out.lease then
					helpers.assert_eq(s.owner.current(out.lease), false, name .. " is still seen")
				end
			end
		end)
	end
end)

helpers.describe("document lease replacement and refusing answers", function()
	helpers.it("admits no replaced document, whatever call replaces it", function()
		for at = 1, calls do
			local s = fixture()
			local first, newest
			s.hook = function(_, n)
				if n == at then
					first = s.challenges[1]
					s.hook = nil
					s.owner.start_load()
					newest = s.last_token
				end
			end
			walk(s)
			local current = s.owner.capture()
			if first then
				helpers.assert_nil(s.owner.admit(first, "ready"), "replaced at call " .. at)
			end
			helpers.assert_true(current == nil or current.token == newest, "only the newest load, at call " .. at)
		end
	end)

	helpers.it("asks nothing more once a native answer refuses", function()
		for at = 1, calls do
			if reference.log[at] == "current" then
				local s = fixture()
				s.hook = function(_, n)
					if n == at then s.current_answer = false else s.current_answer = nil end
				end
				local out = walk(s)
				helpers.assert_nil(out.lease, "one refusal at call " .. at)
			elseif reference.log[at] == "read_document" then
				local s = fixture()
				s.hook = function(_, n) s.uri = n == at and "file:///x" or "file:///" end
				local out = walk(s)
				helpers.assert_nil(out.lease, "one foreign read at call " .. at)
				helpers.assert_true(s.log[at + 1] ~= "current", "no second question after a foreign read")
			elseif reference.log[at] == "clock" then
				local s = fixture()
				s.hook = function(_, n) s.now = n == at and "never" or 100 end
				local out = walk(s)
				helpers.assert_nil(out.lease, "one unreadable clock at call " .. at)
			end
		end
	end)

	helpers.it("lets an expired clock stop the next question", function()
		local s = fixture()
		local m = s.challenge()
		s.now = 5100
		local before = #s.log
		helpers.assert_eq(s.owner.ack(m), false)
		for index = before + 1, #s.log do
			helpers.assert_true(s.log[index] ~= "current" and s.log[index] ~= "read_document", s.log[index])
		end
	end)
end)
