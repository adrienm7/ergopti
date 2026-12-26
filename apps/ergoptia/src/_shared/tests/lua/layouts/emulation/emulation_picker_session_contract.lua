--- _shared/tests/lua/layouts/emulation/emulation_picker_session_contract.lua

--- ==============================================================================
--- MODULE: Emulation Picker Session Contract
--- DESCRIPTION:
--- Pins layouts/engine/emulation/picker_session.lua: which page messages choose
--- a layout, which are ignored, when the window closes, and that a write in
--- flight or a raised one leaves the session in a sound state.
--- ==============================================================================

local Session = require("layouts.engine.emulation.picker_session")

local M = {}

local function open(committed)
	local env = { chosen = {}, reads = 0 }
	env.session = Session.new({
		choices = function()
			env.reads = env.reads + 1
			return { { id = "greyed", disabled = true }, { id = "ergol" }, { id = "bepo", disabled = false } }
		end,
		choose = function(id)
			env.chosen[#env.chosen + 1] = id
			if env.during then env.during() end
			if env.fails then error(env.fails, 0) end
			return committed
		end,
	})
	return env
end

local function choose(env, id, token)
	return env.session:handle({ action = "choose", session = token or env.session.token, id = id })
end

local function ignored(helpers, reply, close)
	helpers.assert_nil(reply)
	helpers.assert_eq(close, false)
end

local function message_cases(helpers)
	helpers.it("names the page it serves", function()
		helpers.assert_eq(Session.APP_ID, "emulation_picker")
		helpers.assert_eq(Session.BRIDGE_NAME, "emulation_picker_bridge")
	end)

	helpers.it("needs both ports and gives each window its own token", function()
		local function f() end
		for _, opts in ipairs({ "x", { choose = f }, { choices = f }, { choices = f, choose = "x" } }) do
			local built, reason = pcall(Session.new, opts)
			helpers.assert_eq(built, false)
			helpers.assert_contains(tostring(reason), "needs its choices and choose ports")
		end
		local first, second = open(true).session.token, open(true).session.token
		local function serial(token) return tonumber(token:match("^emulation%-picker%-(%d+)$")) end
		helpers.assert_eq(serial(second), serial(first) + 1)
	end)

	helpers.it("answers each ready with the choices read at that time", function()
		local env = open(true)
		for round = 1, 2 do
			local reply, close = env.session:handle("ready")
			helpers.assert_eq(close, false)
			helpers.assert_eq(reply.session, env.session.token)
			helpers.assert_eq(reply.choices[2].id, "ergol")
			helpers.assert_nil(reply.refused)
			helpers.assert_eq(env.reads, round)
		end
	end)

	helpers.it("chooses an offered layout of this window and closes", function()
		for _, id in ipairs({ "ergol", "bepo" }) do
			local env = open(true)
			env.session:handle("ready")
			local reply, close = choose(env, id)
			helpers.assert_nil(reply)
			helpers.assert_eq(close, true)
			helpers.assert_eq(env.chosen[1], id)
			ignored(helpers, env.session:handle("ready"))
			ignored(helpers, choose(env, id))
			helpers.assert_eq(#env.chosen, 1)
		end
	end)

	helpers.it("ignores a greyed, unknown, stale or early choice", function()
		local env = open(true)
		ignored(helpers, choose(env, "ergol"))
		env.session:handle("ready")
		ignored(helpers, choose(env, "greyed"))
		ignored(helpers, choose(env, "absent"))
		ignored(helpers, choose(env, "ergol", "emulation-picker-0"))
		ignored(helpers, env.session:handle("chosen"))
		ignored(helpers, env.session:handle({ action = "other", session = env.session.token, id = "ergol" }))
		ignored(helpers, env.session:handle(4))
		helpers.assert_eq(#env.chosen, 0)
	end)

	helpers.it("shows a refused write and stays open", function()
		for _, committed in ipairs({ false, "yes" }) do
			local env = open(committed)
			env.session:handle("ready")
			local reply, close = choose(env, "ergol")
			helpers.assert_eq(close, false)
			helpers.assert_eq(reply.refused, true)
			helpers.assert_eq(reply.session, env.session.token)
			choose(env, "ergol")
			helpers.assert_eq(#env.chosen, 2)
		end
	end)
end

local function lifetime_cases(helpers)
	helpers.it("ignores messages while a write is in flight", function()
		local env = open(false)
		env.session:handle("ready")
		local nested
		env.during = function()
			env.during = nil
			nested = { env.session:handle("ready") }
		end
		choose(env, "ergol")
		helpers.assert_nil(nested[1])
		helpers.assert_eq(nested[2], false)
		helpers.assert_eq(env.reads, 1)
	end)

	helpers.it("raises a raised write and accepts the next choice", function()
		local env = open(true)
		env.session:handle("ready")
		env.fails = "disk"
		local ok, failure = pcall(choose, env, "ergol")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, "disk")
		env.fails = nil
		local _, close = choose(env, "ergol")
		helpers.assert_eq(close, true)
	end)

	helpers.it("closes on a cancel of this window, or of a page with no token yet", function()
		for _, case in ipairs({ { true }, { false } }) do
			local env = open(true)
			local token = case[1] and env.session.token or ""
			local reply, close = env.session:handle({ action = "cancel", session = token })
			helpers.assert_nil(reply)
			helpers.assert_eq(close, true)
			ignored(helpers, env.session:handle("ready"))
		end
		local env = open(true)
		ignored(helpers, env.session:handle({ action = "cancel", session = "emulation-picker-0" }))
		helpers.assert_true(env.session:handle("ready") ~= nil)
	end)

	helpers.it("refuses every message after its host closed it", function()
		local env = open(true)
		env.session:close()
		ignored(helpers, env.session:handle("ready"))
		helpers.assert_eq(env.reads, 0)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("emulation picker session (shared contract)", function()
		message_cases(helpers)
		lifetime_cases(helpers)
	end)
end

return M
