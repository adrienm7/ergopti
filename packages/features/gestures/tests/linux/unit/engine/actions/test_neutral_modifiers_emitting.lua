--- tests/unit/gestures/engine/actions/test_neutral_modifiers_emitting.lua

--- ==============================================================================
--- MODULE: A Pointer Action Runs With No Modifier Down
--- DESCRIPTION:
--- The runner lifts the held modifiers, runs the body, gives them back and
--- answers false whenever it could not do all three.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.shim"

--- Runs a body against a runner over a controlled output channel.
--- @param options table { closed, unbound, busy, borrow = {code=true},
---   refuse = code, raise = code, unsettled }
--- @param body function Receives run(label, body) and the journal.
local function with_runner(options, body)
	local journal = { ops = {}, stops = {}, logs = {}, tags = {} }
	local function note(op) journal.ops[#journal.ops + 1] = op end
	local reservation = {
		borrow = function(code) return (options.borrow or {})[code] == true end,
		neutralize = function(code)
			note("lift " .. code)
			if options.raise == code then error("controlled refusal") end
			return options.refuse ~= code
		end,
		restore = function(code) note("restore " .. tostring(code)); return true end,
		finish = function() note("finish"); return not options.unsettled end,
	}
	local log = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		log[level] = function(tag, pattern, ...)
			journal.tags[#journal.tags + 1] = tag
			journal.logs[#journal.logs + 1] = level .. ": " .. string.format(pattern, ...)
		end
	end
	local saved, saved_module = package.loaded[LOGGER], package.loaded["gestures.engine.neutral_modifiers"]
	package.loaded[LOGGER] = log
	local ok, err = pcall(function()
		local channel = {}
		local run = helpers.load_module("gestures.engine.neutral_modifiers").new({
			writer = { is_open = function() return not options.closed end },
			broker = { for_channel = function()
				if options.unbound then return nil end
				channel.begin = function() if not options.busy then return reservation end end
				return channel
			end },
			modifier_codes = function() return { 29, 42, 56 } end,
			emergency_stop = function(reason) journal.stops[#journal.stops + 1] = reason end,
		})
		body(run, journal)
	end)
	package.loaded[LOGGER], package.loaded["gestures.engine.neutral_modifiers"] = saved, saved_module
	if not ok then error(err, 0) end
end

--- A body that records it ran and answers `value`.
local function answering(journal, value)
	return function() journal.ops[#journal.ops + 1] = "body"; return value end
end

helpers.describe("neutral modifiers: the body runs alone (neutral-modifiers)", function()
	helpers.it("lifts only what is down, runs, restores in reverse and settles", function()
		with_runner({ borrow = { [29] = true, [56] = true } }, function(run, journal)
			helpers.assert_eq(run("click", answering(journal, true)), true)
			helpers.assert_eq(journal.ops,
				{ "lift 29", "lift 56", "body", "restore 56", "restore 29", "finish" })
			helpers.assert_eq(journal.logs, {})
			helpers.assert_eq(journal.stops, {})
		end)
	end)

	helpers.it("answers false when the body does not answer true", function()
		for _, closed in ipairs({ false, true }) do
			with_runner({ closed = closed }, function(run, journal)
				for _, value in ipairs({ false, "yes" }) do
					helpers.assert_eq(run("click", answering(journal, value)), false)
				end
				helpers.assert_eq(run("click", function() end), false)
			end)
		end
	end)

	helpers.it("runs straight away on a session without the device", function()
		with_runner({ closed = true }, function(run, journal)
			helpers.assert_eq(run("click", answering(journal, true)), true)
			helpers.assert_eq(journal.ops, { "body" })
		end)
	end)

	helpers.it("names the body that raised", function()
		with_runner({ borrow = { [42] = true } }, function(run, journal)
			helpers.assert_eq(run("scroll", function() error("no tool", 0) end), false)
			helpers.assert_eq(journal.logs, { "error: 'scroll' raised: no tool." })
			helpers.assert_eq(journal.tags, { "gestures.neutral_modifiers" })
			helpers.assert_eq(journal.ops, { "lift 42", "restore 42", "finish" })
		end)
	end)

	helpers.it("refuses, saying so, when the channel is busy or unbound", function()
		for _, options in ipairs({ { busy = true }, { unbound = true } }) do
			with_runner(options, function(run, journal)
				helpers.assert_eq(run("click", answering(journal, true)), false)
				helpers.assert_eq(journal.ops, {})
				helpers.assert_eq(journal.logs, { "warn: 'click' was refused: the output channel is busy." })
			end)
		end
	end)

	helpers.it("does not run when a held modifier cannot be lifted, and gives all back", function()
		for _, key in ipairs({ "refuse", "raise" }) do
			local options = { borrow = { [29] = true, [42] = true, [56] = true } }
			options[key] = 42
			with_runner(options, function(run, journal)
				helpers.assert_eq(run("click", answering(journal, true)), false, key)
				helpers.assert_eq(journal.ops,
					{ "lift 29", "lift 42", "restore 42", "restore 29", "finish" })
				helpers.assert_eq(journal.logs,
					{ "warn: 'click' was refused: a held modifier could not be released." })
			end)
		end
	end)

	helpers.it("stops the keyboard when the channel cannot be settled", function()
		with_runner({ unsettled = true }, function(run, journal)
			helpers.assert_eq(run("click", answering(journal, true)), false)
			helpers.assert_eq(journal.stops, { "pointer action custody unresolved" })
		end)
	end)
end)
