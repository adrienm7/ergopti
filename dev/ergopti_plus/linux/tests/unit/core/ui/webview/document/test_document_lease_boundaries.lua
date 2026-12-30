--- tests/unit/core/ui/webview/document/test_document_lease_boundaries.lua

--- ==============================================================================
--- MODULE: Native Document Lease Boundaries (Linux)
--- DESCRIPTION:
--- Every refused port and value, the retirement reasons of a load, and the page
--- nonce and challenge.
--- ==============================================================================

local helpers = require("tests.helpers")
local Lease = require("core.ui.engine.webview.document_lease")
local Fixture = require("tests.support.core.document_lease_fixture")

local PAGE = Fixture.PAGE
local fixture = Fixture.new

local function start_refused(s, reason)
	helpers.assert_eq(s.owner.start_load(), false)
	helpers.assert_eq(s.reason(), reason)
	local rec = s.refusals[1].record
	helpers.assert_eq({ rec.state, rec.retired, rec.failure_reason }, { "retired", true, reason })
	helpers.assert_eq(s.owner.refusal_current(rec), true)
	helpers.assert_eq(s.owner.finished_load(), false)
	helpers.assert_eq(#s.reads, 0)
end

local function error_of(fn)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, "must raise")
	return (tostring(err):gsub("^.-:%d+: ", ""))
end

helpers.describe("document lease construction", function()
	helpers.it("names each missing native port", function()
		helpers.assert_eq(error_of(function() Lease.new(nil) end), "document lease requires native ports")
		helpers.assert_eq(error_of(function() Lease.new("ports") end), "document lease requires native ports")
		for _, name in ipairs({ "clock", "current", "read_document", "nonce", "deadline", "read_nonce", "challenge", "confirm" }) do
			local s = fixture()
			s.ports[name] = "not a function"
			helpers.assert_eq(error_of(function() Lease.new(s.ports) end), "document lease requires " .. name)
		end
	end)

	helpers.it("needs a whole deadline from 1 to the largest timer delay and the base URI", function()
		local function refused(key, value, message)
			local s = fixture()
			s.ports[key] = value
			helpers.assert_eq(error_of(function() Lease.new(s.ports) end), message, key .. " " .. tostring(value))
		end
		for _, value in ipairs({ 0, -1, 0.5, 1.5, 2147483648, math.huge, -math.huge, 0 / 0, "5" }) do
			refused("timeout_ms", value, "document initialization deadline must be a bounded integer")
		end
		refused("timeout_ms", nil, "document initialization deadline must be a bounded integer")
		for _, value in ipairs({ "", 3, false }) do
			refused("uri", value, "document lease requires the actual native base URI")
		end
		for _, value in ipairs({ 1, 2147483647 }) do
			local s = fixture()
			s.ports.timeout_ms = value
			helpers.assert_eq(Lease.new(s.ports).start_load(), true)
		end
	end)
end)

