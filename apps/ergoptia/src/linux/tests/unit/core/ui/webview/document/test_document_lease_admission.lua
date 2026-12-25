--- tests/unit/core/ui/webview/document/test_document_lease_admission.lua

--- ==============================================================================
--- MODULE: Native Document Lease Admission (Linux)
--- DESCRIPTION:
--- The acknowledgement, the timer debt until its acknowledged close, the
--- refusal lineage and the closing of an owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Lease = require("core.ui.engine.webview.document_lease")
local Fixture = require("tests.support.core.document_lease_fixture")

local PAGE = Fixture.PAGE
local fixture = Fixture.new

helpers.describe("document lease acknowledgement and admission", function()
	helpers.it("accepts only its own generation, token and page", function()
		local s = fixture()
		local m = s.challenge()
		for _, metadata in ipairs({ "m", { generation = m.generation + 1, token = m.token, page_nonce = m.page_nonce },
			{ generation = m.generation, token = "x", page_nonce = m.page_nonce },
			{ generation = m.generation, token = m.token, page_nonce = "x" } }) do
			helpers.assert_eq(s.owner.ack(metadata), false)
			helpers.assert_nil(s.owner.admit(metadata, "ready"))
		end
		helpers.assert_eq(s.owner.ack(nil), false)
		helpers.assert_nil(s.owner.admit(nil, "ready"))
		helpers.assert_eq(s.works[1].cancellations, 0)
		helpers.assert_eq(s.owner.ack(m), true)
		helpers.assert_eq(s.owner.ack(m), false, "once")
		helpers.assert_eq(s.works[1].cancellations, 1)
	end)

	helpers.it("answers nothing before a load or before the challenge", function()
		local s = fixture()
		helpers.assert_eq(s.owner.ack({}), false)
		helpers.assert_nil(s.owner.admit({}, "ready"))
		helpers.assert_nil(s.owner.capture())
		s.owner.poll()
		s.owner.start_load()
		helpers.assert_eq(s.owner.ack({ generation = 0 }), false)
		helpers.assert_eq(#s.refusals, 0)
	end)

	helpers.it("confirms at once when the timer closes synchronously", function()
		local s = fixture({ work = function(w) w.on_cancel = function() w.settled = true end end })
		local m = s.challenge()
		helpers.assert_eq(s.owner.ack(m), true)
		helpers.assert_eq(#s.confirmations, 1)
		helpers.assert_eq(type(s.owner.admit(m, "ready")), "table")
	end)

	helpers.it("waits for the timer's close acknowledgement before confirming", function()
		for _, answer in ipairs({ false, 1, "raise" }) do
			local s = fixture({ work = function(w)
				if answer == "raise" then w.on_cancel = function() error("cancel") end else w.cancel_answer = answer end
			end })
			local m = s.challenge()
			helpers.assert_eq(s.owner.ack(m), true)
			helpers.assert_eq(#s.confirmations, 0)
			s.works[1].listeners[1]()
			helpers.assert_eq(#s.confirmations, 0, "a listener before the close is nothing")
			s.works[1]:close_ack()
			helpers.assert_eq(#s.confirmations, 1)
		end
		local s = fixture({ work = function(w) w.is_settled = function() error("state") end end })
		local m = s.challenge()
		s.owner.ack(m)
		s.works[1].listeners[1]()
		helpers.assert_eq(#s.confirmations, 0)
		local t = fixture({ work = function(w) w.is_settled = function() return 1 end end })
		m = t.challenge()
		t.owner.ack(m)
		t.works[1].listeners[1]()
		helpers.assert_eq(#t.confirmations, 0)
	end)
end)

helpers.describe("document lease confirmation and deadline", function()
	helpers.it("retires a confirmation that is not literally accepted", function()
		for _, answer in ipairs({ false, 1, "raise" }) do
			local s = fixture()
			s.ports.confirm = function() if answer == "raise" then error("confirm") end return answer end
			local owner = Lease.new(s.ports)
			owner.start_load(); owner.finished_load(); s.reads[1](PAGE)
			owner.ack(s.challenges[1])
			s.works[1]:close_ack()
			helpers.assert_eq(s.reason(), "confirmation")
			helpers.assert_nil(owner.admit(s.challenges[1], "ready"))
		end
	end)

	helpers.it("admits on the ready payload, then on any payload", function()
		local s = fixture()
		local m = s.confirming()
		for _, payload in ipairs({ "install", "", 1 }) do helpers.assert_nil(s.owner.admit(m, payload)) end
		helpers.assert_nil(s.owner.capture(), "not admitted yet")
		local lease = s.owner.admit(m, "ready")
		helpers.assert_eq(lease.state, "admitted")
		helpers.assert_true(s.owner.admit(m, "install") == lease)
		helpers.assert_true(s.owner.capture() == lease)
		helpers.assert_eq(s.owner.current(lease), true)
		helpers.assert_eq(s.owner.retains(lease), true)
		for _, other in ipairs({ "lease", 3, {} }) do
			helpers.assert_eq(s.owner.current(other), false)
			helpers.assert_eq(s.owner.retains(other), false)
			helpers.assert_eq(s.owner.refusal_current(other), false)
		end
		helpers.assert_eq(s.owner.current(nil), false)
		helpers.assert_eq(s.owner.retains(nil), false)
		helpers.assert_eq(s.owner.refusal_current(nil), false)
		helpers.assert_eq(s.owner.refusal_current(lease), false)
		s.now = 999999
		s.owner.poll()
		helpers.assert_eq(s.owner.current(lease), true, "an admitted document has no deadline")
		helpers.assert_eq(#s.refusals, 0)
	end)

	helpers.it("retains no document it cannot read, and asks nothing to retain", function()
		local s = fixture()
		local _, lease = s.ready()
		s.uri = "file:///other"
		helpers.assert_nil(s.owner.capture())
		helpers.assert_eq(s.owner.current(lease), false)
		local asked = #s.log
		helpers.assert_eq(s.owner.retains(lease), true)
		helpers.assert_eq(#s.log, asked)
		s.uri = "file:///"
		s.hook = function(name) if name == "read_document" then error("read") end end
		helpers.assert_eq(s.owner.current(lease), false)
		s.hook = function(name) if name == "current" then error("current") end end
		helpers.assert_eq(s.owner.current(lease), false)
		s.hook = nil
		s.current_answer = 1
		helpers.assert_eq(s.owner.current(lease), false)
	end)

	helpers.it("expires exactly at the deadline and never before the start", function()
		for _, case in ipairs({ { 5099, true }, { 5100, false }, { 100, true }, { 99, false } }) do
			local s = fixture()
			local m = s.challenge()
			s.now = case[1]
			helpers.assert_eq(s.owner.ack(m), case[2], "at " .. case[1])
			if not case[2] then helpers.assert_eq(s.reason(), "deadline") end
			local t = fixture()
			t.challenge()
			t.now = case[1]
			t.owner.poll()
			helpers.assert_eq(t.reason(), not case[2] and "deadline" or nil, "poll at " .. case[1])
		end
	end)
end)

helpers.describe("document lease refusal lineage", function()
	helpers.it("names only the last failed load, until another starts or the owner closes", function()
		local s = fixture()
		s.next_token = "bad"
		s.owner.start_load()
		local rec = s.refusals[1].record
		s.next_token = nil
		s.owner.start_load()
		helpers.assert_eq(s.owner.refusal_current(rec), false, "a newer load")
		local t = fixture()
		t.next_token = "bad"
		t.owner.start_load()
		t.owner.close()
		helpers.assert_eq(t.owner.refusal_current(t.refusals[1].record), false)
	end)

	helpers.it("sends no notice for a replaced load, even from inside its cancellation", function()
		local s = fixture()
		local m, lease = s.ready()
		s.works[1].settled = false
		helpers.assert_true(m ~= nil)
		local t = fixture()
		t.challenge()
		local seen
		t.works[1].on_cancel = function() seen = #t.refusals end
		helpers.assert_eq(t.owner.start_load(), true)
		helpers.assert_eq(seen, 0)
		helpers.assert_eq(#t.refusals, 0)
		helpers.assert_eq(lease.failure_reason, nil)
	end)

	helpers.it("sends no old notice once cleanup started a successor", function()
		local s = fixture()
		s.challenge()
		s.works[1].on_cancel = function() s.works[1].on_cancel = nil; s.owner.start_load() end
		s.works[1].expire()
		helpers.assert_eq(#s.works, 2)
		helpers.assert_eq(#s.refusals, 0)
	end)

	helpers.it("answers a load refused by a replacement made during its cleanup", function()
		local s = fixture()
		s.challenge()
		s.works[1].on_cancel = function() s.works[1].on_cancel = nil; s.owner.start_load() end
		helpers.assert_eq(s.owner.start_load(), false, "the outer load yields to the newer one")
		helpers.assert_eq(#s.works, 2)
	end)

	helpers.it("works without a refusal listener", function()
		local s = fixture()
		s.ports.on_refused = nil
		s.ports.nonce = function() return nil end
		helpers.assert_eq(Lease.new(s.ports).start_load(), false)
	end)
end)

helpers.describe("document lease close", function()
	helpers.it("is settled at once without debt and runs a late listener then", function()
		local s = fixture()
		local calls = 0
		helpers.assert_eq(s.owner.on_settled(function() calls = calls + 1 end), true)
		helpers.assert_eq(calls, 0, "an open owner is not settled")
		helpers.assert_eq(s.owner.close(), true)
		helpers.assert_eq(s.owner.close(), true)
		helpers.assert_eq(s.owner.is_settled(), true)
		helpers.assert_eq(s.owner.start_load(), false)
		helpers.assert_eq(s.owner.on_settled(function() calls = calls + 10 end), true)
		helpers.assert_eq(calls, 10)
		helpers.assert_eq(s.owner.on_settled("callback"), false)
		helpers.assert_eq(s.owner.on_settled(nil), false)
	end)

	helpers.it("retires the document and cancels every unsettled timer", function()
		local s = fixture()
		local _, lease = s.ready()
		s.works[1].settled = false
		s.owner.close()
		helpers.assert_eq({ lease.state, lease.retired }, { "retired", true })
		helpers.assert_nil(s.owner.capture())
		helpers.assert_eq(s.owner.retains(lease), false)
	end)

	helpers.it("keeps debt until the close and notifies each listener once", function()
		local s = fixture()
		s.challenge()
		local calls = 0
		s.owner.on_settled(function() calls = calls + 1 end)
		helpers.assert_eq(s.owner.close(), false)
		helpers.assert_eq(s.works[1].cancellations, 2, "the retirement, then the sweep of the debt")
		helpers.assert_eq(s.owner.is_settled(), false)
		local late = 0
		s.owner.on_settled(function() late = late + 1 end)
		helpers.assert_eq(late, 0)
		s.works[1]:close_ack()
		helpers.assert_eq({ calls, late }, { 1, 1 })
		s.works[1].listeners[1]()
		helpers.assert_eq({ calls, late }, { 1, 1 })
		helpers.assert_eq(s.owner.is_settled(), true)
	end)

	helpers.it("does not notify an open owner when its timers settle", function()
		local s = fixture()
		local calls = 0
		s.owner.on_settled(function() calls = calls + 1 end)
		s.ready()
		helpers.assert_eq(calls, 0)
	end)

	helpers.it("settles on a later query once the timer reports closed", function()
		local s = fixture()
		s.challenge()
		s.owner.close()
		s.works[1].settled = true
		helpers.assert_eq(s.owner.is_settled(), true)
	end)
end)
