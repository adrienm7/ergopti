--- tests/unit/hotstrings/engine/injector/test_injector_a_channel.lua

--- ==============================================================================
--- MODULE: Output Channel Answers
--- DESCRIPTION:
--- What the injector answers and logs when it forwards a raw report, opens its
--- channel or retires it, on each way a channel can be missing or refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_a_world")

local ERROR = "error hotstrings.engine.injector "

local function said(w, text)
	helpers.assert_true(World.logged(w, ERROR .. text) ~= nil, "logged: " .. text)
end

helpers.describe("injector: raw reports", function()
	helpers.it("refuses a key that is not two numbers, on an open channel", function()
		World.with(nil, function(w, injector)
			helpers.assert_eq(injector.emit_key("30", 1), false)
			helpers.assert_eq(injector.emit_key(30, nil), false)
			helpers.assert_eq(w.events, {})
			said(w, "emit_key(): invalid arguments — code=30 value=1.")
		end)
	end)

	helpers.it("says why a key cannot be put back", function()
		World.with({ bare = true }, function(w, injector)
			helpers.assert_eq(injector.emit_key(30, 1), false)
			said(w, "emit_key(value 1): no uinput channel — the event cannot be put back.")
		end)
	end)

	helpers.it("forwards a relative report and answers as the channel did", function()
		World.with(nil, function(w, injector)
			w.channel.emit_relative = function(axis, value) return axis .. "/" .. value end
			helpers.assert_eq(injector.emit_relative(8, -1), "8/-1")
			helpers.assert_eq(World.logged(w, "emit_relative"), nil)
		end)
	end)

	for _, case in ipairs({
		{ "no channel", function(_, injector) injector._set_uinput(nil) end },
		{ "a closed channel", function(w) w.open = false; w.channel.emit_relative = function() return true end end },
		{ "a keyboard-only channel", function() end },
		{ "a pointer port that is no function", function(w)
			w.channel.emit_relative = setmetatable({}, { __call = function() return true end })
		end },
	}) do
		helpers.it("refuses a relative report with " .. case[1], function()
			World.with(nil, function(w, injector)
				case[2](w, injector)
				helpers.assert_eq(injector.emit_relative(8, 1), false)
				said(w, "emit_relative(8:1): no uinput channel — the report cannot be put back.")
			end)
		end)
	end

	helpers.it("answers the pointer's own release", function()
		World.with(nil, function(w, injector)
			local released = 0
			w.channel.release_pointer = function() released = released + 1; return false end
			helpers.assert_eq(injector.release_pointer(), false)
			helpers.assert_eq(released, 1)
		end)
	end)

	for _, case in ipairs({
		{ "without a channel", function(_, injector) injector._set_uinput(nil) end },
		{ "without a pointer", function() end },
		{ "with a port that is no function", function(w)
			w.channel.release_pointer = setmetatable({}, { __call = function() return false end })
		end },
	}) do
		helpers.it("has nothing to release " .. case[1], function()
			World.with(nil, function(w, injector)
				case[2](w, injector)
				helpers.assert_eq(injector.release_pointer(), true)
			end)
		end)
	end
end)

--- A writer module answering what the case asks, counting opens and closes.
local function writer(answers)
	local port = { opened = 0, closed = 0 }
	port.is_available = function() return answers.available end
	port.open = function() port.opened = port.opened + 1; return answers.open end
	port.close = function() port.closed = port.closed + 1; return true end
	return port
end

--- Opens the fast channel over `port`, with `attaches` as the Broker's answer.
local function open_with(port, attaches, body)
	World.with({ bare = true, ports = { ["platform.input.uinput_writer"] = port } }, function(w, injector)
		w.attaches = attaches
		local asked, answer = pcall(injector.open_fast_channel)
		helpers.assert_eq(asked, true)
		body(w, injector, answer)
	end)
end

helpers.describe("injector: opening the channel", function()
	for _, case in ipairs({ { "cannot be loaded", false }, { "is no module", "absent" } }) do
		helpers.it("refuses a writer that " .. case[1], function()
			open_with(case[2], true, function(w, _, answer)
				helpers.assert_eq(answer, false)
				said(w, "uinput_writer unavailable — there is no way to emit keys.")
			end)
		end)
	end

	for _, case in ipairs({
		{ { available = false, open = true }, true, 0, 0,
			"No uinput channel on this system — /dev/uinput needs the uinput group" },
		{ { available = true, open = false }, true, 1, 0,
			"uinput channel could not be opened — check /dev/uinput permissions." },
		{ { available = true, open = true }, false, 1, 1, "The acknowledged output channel could not be reserved." },
	}) do
		helpers.it("refuses and says: " .. case[5], function()
			local port = writer(case[1])
			open_with(port, case[2], function(w, _, answer)
				helpers.assert_eq(answer, false)
				helpers.assert_eq({ port.opened, port.closed }, { case[3], case[4] })
				said(w, case[5])
			end)
		end)
	end

	helpers.it("announces the channel it opened and hands out its owner", function()
		local port = writer({ available = true, open = true })
		open_with(port, true, function(w, injector, answer)
			helpers.assert_eq(answer, true)
			helpers.assert_true(World.logged(w,
				"success hotstrings.engine.injector Non-forking uinput channel open.") ~= nil)
			helpers.assert_eq(injector.output_broker(), nil)
			local owner = World.broker(w)
			helpers.assert_true(injector.output_broker() == owner)
		end)
	end)

	helpers.it("has no owner without a channel", function()
		World.with({ bare = true }, function(w, injector)
			World.broker(w)
			helpers.assert_eq(injector.output_broker(), nil)
		end)
	end)
end)

--- Closes a brokered channel whose close answers `closed`.
local function retire(closed, open, debt)
	local answer, detached, logged
	World.with(nil, function(w, injector)
		World.broker(w)
		w.channel.close = function() return closed end
		w.open = open
		w.channel.has_output_debt = function() return debt end
		answer = injector.close_fast_channel()
		detached = w.calls.detach or 0
		logged = World.logged(w, ERROR .. "Output channel retirement remains unacknowledged.") ~= nil
	end)
	return { answer, detached, logged }
end

helpers.describe("injector: retiring a brokered channel", function()
	helpers.it("detaches an acknowledged close", function()
		helpers.assert_eq(retire(true, true, true), { true, 1, false })
	end)

	helpers.it("accepts a refused close of a channel already gone without debt", function()
		helpers.assert_eq(retire(false, false, false), { true, 1, false })
	end)

	helpers.it("keeps a gone channel that still owes releases", function()
		helpers.assert_eq(retire(false, false, true), { false, 0, true })
	end)

	helpers.it("keeps a channel still open after a refused close", function()
		helpers.assert_eq(retire(false, true, false), { false, 0, true })
	end)
end)
