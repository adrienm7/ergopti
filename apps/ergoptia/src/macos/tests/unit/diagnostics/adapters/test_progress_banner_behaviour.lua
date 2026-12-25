--- tests/unit/diagnostics/adapters/test_progress_banner_behaviour.lua

--- ==============================================================================
--- MODULE: Timed Test Progress Banner — calls and ownership
--- DESCRIPTION:
--- Records every alert, announcement and log call: one banner per owner, closed
--- by its own handle before its replacement, announced once, and nothing left
--- to close after a refused draw.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"core.logger.engine.logger",
	"core.ui.adapters.system_accessibility",
	"diagnostics.adapters.progress_banner",
}

--- Runs `body` with a fresh module; `state.events` holds the ordered native calls.
local function with_banner(body)
	local previous_hs = _G.hs
	local ok, err = pcall(helpers.with_fresh_modules, OWNED, function()
		local state = { events = {}, logs = {}, next_id = 0 }
		local function note(...) state.events[#state.events + 1] = { ... } end
		local logger = helpers.make_logger_stub()
		logger.error = function(...) state.logs[#state.logs + 1] = { ... } end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.adapters.system_accessibility"] = {
			announce_event = function(text) note("announce", text) end,
		}
		_G.hs = { alert = {
			show = function(text, duration)
				note("show", text, duration)
				if state.show_fails then error("no screen") end
				if state.no_handle then return nil end
				state.next_id = state.next_id + 1
				return "id" .. state.next_id
			end,
			closeSpecific = function(id, fade)
				note("closeSpecific", id, fade)
				if state.close_fails then error("gone") end
			end,
			closeAll = function(fade) note("closeAll", fade) end,
		} }
		body(require("diagnostics.adapters.progress_banner"), state)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- Returns and clears the recorded calls.
local function drain(state)
	local events = state.events
	state.events = {}
	return events
end

helpers.describe("progress banner", function()
	helpers.it("holds the line until replaced, closing the previous handle first", function()
		with_banner(function(Banner, state)
			helpers.assert_eq(Banner.show("one"), true)
			helpers.assert_eq(drain(state), { { "show", "one", math.huge }, { "announce", "one" } })
			helpers.assert_eq(Banner.show("two"), true)
			helpers.assert_eq(drain(state), { { "closeSpecific", "id1", 0 }, { "show", "two", math.huge } })
			Banner.close()
			helpers.assert_eq(drain(state), { { "closeSpecific", "id2", 0 } })
			Banner.close()
			helpers.assert_eq(drain(state), {})
		end)
	end)

	helpers.it("announces again for the next run after a close", function()
		with_banner(function(Banner, state)
			Banner.show("one")
			Banner.close()
			drain(state)
			Banner.show("two")
			helpers.assert_eq(drain(state), { { "show", "two", math.huge }, { "announce", "two" } })
		end)
	end)

	helpers.it("uses the screen-wide close only without a handle and only while up", function()
		with_banner(function(Banner, state)
			Banner.close()
			helpers.assert_eq(drain(state), {})
			state.no_handle = true
			Banner.show("one")
			Banner.show("two")
			helpers.assert_eq(drain(state), { { "show", "one", math.huge }, { "announce", "one" },
				{ "closeAll", 0 }, { "show", "two", math.huge } })
			Banner.close()
			Banner.close()
			helpers.assert_eq(drain(state), { { "closeAll", 0 } })
		end)
	end)
end)

helpers.describe("progress banner: refusals and owners", function()
	helpers.it("logs a refused draw, answers false and leaves nothing to close", function()
		with_banner(function(Banner, state)
			Banner.show("one")
			drain(state)
			state.show_fails = true
			helpers.assert_eq(Banner.show("two"), false)
			helpers.assert_eq(drain(state), { { "closeSpecific", "id1", 0 }, { "show", "two", math.huge } })
			helpers.assert_eq(#state.logs, 1)
			helpers.assert_eq({ state.logs[1][1], state.logs[1][2] },
				{ "progress_banner", "The banner could not be drawn: %s" })
			helpers.assert_contains(state.logs[1][3], "no screen")
			Banner.close()
			helpers.assert_eq(drain(state), {})
		end)
	end)

	helpers.it("survives a refused close", function()
		with_banner(function(Banner, state)
			Banner.show("one")
			state.close_fails = true
			helpers.assert_eq(Banner.show("two"), true)
			Banner.close()
			helpers.assert_eq(state.events[#state.events], { "closeSpecific", "id2", 0 })
		end)
	end)

	helpers.it("refuses an empty or non-string line without touching the screen", function()
		with_banner(function(Banner, state)
			for _, text in ipairs({ "", 3, false }) do
				local ok, err = pcall(Banner.show, text)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "progress banner: no text")
			end
			helpers.assert_eq(state.events, {})
		end)
	end)

	helpers.it("keeps each owner's line apart", function()
		with_banner(function(Banner, state)
			local badge = Banner.new()
			Banner.show("test")
			drain(state)
			helpers.assert_eq(badge.show("chat"), true)
			helpers.assert_eq(drain(state), { { "show", "chat", math.huge }, { "announce", "chat" } })
			badge.close()
			helpers.assert_eq(drain(state), { { "closeSpecific", "id2", 0 } })
			Banner.close()
			helpers.assert_eq(drain(state), { { "closeSpecific", "id1", 0 } })
		end)
	end)
end)
