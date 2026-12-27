--- tests/unit/updater/engine/installer/test_install_refused_release.lua

--- ==============================================================================
--- MODULE: Refused Install Release
--- DESCRIPTION:
--- An install refused before it began still releases its reservation first: it
--- answers once, only after that release answered and settled, and never from
--- inside one of the release's own questions.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")

local REFUSED = "local install admission expired or refused"

--- A release child answering and settling when told to.
--- shape.at_start runs inside finish_install; shape.method replaces a method.
local function refused(shape)
	shape = shape or {}
	local h = { answers = {}, cancels = 0, settled = false, listeners = {} }
	local operation = {}
	function operation:is_settled()
		if h.probe then h.probe() end
		return h.settled
	end
	function operation:request_cancel() h.cancels = h.cancels + 1; return true end
	function operation:on_settled(listener) h.listeners[#h.listeners + 1] = listener; return true end
	for name, value in pairs(shape.methods or {}) do operation[name] = value or nil end
	function h.signal() for _, listener in ipairs(h.listeners) do listener() end end
	local installer = helpers.load_module("updater.engine.installer")
	h.operation = installer.install_owned({ context = World.context(), expected_version = "4.0.0", reservation = "r",
		factory = {
			install_current = function() return false end,
			install_feed = function() error("a refused install reads nothing") end,
			finish_install = function(_, keep, done)
				helpers.assert_eq(keep, true, "the archive is kept for a retry")
				h.done = done
				if shape.at_start then shape.at_start(h, done) end
				return operation
			end,
		} }, function(ok, detail)
			h.answers[#h.answers + 1] = { ok, detail }
			if shape.on_answer then shape.on_answer() end
		end)
	return h
end

local function answered(h, label)
	helpers.assert_eq({ h.answers, h.operation:is_settled() }, { { { false, REFUSED } }, true }, label)
end

local function silent(h, label)
	helpers.assert_eq({ #h.answers, h.operation:is_settled() }, { 0, false }, label)
end

helpers.describe("refused install release", function()
	helpers.it("(install-release-order) reads an answer arriving after the settlement", function()
		local h = refused()
		h.settled = true
		h.signal()
		silent(h, "no result yet")
		h.done({ ok = true })
		answered(h)
	end)

	helpers.it("(install-release-once) keeps the first answer of the release", function()
		local h = refused()
		h.done({ ok = true })
		h.done({ ok = false })
		h.settled = true
		h.signal()
		h.signal()
		answered(h)
	end)

	helpers.it("(install-release-immediate) answers a release already over when it returns", function()
		local h = refused({ at_start = function(world, done)
			world.settled = true
			done({ ok = true })
		end })
		answered(h)
	end)

	helpers.it("(install-release-building) never answers while the release is still being watched", function()
		local inside, asked
		local h = refused({ at_start = function(world, done)
			world.settled = true
			done({ ok = true })
		end, methods = { on_settled = function(_, listener)
			listener()
			inside = true
			return true
		end }, on_answer = function() asked = inside end })
		helpers.assert_eq({ #h.answers, asked }, { 1, true })
	end)

	helpers.it("(install-release-done) asks the release nothing once it answered", function()
		local h = refused()
		h.settled = true
		h.done({ ok = true })
		local questions = 0
		h.probe = function() questions = questions + 1 end
		h.signal()
		h.operation:request_cancel()
		helpers.assert_eq({ questions, #h.answers }, { 0, 1 })
	end)

	helpers.it("(install-release-listeners) tells a listener only once it is over", function()
		local h = refused()
		local heard = 0
		h.operation:on_settled(function() heard = heard + 1 end)
		helpers.assert_eq(heard, 0)
		h.settled = true
		h.done({ ok = true })
		helpers.assert_eq(heard, 1)
	end)

end)

helpers.describe("refused install release that is canceled or unknown", function()
	helpers.it("(install-release-cancel) sees a silent settlement when canceled", function()
		local h = refused()
		h.done({ ok = true })
		h.settled = true
		silent(h, "no signal came")
		h.operation:request_cancel()
		answered(h)
	end)

	helpers.it("(install-release-signal) signals the release with cancel when it has no other", function()
		local signaled = 0
		local h = refused({ methods = { request_cancel = false, cancel = function() signaled = signaled + 1 end } })
		h.operation:request_cancel()
		h.operation:request_cancel()
		helpers.assert_eq(signaled, 1)
		h.settled = true
		h.done({ ok = true })
		answered(h)
	end)

	helpers.it("(install-release-unknown) never answers for a release it cannot follow", function()
		for index, registration in ipairs({ function() return false end, function() return "yes" end,
			function() error("no listener") end }) do
			local h = refused({ methods = { on_settled = registration } })
			helpers.assert_eq(h.cancels, 1, "told to stop: " .. index)
			h.settled = true
			h.done({ ok = true })
			h.operation:request_cancel()
			silent(h, "registration " .. index)
		end
	end)

	helpers.it("(install-release-probe) answers nothing from inside a settlement question", function()
		local h = refused()
		h.done({ ok = true })
		h.settled = true
		local inside
		h.probe = function()
			h.probe = nil
			h.signal()
			inside = #h.answers
		end
		h.signal()
		helpers.assert_eq(inside, 0)
		answered(h)
	end)
end)
