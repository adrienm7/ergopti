--- tests/unit/updater/engine/installer/test_install_owned_signals.lua

--- ==============================================================================
--- MODULE: Owned Install Signals
--- DESCRIPTION:
--- The answers and settlements of the archive readers in any order, what the
--- reader's consent says at each moment, and a cancel that arrives too late to
--- stop the swap.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")
local Owned = require("tests.support.updater.owned_child_world")

--- An owned install whose readers answer and settle when told.
--- setup.shape replaces methods of each reader; false removes one.
local function start(setup)
	setup = setup or {}
	local h = { readers = {}, answers = {} }
	local function reader(kind, done, consent)
		local child = { kind = kind, settled = false, listeners = {}, cancels = 0, consent = consent }
		local operation = {
			is_settled = function() return child.settled end,
			request_cancel = function() child.cancels = child.cancels + 1; return true end,
			on_settled = function(_, listener) child.listeners[#child.listeners + 1] = listener; return true end,
		}
		for name, value in pairs(setup.shape or {}) do operation[name] = value or nil end
		function child.answer(result) done(result) end
		function child.settle()
			child.settled = true
			for _, listener in ipairs(child.listeners) do listener() end
		end
		h.readers[#h.readers + 1] = child
		return operation
	end
	local installer = helpers.load_module("updater.engine.installer")
	h.operation = installer.install_owned({ context = World.context(), expected_version = "4.0.0", reservation = "r",
		factory = {
			install_current = function() return true end,
			install_feed = function(_, kind, _, done, consent) return reader(kind, done, consent) end,
			finish_install = function(_, keep, done) return reader(keep and "retire" or "consume", done) end,
		} }, function(ok, detail) h.answers[#h.answers + 1] = { ok, detail } end)
	return h
end

local LISTING = { ok = true, stdout = "linux/\n" }

helpers.describe("owned install reader signals", function()
	helpers.it("(install-signal-order) waits for the answer of a reader that already settled", function()
		local h = start()
		h.readers[1].settle()
		helpers.assert_eq({ #h.readers, #h.answers }, { 1, 0 })
		h.readers[1].answer({ ok = false })
		helpers.assert_eq({ #h.readers, h.readers[2].kind }, { 2, "retire" })
	end)

	helpers.it("(install-signal-first) keeps the first answer of a reader", function()
		local h = start()
		h.readers[1].answer(LISTING)
		h.readers[1].answer({ ok = false })
		h.readers[1].settle()
		helpers.assert_eq(h.readers[2].kind, "verbose")
	end)

	helpers.it("(install-signal-cancel) signals a reader with cancel when it has no other", function()
		local signaled = 0
		local h = start({ shape = { request_cancel = false, cancel = function() signaled = signaled + 1 end } })
		helpers.assert_eq(h.operation:cancel(), false)
		helpers.assert_eq(signaled, 1)
		h.readers[1].answer({ ok = false })
		h.readers[1].settle()
		helpers.assert_eq(h.readers[2].kind, "retire")
	end)

	helpers.it("(install-signal-silent) sees a silent settlement when canceled", function()
		local h = start()
		h.readers[1].answer({ ok = false })
		h.readers[1].settled = true
		helpers.assert_eq(#h.readers, 1)
		helpers.assert_eq(h.operation:request_cancel(), true)
		helpers.assert_eq(h.readers[2].kind, "retire")
	end)

	helpers.it("(install-signal-once) stops an unregistered reader only once", function()
		local h = start({ shape = { on_settled = function() return false end } })
		h.operation:request_cancel()
		h.operation:request_cancel()
		helpers.assert_eq(h.readers[1].cancels, 1)
	end)

	helpers.it("(install-signal-listeners) tells listeners only once the install is over", function()
		local h = start()
		local heard = 0
		helpers.assert_eq(h.operation:on_settled(function() heard = heard + 1 end), true)
		helpers.assert_eq(heard, 0)
		h.readers[1].answer({ ok = false })
		h.readers[1].settle()
		h.readers[2].answer({ ok = true })
		h.readers[2].settle()
		helpers.assert_eq({ heard, #h.answers }, { 1, 1 })
	end)
end)

helpers.describe("owned install reader consent", function()
	helpers.it("(install-consent) is given only while the install may go on", function()
		local h = start()
		local consent = h.readers[1].consent
		helpers.assert_eq(consent(), true)
		h.operation:request_cancel()
		helpers.assert_eq(consent(), false, "canceled")
		local over = start()
		over.readers[1].answer({ ok = false })
		over.readers[1].settle()
		over.readers[2].answer({ ok = true })
		over.readers[2].settle()
		helpers.assert_eq(over.readers[1].consent(), false, "over")
		for _, shape in ipairs({ { is_settled = false }, { on_settled = function() return false end } }) do
			local unknown = start({ shape = shape })
			helpers.assert_eq(unknown.readers[1].consent(), false, "a reader that cannot be followed")
		end
	end)
end)

helpers.describe("owned install late events", function()
	helpers.it("(install-late-cancel) still consumes the archive of an update already live", function()
		local h
		h = Owned.start({ hooks = { compile_bytecode = function()
			h.operation:request_cancel()
			return true
		end } })
		Owned.exit(Owned.exit(h, 0), 0)
		helpers.assert_eq({ h.answers, h.finished }, { { { true } }, { "consume" } })
	end)

	helpers.it("(install-crash) never answers for an install that crashed midway", function()
		local h = Owned.start({ hooks = { mkdir = function() error("disk gone") end } })
		helpers.assert_eq({ #h.answers, h.operation:is_settled(), #h.finished }, { 0, false, 0 })
		helpers.assert_true(h.world.old_is_live())
		helpers.assert_eq(h.consent(), false, "no reader may go on for a crashed install")
	end)
end)
