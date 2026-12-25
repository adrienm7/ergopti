--- tests/unit/core/ui/webview/document/test_document_lease_guards.lua

--- ==============================================================================
--- MODULE: Native Document Lease Guards (Linux)
--- DESCRIPTION:
--- A raised value is never an answer, a closed owner asks nothing more, and a
--- cancelled timer is neither confirmed early nor cancelled twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Lease = require("core.ui.engine.webview.document_lease")
local Fixture = require("tests.support.core.document_lease_fixture")

local PAGE = Fixture.PAGE
local fixture = Fixture.new

--- An owner whose one port is replaced before construction.
local function with_port(port, replacement)
	local s = fixture()
	s.ports[port] = replacement(s)
	s.owner = Lease.new(s.ports)
	return s
end

local function raising(value) return function() return function() error(value, 0) end end end

helpers.describe("document lease raised values", function()
	helpers.it("never takes a raised value for an allocation answer", function()
		local cases = {
			{ "clock", 100, "clock" },
			{ "nonce", string.rep("R", 24), "entropy" },
			{ "deadline", { started = true, is_settled = function() return true end,
				cancel = function() return true end, on_settled = function() return true end }, "timer" },
		}
		for _, case in ipairs(cases) do
			local s = with_port(case[1], raising(case[2]))
			helpers.assert_eq(s.owner.start_load(), false, case[1])
			helpers.assert_eq(s.reason(), case[3], case[1])
			helpers.assert_eq(s.owner.is_settled(), true, case[1])
		end
		local s = fixture({ work = function(w) w.on_settled = function() error(true, 0) end end })
		helpers.assert_eq(s.owner.start_load(), false)
		helpers.assert_eq(s.reason(), "timer")
	end)

	helpers.it("never takes a raised true for a page answer", function()
		for _, case in ipairs({ { "read_nonce", "nonce_read" }, { "challenge", "challenge" } }) do
			local s = with_port(case[1], raising(true))
			s.owner.start_load()
			helpers.assert_eq(s.owner.finished_load(), case[1] == "challenge", case[1])
			if s.reads[1] then s.reads[1](PAGE) end
			helpers.assert_eq(s.reason(), case[2])
		end
		local s = with_port("current", raising(true))
		s.owner.start_load()
		helpers.assert_eq(s.owner.finished_load(), false)
		helpers.assert_eq(#s.reads, 0)
		local t = with_port("confirm", raising(true))
		local m = t.challenge()
		t.owner.ack(m)
		t.works[1]:close_ack()
		helpers.assert_eq(t.reason(), "confirmation")
	end)

	helpers.it("never takes a single raised true for the current document", function()
		for _, at in ipairs({ 1, 2 }) do
			local s = fixture()
			s.owner.start_load()
			local asked = 0
			s.hook = function(name)
				if name ~= "current" then return end
				asked = asked + 1
				if asked == at then error(true, 0) end
			end
			helpers.assert_eq(s.owner.finished_load(), false, "current check " .. at)
			helpers.assert_eq(#s.reads, 0)
		end
	end)

	helpers.it("never takes a raised true for a timer's answer", function()
		local s = fixture({ work = function(w) w.on_cancel = function() w.settled = true; error(true, 0) end end })
		local m = s.challenge()
		s.owner.ack(m)
		helpers.assert_eq(#s.confirmations, 0, "a raised cancellation")
		local t = fixture({ work = function(w) w.is_settled = function() error(true, 0) end end })
		m = t.challenge()
		t.owner.ack(m)
		t.works[1].listeners[1]()
		helpers.assert_eq(#t.confirmations, 0, "a raised state")
	end)
end)

helpers.describe("document lease timer custody", function()
	helpers.it("waits for the close listener after a refused cancellation", function()
		for _, answer in ipairs({ false, 1 }) do
			local s = fixture({ work = function(w) w.cancel_answer = answer; w.settled = true end })
			local m = s.challenge()
			helpers.assert_eq(s.owner.ack(m), true)
			helpers.assert_eq(#s.confirmations, 0)
		end
	end)

	helpers.it("cancels an acknowledged timer once when the load is replaced", function()
		local s = fixture()
		local m = s.challenge()
		s.owner.ack(m)
		s.owner.start_load()
		helpers.assert_eq(s.works[1].cancellations, 1)
	end)

	helpers.it("takes no debt from a timer it cannot cancel or watch", function()
		for _, field in ipairs({ "cancel", "is_settled", "on_settled" }) do
			local s = fixture({ work = function(w) w[field] = false end })
			helpers.assert_eq(s.owner.start_load(), false)
			helpers.assert_eq(s.owner.is_settled(), true, field)
		end
		for _, handle in ipairs({ 5, "handle", false }) do
			local s = with_port("deadline", function() return function() return handle end end)
			helpers.assert_eq(s.owner.start_load(), false)
			helpers.assert_eq(s.reason(), "timer")
			helpers.assert_eq(s.owner.close(), true)
		end
	end)

	helpers.it("does not notify while another timer is still open", function()
		local s = fixture({ work = function(w) w.cancel_answer = false end })
		s.challenge()
		s.owner.start_load()
		local calls = 0
		s.owner.on_settled(function() calls = calls + 1 end)
		s.owner.close()
		s.works[1]:close_ack()
		helpers.assert_eq(calls, 0)
		s.works[2]:close_ack()
		helpers.assert_eq(calls, 1)
	end)

	helpers.it("is settled when the closing sweep closes the last timer", function()
		local s = fixture({ work = function(w)
			w.cancel_answer = false
			w.on_cancel = function() if w.cancellations == 2 then w.settled = true end end
		end })
		s.challenge()
		helpers.assert_eq(s.owner.close(), true)
	end)

	helpers.it("refuses an acknowledgement given before its timer was retained", function()
		local s = fixture()
		local deadline, inner = s.ports.deadline, nil
		s.ports.deadline = function(at, expire)
			local work = deadline(at, expire)
			s.owner.finished_load()
			s.reads[1](PAGE)
			inner = s.owner.ack(s.challenges[1])
			return work
		end
		s.owner = Lease.new(s.ports)
		helpers.assert_eq(s.owner.start_load(), false)
		helpers.assert_eq(inner, false)
		helpers.assert_eq(s.reason(), "timer")
		helpers.assert_eq(#s.confirmations, 0)
	end)
end)

helpers.describe("document lease owner changes", function()
	helpers.it("starts nothing once closed from inside a load", function()
		for _, port in ipairs({ "clock", "nonce" }) do
			local s = fixture()
			s.hook = function(name) if name == port then s.hook = nil; s.owner.close() end end
			helpers.assert_eq(s.owner.start_load(), false, port)
		end
		local s = fixture()
		s.challenge()
		local asked
		s.works[1].on_cancel = function() s.works[1].on_cancel = nil; s.owner.close(); asked = #s.log end
		helpers.assert_eq(s.owner.start_load(), false)
		helpers.assert_eq(#s.log, asked, "no native call after close")
	end)

	helpers.it("counts the first document as generation one", function()
		local name = "core.ui.engine.webview.document_lease"
		local saved = package.loaded[name]
		package.loaded[name] = nil
		local fresh = require(name)
		package.loaded[name] = saved
		local s = fixture()
		s.owner = fresh.new(s.ports)
		helpers.assert_eq(s.challenge().generation, 1)
	end)

	helpers.it("asks the page nothing for a document no longer current", function()
		local s = fixture()
		s.owner.start_load()
		s.live = false
		helpers.assert_eq(s.owner.finished_load(), false)
		helpers.assert_eq(#s.reads, 0)
		local t = fixture()
		t.owner.start_load()
		t.owner.finished_load()
		t.live = false
		t.reads[1](PAGE)
		helpers.assert_eq(#t.challenges, 0)
	end)

	helpers.it("sees a document lost while it is being read", function()
		local s = fixture()
		local _, lease = s.ready()
		s.hook = function(name) if name == "read_document" then s.live = false end end
		helpers.assert_eq(s.owner.current(lease), false)
	end)

end)

helpers.describe("document lease late changes", function()
	helpers.it("refuses a deadline that passes during the last document check", function()
		for _, step in ipairs({ "ack", "admit" }) do
			local s = fixture()
			local m = s.challenge()
			if step == "admit" then s.owner.ack(m); s.works[1]:close_ack() end
			s.hook = function(name) if name == "read_document" then s.now = 5100 end end
			if step == "ack" then
				helpers.assert_eq(s.owner.ack(m), false)
			else
				helpers.assert_nil(s.owner.admit(m, "ready"))
			end
		end
	end)

	helpers.it("answers only for its own metadata, and keeps the load on a repeated acknowledgement", function()
		local s = fixture()
		local m = s.challenge()
		helpers.assert_eq(s.owner.ack(m), true)
		helpers.assert_eq(s.owner.ack(m), false)
		s.works[1]:close_ack()
		local lease = s.owner.admit(m, "ready")
		helpers.assert_eq(type(lease), "table")
		helpers.assert_nil(s.owner.admit({ generation = m.generation, token = "x", page_nonce = m.page_nonce }, "ready"))
		local t = fixture()
		t.owner.start_load()
		helpers.assert_eq(t.owner.ack({ generation = 0 }), false)
		local u = fixture()
		u.ready()
		local generation = u.challenges[1].generation + 1
		u.owner.start_load()
		helpers.assert_eq(u.owner.ack({ generation = generation, token = u.last_token }), false, "no page nonce yet")
		helpers.assert_eq(u.owner.finished_load(), true, "the load is untouched")
	end)

	helpers.it("vouches for no table it did not admit", function()
		local s = fixture()
		helpers.assert_eq(s.owner.refusal_current(nil), false)
		s.ready()
		local forged = { state = "admitted" }
		helpers.assert_eq(s.owner.retains(forged), false)
		helpers.assert_eq(s.owner.current(forged), false)
	end)

	helpers.it("forgets an earlier failed load once a later one failed", function()
		local s = fixture()
		s.next_token = "bad"
		s.owner.start_load()
		s.owner.start_load()
		helpers.assert_eq(s.owner.refusal_current(s.refusals[1].record), false)
		helpers.assert_eq(s.owner.refusal_current(s.refusals[2].record), true)
	end)
end)
