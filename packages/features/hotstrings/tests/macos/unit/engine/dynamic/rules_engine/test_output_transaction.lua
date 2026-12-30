--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_output_transaction.lua

--- ==============================================================================
--- MODULE: Dynamic rules output
--- DESCRIPTION:
--- How an accepted rule reaches the screen: the suffix is erased, the value is
--- private in every sink, and a failure leaves the magic key to the application.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

--- A started world holding one rule whose suffix is two characters in four bytes.
local function with_rule(prepare, body)
	World.run(function(world, engine)
		if prepare then prepare(world) end
		World.start(world, engine)
		assert(engine.add_rule("éà", "mine", function() return "secret" end))
		body(world, engine)
	end)
end

--- Removes the keymap's one-call replacement, leaving the transaction API.
local function without_inject(world)
	local keymap = world.keymap
	keymap.inject_dynamic = nil
	keymap.suppress_rescan = function() world.calls[#world.calls + 1] = { name = "suppress", args = {} } end
	keymap.arm_synthetic = function(n_back, text)
		world.calls[#world.calls + 1] = { name = "arm", args = { n_back, text } }
		return "transaction"
	end
	keymap.with_synthetic_transaction = function(transaction, fn)
		assert(transaction == "transaction")
		fn()
	end
	for _, name in ipairs({ "finish_synthetic", "cancel_synthetic" }) do
		keymap[name] = function(transaction)
			world.calls[#world.calls + 1] = { name = name, args = { transaction } }
			if world.close_error then error(world.close_error, 0) end
		end
	end
end

helpers.describe("dynamic rules: output through the keymap's replacement", function()
	helpers.it("erases the suffix by characters and marks the value private", function()
		with_rule(nil, function(world)
			helpers.assert_eq(World.press(world, "éà"), "consume")
			local call = World.calls(world, "inject")[1]
			helpers.assert_eq(call[1], 2)
			helpers.assert_eq(call[2], "secret")
			helpers.assert_eq(call[3], "dynamic")
			helpers.assert_eq(call[4], true)
			helpers.assert_eq(World.calls(world, "emit_text")[1][1], "secret")
			helpers.assert_eq(world.emitted[1], "emitted")
			local logged = World.calls(world, "log_private")[1]
			helpers.assert_eq(logged[1], "éà" .. World.MAGIC)
			helpers.assert_eq(logged[2], "secret")
			helpers.assert_true(World.logged(world, "info", "injection completed"))
			helpers.assert_true(World.logged(world, "debug", "for suffix 'éà'"))
		end)
	end)

	helpers.it("types through key strokes when the expander has no emitter", function()
		with_rule(nil, function(world)
			package.loaded["hotstrings.engine.expander.utils"].emit_text = nil
			helpers.assert_eq(World.press(world, "éà"), "consume")
			helpers.assert_eq(World.calls(world, "key_strokes")[1][1], "secret")
			helpers.assert_eq(world.emitted[1], 6)
			helpers.assert_eq(world.emitted[2], "secret")
		end)
	end)

	helpers.it("leaves the key to the application when the strokes are refused", function()
		with_rule(nil, function(world)
			package.loaded["hotstrings.engine.expander.utils"].emit_text = nil
			world.strokes_answer = false
			helpers.assert_nil(World.press(world, "éà"))
			helpers.assert_true(World.logged(world, "error", "fallback text could not be dispatched"))
			helpers.assert_eq(#World.calls(world, "log_private"), 0)
		end)
	end)

	helpers.it("leaves the key when the replacement is not accepted, then recovers", function()
		with_rule(nil, function(world)
			world.inject_answer = nil
			helpers.assert_nil(World.press(world, "éà"))
			helpers.assert_true(World.logged(world, "error", "keymap rejected the dynamic replacement"))
			world.inject_answer = true
			helpers.assert_eq(World.press(world, "éà"), "consume")
		end)
	end)
end)

helpers.describe("dynamic rules: output through the synthetic transaction", function()
	helpers.it("arms, erases, types and seals one private transaction", function()
		with_rule(without_inject, function(world)
			helpers.assert_eq(World.press(world, "éà"), "consume")
			helpers.assert_eq(#World.calls(world, "suppress"), 1)
			local arm = World.calls(world, "arm")[1]
			helpers.assert_eq(arm[1], 2)
			helpers.assert_eq(arm[2], "secret")
			local strokes = World.calls(world, "key_stroke")
			helpers.assert_eq(#strokes, 2)
			helpers.assert_eq(strokes[1][1], 0)
			helpers.assert_eq(strokes[1][2], "delete")
			helpers.assert_eq(strokes[1][3], 0)
			helpers.assert_eq(World.calls(world, "emit_text")[1][1], "secret")
			local notify = World.calls(world, "notify_synthetic")[1]
			helpers.assert_eq(notify[1], "secret")
			helpers.assert_eq(notify[2], "hotstring")
			helpers.assert_eq(notify[3], 2)
			helpers.assert_eq(notify[4], "dynamic")
			helpers.assert_nil(notify[5])
			helpers.assert_eq(notify[6], true)
			helpers.assert_eq(World.calls(world, "finish_synthetic")[1][1], "transaction")
			helpers.assert_eq(#World.calls(world, "cancel_synthetic"), 0)
		end)
	end)

	helpers.it("types through key strokes without an emitter or a rescan switch", function()
		with_rule(without_inject, function(world)
			world.keymap.suppress_rescan = nil
			package.loaded["hotstrings.engine.expander.utils"].emit_text = nil
			helpers.assert_eq(World.press(world, "éà"), "consume")
			helpers.assert_eq(World.calls(world, "key_strokes")[1][1], "secret")
		end)
	end)

	helpers.it("cancels the transaction when an erase or the text fails", function()
		for _, failure in ipairs({
			{ field = "stroke_answer", value = false, expected = "Backspace could not be dispatched" },
			{ field = "emit_error", value = "emitter broke", expected = "emitter broke" },
			{ field = "strokes_answer", value = false, expected = "fallback text could not be dispatched" },
		}) do
			with_rule(without_inject, function(world)
				if failure.field == "strokes_answer" then
					package.loaded["hotstrings.engine.expander.utils"].emit_text = nil
				end
				world[failure.field] = failure.value
				helpers.assert_nil(World.press(world, "éà"))
				helpers.assert_eq(#World.calls(world, "cancel_synthetic"), 1)
				helpers.assert_eq(#World.calls(world, "finish_synthetic"), 0)
				helpers.assert_true(World.logged(world, "error", failure.expected))
			end)
		end
	end)

	helpers.it("reports a transaction that cannot be closed with both causes", function()
		with_rule(without_inject, function(world)
			world.close_error = "seal broke"
			helpers.assert_nil(World.press(world, "éà"))
			helpers.assert_true(World.logged(world, "error", "close failed: seal broke (emission: ok)"))
			world.emit_error = "emitter broke"
			helpers.assert_nil(World.press(world, "éà"))
			helpers.assert_true(World.logged(world, "error", "seal broke (emission: emitter broke)"))
		end)
	end)

	helpers.it("requires every half of the transaction API", function()
		for _, name in ipairs({ "arm_synthetic", "with_synthetic_transaction",
			"finish_synthetic", "cancel_synthetic" }) do
			with_rule(without_inject, function(world)
				world.keymap[name] = nil
				helpers.assert_nil(World.press(world, "éà"))
				helpers.assert_true(World.logged(world, "error", "requires the keymap synthetic-transaction API"))
				helpers.assert_eq(#World.calls(world, "key_stroke"), 0)
			end)
		end
	end)
end)

return true