helpers.describe("document lease allocation", function()
	helpers.it("hands the timer the start plus the timeout and counts generations", function()
		local s = fixture({ timeout_ms = 40 })
		local _, first = s.ready()
		helpers.assert_eq(s.works[1].at, 140)
		s.now = 200
		local m, second = s.ready()
		helpers.assert_eq(s.works[2].at, 240)
		helpers.assert_eq(second.generation, first.generation + 1)
		helpers.assert_eq({ second.generation, second.token, second.page_nonce }, { m.generation, m.token, m.page_nonce })
		helpers.assert_eq(second.token, s.last_token)
		helpers.assert_eq(second.page_nonce, PAGE)
		helpers.assert_eq(s.confirmations[2], { m.generation, m.token, PAGE })
		helpers.assert_eq(#s.refusals, 0, "a replaced document is not a refusal")
		helpers.assert_eq(first.state, "retired")
		helpers.assert_eq(first.retired, true)
		helpers.assert_eq(second.state, "admitted")
	end)

	helpers.it("stops at the largest exact generation", function()
		local name = "core.ui.engine.webview.document_lease"
		local saved = package.loaded[name]
		package.loaded[name] = nil
		local fresh = require(name)
		package.loaded[name] = saved
		local s = fixture()
		local owner = fresh.new(s.ports)
		for index = 1, 20 do
			local found = debug.getupvalue(owner.start_load, index)
			if found == "next_generation" then debug.setupvalue(owner.start_load, index, 9007199254740990) end
		end
		helpers.assert_eq(owner.start_load(), true)
		helpers.assert_eq(owner.start_load(), false)
	end)

end)

helpers.describe("document lease load refusals", function()
	helpers.it("refuses a clock that answers no finite time", function()
		for _, value in ipairs({ "soon", math.huge, -math.huge, 0 / 0, false, "raise" }) do
			local s = fixture()
			s.now = value
			if value == "raise" then s.hook = function(name) if name == "clock" then error("clock") end end end
			start_refused(s, "clock")
			helpers.assert_eq(#s.works, 0)
		end
	end)

	helpers.it("refuses entropy that is not 24 fresh base64 characters", function()
		for _, value in ipairs({ 24, string.rep("A", 23), string.rep("A", 25), string.rep("A", 23) .. "-",
			string.rep("A", 23) .. "=", "raise" }) do
			local s = fixture()
			s.next_token = value
			if value == "raise" then s.hook = function(name) if name == "nonce" then error("entropy") end end end
			start_refused(s, "entropy")
			helpers.assert_eq(#s.works, 0)
		end
		local s = fixture()
		s.ready()
		s.next_token = s.last_token
		helpers.assert_eq(s.owner.start_load(), false)
		helpers.assert_eq(s.reason(), "entropy")
	end)
end)

helpers.describe("document lease timers", function()
	helpers.it("refuses a timer that is not wholly started and owned", function()
		local mutations = {
			raises = function(s) s.hook = function(name) if name == "deadline" then error("timer") end end end,
			not_started = { started = false },
			truthy_started = { started = 1 },
			no_cancel = { cancel = false },
			no_is_settled = { is_settled = false },
			no_on_settled = { on_settled = false },
			listener_refused = { on_settled = function() return false end },
			listener_truthy = { on_settled = function() return 1 end },
			listener_raises = { on_settled = function() error("listener") end },
		}
		for name, mutation in pairs(mutations) do
			local s = fixture({ work = type(mutation) == "table" and function(w)
				for key, value in pairs(mutation) do w[key] = value end
			end or nil })
			if type(mutation) == "function" then mutation(s) end
			helpers.assert_eq(s.owner.start_load(), false, name)
			helpers.assert_eq(s.reason(), "timer", name)
		end
		local s = fixture()
		s.ports.deadline = function() return "handle" end
		local owner = Lease.new(s.ports)
		helpers.assert_eq(owner.start_load(), false)
		helpers.assert_eq(s.reason(), "timer")
	end)

	helpers.it("retires an unadmitted load when its timer expires, never an admitted one", function()
		local s = fixture()
		s.challenge()
		s.works[1].expire()
		helpers.assert_eq(s.reason(), "deadline")
		helpers.assert_eq(s.works[1].cancellations, 1)
		s.works[1].expire()
		helpers.assert_eq(#s.refusals, 1)

		local t = fixture()
		local _, lease = t.ready()
		t.works[1].expire()
		helpers.assert_eq(t.owner.current(lease), true)
		helpers.assert_eq(#t.refusals, 0)
	end)

	helpers.it("cancels a timer published after the load was already expired", function()
		local s
		s = fixture({ work = function() end })
		local deadline = s.ports.deadline
		s.ports.deadline = function(at, expire) local w = deadline(at, expire); expire(); return w end
		local owner = Lease.new(s.ports)
		helpers.assert_eq(owner.start_load(), false)
		helpers.assert_eq(s.reason(), "deadline")
		helpers.assert_eq(#s.refusals, 1)
		helpers.assert_eq(s.works[1].cancellations, 1)
	end)
end)

helpers.describe("document lease page nonce and challenge", function()
	helpers.it("reads the nonce once, only while loading", function()
		local s = fixture()
		helpers.assert_eq(s.owner.finished_load(), false, "no load")
		s.owner.start_load()
		helpers.assert_eq(s.owner.finished_load(), true)
		helpers.assert_eq(s.owner.finished_load(), false)
		helpers.assert_eq(#s.reads, 1)
		s.reads[1](PAGE)
		s.reads[1](PAGE)
		helpers.assert_eq(#s.challenges, 1)
		helpers.assert_eq(#s.refusals, 0)
	end)

	helpers.it("refuses a nonce reader that does not accept", function()
		for _, answer in ipairs({ false, 1, "raise" }) do
			local s = fixture()
			s.ports.read_nonce = function() if answer == "raise" then error("read") end return answer end
			local owner = Lease.new(s.ports)
			owner.start_load()
			helpers.assert_eq(owner.finished_load(), false)
			helpers.assert_eq(s.reason(), "nonce_read")
		end
	end)

	helpers.it("answers false when the nonce result itself retired the load", function()
		local s = fixture()
		s.ports.read_nonce = function(done) done("bad"); return true end
		local owner = Lease.new(s.ports)
		owner.start_load()
		helpers.assert_eq(owner.finished_load(), false)
		helpers.assert_eq(s.reason(), "page_nonce")
		helpers.assert_eq(#s.refusals, 1)
	end)

	helpers.it("admits exactly 36 lower hexadecimal characters as a page nonce", function()
		for _, value in ipairs({ 36, string.rep("a", 35), string.rep("a", 37), string.rep("a", 35) .. "g",
			string.rep("a", 35) .. "A", "-" .. string.rep("a", 35) }) do
			local s = fixture()
			s.owner.start_load(); s.owner.finished_load(); s.reads[1](value)
			helpers.assert_eq(s.reason(), "page_nonce", tostring(value))
			helpers.assert_eq(#s.challenges, 0)
		end
	end)

	helpers.it("refuses a challenge that was not handed over", function()
		for _, answer in ipairs({ false, 1, "raise" }) do
			local s = fixture()
			s.ports.challenge = function() if answer == "raise" then error("challenge") end return answer end
			local owner = Lease.new(s.ports)
			owner.start_load(); owner.finished_load(); s.reads[1](PAGE)
			helpers.assert_eq(s.reason(), "challenge")
		end
	end)
end)
