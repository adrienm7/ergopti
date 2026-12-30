--- tests/unit/updater/engine/installer/test_install_operations.lua

--- ==============================================================================
--- MODULE: Owned Install Operation
--- DESCRIPTION:
--- What the window that started an update can rely on: it is answered once, only
--- after every archive reader is gone, and a cancel reaches the reader that runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")

local REFUSED = "local install admission expired or refused"

--- A reader operation the test settles by hand. shape may drop or replace methods.
local function reader(done, shape)
	local child = { settled = false, cancels = 0, listeners = {} }
	child.operation = {
		is_settled = function() return child.settled end,
		request_cancel = function() child.cancels = child.cancels + 1; return true end,
		on_settled = function(_, listener) child.listeners[#child.listeners + 1] = listener; return true end,
	}
	for name, value in pairs(shape or {}) do child.operation[name] = value or nil end
	function child.answer(result) done(result) end
	function child.settle(result)
		if result ~= nil then done(result) end
		child.settled = true
		for _, listener in ipairs(child.listeners) do listener() end
	end
	return child
end

--- Starts an owned install over a factory whose readers wait for the test.
--- setup: { admitted = function(), shape = per-method overrides, finish_throws }
local function start(setup)
	setup = setup or {}
	local h = { readers = {}, answers = {}, installer = helpers.load_module("updater.engine.installer") }
	local function make(kind, done)
		local child = reader(done, setup.shape)
		child.kind = kind
		h.readers[#h.readers + 1] = child
		return child.operation
	end
	h.factory = {
		install_current = setup.admitted or function() return true end,
		install_feed = function(_, kind, _, done) return make(kind, done) end,
		finish_install = function(_, keep, done)
			if setup.finish_throws then error("lost") end
			return make(keep and "retire" or "consume", done)
		end,
	}
	h.options = { factory = h.factory, reservation = "r", context = World.context(), expected_version = "4.0.0" }
	h.operation = h.installer.install_owned(h.options, function(ok, detail)
		h.answers[#h.answers + 1] = { ok, detail }
	end)
	return h
end

local function silent(h, label)
	helpers.assert_eq({ #h.answers, h.operation:is_settled() }, { 0, false }, label)
end

helpers.describe("owned install options", function()
	helpers.it("(install-owned-options) refuses to start without a factory, reservation or callback", function()
		local installer = helpers.load_module("updater.engine.installer")
		local h = start()
		local good = h.options
		helpers.assert_nil(installer.install_owned(nil, function() end))
		helpers.assert_nil(installer.install_owned(good))
		for _, key in ipairs({ "factory", "reservation" }) do
			local options = { factory = good.factory, reservation = "r" }
			options[key] = nil
			helpers.assert_nil(installer.install_owned(options, function() end), key)
		end
		for _, method in ipairs({ "install_current", "install_feed", "finish_install" }) do
			local factory = {}
			for name, value in pairs(good.factory) do factory[name] = value end
			factory[method] = "no"
			helpers.assert_nil(installer.install_owned({ factory = factory, reservation = "r" }, function() end), method)
		end
	end)
end)

helpers.describe("owned install refused at admission", function()
	local function refused(setup)
		setup = setup or {}
		setup.admitted = setup.admitted or function() return false end
		return start(setup)
	end

	helpers.it("(install-owned-refusal) releases the reservation before it answers", function()
		for _, admitted in ipairs({ function() return false end, function() return "yes" end, function() error("no") end }) do
			local h = refused({ admitted = admitted })
			silent(h, "the reservation is still held")
			helpers.assert_eq({ #h.readers, h.readers[1].kind }, { 1, "retire" })
			local heard = 0
			helpers.assert_eq(h.operation:on_settled(function() heard = heard + 1 end), true)
			helpers.assert_eq(h.operation:on_settled("x"), false)
			helpers.assert_eq(h.operation:cancel(), false)
			helpers.assert_eq(h.readers[1].cancels, 1, "the running cleanup is signaled")
			helpers.assert_eq(h.operation:request_cancel(), true)
			helpers.assert_eq(h.readers[1].cancels, 1, "the running cleanup is signaled once")
			h.readers[1].answer({ ok = true })
			silent(h, "a result without settlement")
			h.readers[1].settle()
			h.readers[1].settle({ ok = false })
			helpers.assert_eq(h.answers, { { false, REFUSED } })
			helpers.assert_eq({ heard, h.operation:is_settled(), h.operation:cancel() }, { 1, true, true })
			h.operation:on_settled(function() heard = heard + 1 end)
			helpers.assert_eq(heard, 2)
			helpers.assert_eq(h.operation.started, true)
		end
	end)

	helpers.it("(install-owned-refusal) never answers while the release is unknown", function()
		local broken = {
			{ finish_throws = true },
			{ shape = { is_settled = false } },
			{ shape = { request_cancel = false } },
			{ shape = { on_settled = false } },
			{ shape = { on_settled = function() return false end } },
			{ shape = { on_settled = function() error("no") end } },
		}
		for index, setup in ipairs(broken) do
			local h = refused(setup)
			h.operation:request_cancel()
			if h.readers[1] then h.readers[1].settle({ ok = true }) end
			silent(h, "case " .. index)
		end
		for _, result in ipairs({ { ok = false }, "done" }) do
			local h = refused()
			h.readers[1].settle(result)
			silent(h, "a release that failed")
		end
	end)
end)

helpers.describe("owned install readers", function()
	--- Lets the retirement finish, which ends the operation.
	local function retire(h)
		local last = h.readers[#h.readers]
		helpers.assert_eq(last.kind, "retire")
		last.settle({ ok = true })
	end

	helpers.it("(install-owned-wait) waits for each reader to settle, then answers once", function()
		local h = start()
		helpers.assert_eq({ h.operation.started, h.readers[1].kind }, { true, "names" })
		h.readers[1].answer({ ok = false })
		h.readers[1].listeners[1]()
		helpers.assert_eq(#h.readers, 1, "an answered reader still running holds the install")
		silent(h, "running")
		local heard = 0
		h.operation:on_settled(function() heard = heard + 1 end)
		helpers.assert_eq(h.operation:on_settled(7), false)
		h.readers[1].settle()
		retire(h)
		helpers.assert_eq(h.answers, { { false, "archive listing failed" } })
		h.readers[1].settle({ ok = true })
		helpers.assert_eq({ #h.answers, heard, h.operation:is_settled(), h.operation:cancel() }, { 1, 1, true, true })
		helpers.assert_eq(h.operation:request_cancel(), true)
		h.operation:on_settled(function() heard = heard + 1 end)
		helpers.assert_eq(heard, 2)
	end)

	helpers.it("(install-owned-cancel) signals the reader that runs once and starts no other", function()
		local h = start()
		helpers.assert_eq(h.operation:cancel(), false)
		h.operation:request_cancel()
		helpers.assert_eq(h.readers[1].cancels, 1)
		h.readers[1].settle({ ok = true, stdout = "" })
		helpers.assert_eq(h.readers[#h.readers].kind, "retire", "no further reader after a cancel")
		helpers.assert_eq(#h.readers, 2)
		retire(h)
		helpers.assert_eq(h.answers, { { false, "archive listing failed" } })
	end)

	helpers.it("(install-owned-unknown) never answers for a reader it cannot follow", function()
		for index, shape in ipairs({ { is_settled = false }, { request_cancel = false }, { on_settled = false } }) do
			local h = start({ shape = shape })
			h.readers[1].settle({ ok = true })
			h.operation:request_cancel()
			silent(h, "case " .. index)
			helpers.assert_eq(#h.readers, 1)
		end
		for _, registration in ipairs({ function() return false end, function() error("no") end }) do
			local h = start({ shape = { on_settled = registration } })
			helpers.assert_eq(h.readers[1].cancels, 1, "an unregistered reader is told to stop")
			h.readers[1].settle({ ok = true })
			silent(h, "unregistered")
		end
	end)

	helpers.it("(install-owned-probe) does not move on while a reader cannot say it settled", function()
		for _, probe in ipairs({ function() error("lost") end, function() return "yes" end }) do
			local h = start({ shape = { is_settled = probe } })
			h.readers[1].settle({ ok = false })
			silent(h, "unprobed")
			helpers.assert_eq(#h.readers, 1)
		end
	end)
end)
