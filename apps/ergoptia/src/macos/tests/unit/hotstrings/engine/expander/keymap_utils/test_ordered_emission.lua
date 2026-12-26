--- tests/unit/hotstrings/engine/expander/keymap_utils/test_ordered_emission.lua

--- ==============================================================================
--- MODULE: Keymap Ordered Emission Tests
--- DESCRIPTION:
--- Everything after a paste reaches the application after the pasted text: each
--- later token waits for the handoff and settle delay, in the order written.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")

local function plan()
	return {
		Fixture.paste("one"),
		{ kind = "key", value = "tab" },
		Fixture.paste("two"),
		{ kind = "text", value = "end" },
	}
end

local function emit(tokens, options)
	local utils, world = Fixture.new(options)
	local results = table.pack(utils.emit_tokens(tokens or plan()))
	return utils, world, world.transactions[1], results
end

--- Hands the latest paste off, then lets one settle gap elapse.
local function land(world, tx, status)
	Fixture.dispatch(tx, world.batches[#world.batches], status or "dispatched")
	Fixture.tick(world, 0.081)
end

helpers.describe("keymap output: after a paste", function()
	helpers.it("sends only the first paste at once and reports the whole text", function()
		local _, world, tx, results = emit()
		helpers.assert_eq(results, { 10, "\tend", "one\ttwoend", 0.16, n = 4 })
		helpers.assert_eq(world.output, { "cmd+<v>" })
		helpers.assert_eq(world.pasted, { "one" })
		helpers.assert_eq(tx.retains[1].active, true)
		helpers.assert_eq(Fixture.armed(world, "every"), 1)
		helpers.assert_eq(Fixture.armed(world, "after"), 0)
		helpers.assert_eq(Fixture.logged(world, "done: ", "token(s) emitted"), false)
	end)

	helpers.it("waits for each handoff and settle before the next token", function()
		local _, world, tx = emit()
		Fixture.tick(world, 0.081)
		helpers.assert_eq(#world.output, 1, "no handoff yet")
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		Fixture.tick(world, 0.079)
		helpers.assert_eq(#world.output, 1, "the paste has not settled")
		Fixture.tick(world, 0.002)
		helpers.assert_eq(world.output, { "cmd+<v>", "<tab>", "cmd+<v>" })
		helpers.assert_eq(world.pasted, { "one", "two" })
		Fixture.tick(world, 0.081)
		helpers.assert_eq(#world.output, 3, "the second paste has no handoff")
		land(world, tx)
		helpers.assert_eq(world.output, { "cmd+<v>", "<tab>", "cmd+<v>", "end" })
		helpers.assert_eq(Fixture.armed(world, "every"), 0)
		helpers.assert_eq(tx.retains[1].active, false)
		helpers.assert_true(Fixture.logged(world, "done: ", "4 token(s) emitted (10 char(s))"))
	end)

	helpers.it("ignores the handoff of another batch", function()
		local _, world, tx = emit()
		Fixture.dispatch(tx, {}, "dispatched")
		Fixture.tick(world, 0.2)
		helpers.assert_eq(#world.output, 1)
	end)

	helpers.it("holds a key behind a single paste until its own tick", function()
		local _, world, tx, results = emit({ Fixture.paste("one"), { kind = "key", value = "return", pressed = true } })
		helpers.assert_eq(results[4], 0.08)
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		Fixture.tick(world, 0.081)
		helpers.assert_eq(world.output, { "cmd+<v>", "<return>" })
	end)

	helpers.it("runs the next token exactly when the paste has settled", function()
		local _, world, tx = emit({ Fixture.paste("one"), { kind = "key", value = "tab" } })
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		Fixture.tick(world, 0.08)
		helpers.assert_eq(world.output, { "cmd+<v>", "<tab>" })
		helpers.assert_eq(Fixture.logged(world, "error: "), false)
	end)

	helpers.it("emits nothing more after a failure it could not publish", function()
		local _, world, tx = emit()
		world.refuse.fail, world.refuse.cancel, world.refuse.stroke = "false", "false", "false"
		world.refuse.release = "false"
		land(world, tx)
		world.refuse.stroke = nil
		land(world, tx)
		helpers.assert_eq(world.output, { "cmd+<v>" })
	end)

	helpers.it("retires the owner of the caller's transaction after an inline refusal", function()
		local utils, world = Fixture.new()
		world.refuse.setContents, world.refuse.cancel = "false", "false"
		local tx = world.synthetic.begin("expansion", "replacement")
		local ok = pcall(world.synthetic.with_transaction, tx, function() utils.emit_tokens(plan()) end)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(tx.retains[1].active, false)
		world.refuse.setContents = nil
		Fixture.tick(world, 0.2)
		helpers.assert_eq(world.output, {})
	end)
end)

helpers.describe("keymap output: after a paste, continued", function()
	helpers.it("counts a pasted text that is not valid UTF-8", function()
		local _, _, _, results = emit({ Fixture.paste("\255\255") })
		helpers.assert_eq(results[1], 2)
	end)

	helpers.it("says how long a second paste is deferred", function()
		local _, world = emit()
		helpers.assert_true(Fixture.logged(world, "debug: ", "paste of 3 char(s) by 0.08s"))
		helpers.assert_eq(Fixture.logged(world, "debug: ", "by 0.00s"), false)
	end)

	helpers.it("types a deferred paste once another feature took the clipboard", function()
		local utils, world, tx = emit({
			Fixture.paste("one"),
			Fixture.paste("a\nb", {
				{ kind = "text", value = "a" },
				{ kind = "chord", modifiers = { "shift" }, value = "return" },
				{ kind = "text", value = "b" },
			}),
		})
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		-- The user copies, a failing output gives the clipboard up, then another
		-- feature borrows it: the deferred paste comes due without it.
		world.board.count = world.board.count + 1
		world.refuse.save = function() return nil, false end
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		world.borrowers.register("search", function() return true end)
		Fixture.tick(world, 0.2)
		helpers.assert_eq(world.output, { "cmd+<v>", "a", "shift+<return>", "b" })
	end)

	for label, status in pairs({ ["was not handed off"] = "cancelled" }) do
		helpers.it("fails the transaction when the paste " .. label, function()
			local _, world, tx = emit()
			land(world, tx, status)
			helpers.assert_eq(#world.output, 1)
			helpers.assert_true(tx.failed)
			helpers.assert_eq(tx.detail, "preceding clipboard paste was not handed off")
			helpers.assert_eq(Fixture.armed(world, "every"), 0)
			helpers.assert_eq(tx.retains[1].active, false)
			helpers.assert_true(Fixture.logged(world, "error: ", "Deferred synthetic emission failed", "not handed off"))
			helpers.assert_eq(Fixture.logged(world, "error: ", "publication failed"), false)
		end)
	end

	for name, mode in pairs({ refuses = "false", raises = "throw" }) do
		helpers.it("logs a failure publication that " .. name, function()
			local _, world, tx = emit()
			world.refuse.fail = mode
			land(world, tx, "cancelled")
			helpers.assert_true(Fixture.logged(world, "error: ", "failure publication failed",
				mode == "throw" and "fail refused" or "false"))
		end)

		helpers.it("logs a retain release that " .. name, function()
			local _, world, tx = emit({ Fixture.paste("one"), { kind = "key", value = "tab" } })
			world.refuse.release = mode
			land(world, tx)
			helpers.assert_true(Fixture.logged(world, "error: ", "Ordered synthetic transaction release failed",
				mode == "throw" and "release refused" or "false"))
		end)

		helpers.it("logs a timer stop that " .. name, function()
			local _, world, tx = emit({ Fixture.paste("one"), { kind = "key", value = "tab" } })
			world.refuse.cancel = mode
			land(world, tx)
			helpers.assert_true(Fixture.logged(world, "error: ", "Ordered emission timer cleanup remains pending",
				mode == "throw" and "cancel refused" or "false"))
			helpers.assert_eq(tx.retains[1].active, false)
			Fixture.tick(world, 0.2)
			helpers.assert_eq(#world.output, 2, "a finished owner emits nothing more")
		end)
	end
end)

helpers.describe("keymap output: after a paste, continued 2", function()
	for _, state in ipairs({ "cancelled", "failed", "completed" }) do
		helpers.it("stops quietly once the transaction is " .. state, function()
			local _, world, tx = emit()
			Fixture.dispatch(tx, world.batches[1], "dispatched")
			tx[state] = true
			world.refuse.release = "throw"
			Fixture.tick(world, 0.081)
			helpers.assert_eq(#world.output, 1)
			helpers.assert_eq(Fixture.armed(world, "every"), 0)
			helpers.assert_eq(Fixture.logged(world, "error: ", "release failed"), state ~= "cancelled")
		end)
	end

	helpers.it("fails the transaction when a later token is refused", function()
		local _, world, tx = emit()
		world.refuse.stroke = "false"
		land(world, tx)
		helpers.assert_true(tx.failed)
		helpers.assert_contains(tx.detail, "synthetic key token could not be dispatched")
		helpers.assert_eq(Fixture.armed(world, "every"), 0)
	end)

	helpers.it("fails a deferred paste that the clipboard refuses", function()
		local _, world, tx = emit()
		world.refuse.setContents = "false"
		land(world, tx)
		helpers.assert_contains(tx.detail, "deferred clipboard token paste could not be dispatched")
	end)
end)

helpers.describe("keymap output: the ordering timer and inline refusals", function()
	for name, message in pairs({
		uncommitted = "no live ordered synthetic timer",
		dead = "no live ordered synthetic timer",
		early = "ordered timer fired before commit",
		throw = "every allocation refused",
	}) do
		helpers.it("emits nothing when the ordering timer is " .. name, function()
			local utils, world = Fixture.new()
			world.refuse.every = name
			local ok, err = pcall(utils.emit_tokens, plan())
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, message)
			if name ~= "throw" then helpers.assert_eq(err:sub(1, 1) ~= "." and err:sub(1, 1) ~= "/", true) end
			helpers.assert_eq(world.output, {})
			helpers.assert_eq(world.transactions[1].retains[1].active, false)
			helpers.assert_eq(Fixture.armed(world, "every"), 0)
		end)
	end

	helpers.it("retires the ordering owner when the first paste is refused", function()
		local utils, world = Fixture.new()
		world.refuse.setContents = "false"
		local ok, err = pcall(utils.emit_tokens, plan())
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "clipboard token paste could not be dispatched")
		helpers.assert_eq(err:find("deferred", 1, true), nil)
		helpers.assert_eq(err:match("^[^\n]-:%d+: [^\n]-:%d+: "), nil, "the error is raised once")
		helpers.assert_eq(Fixture.armed(world, "every"), 0)
		helpers.assert_eq(world.transactions[1].retains[1].active, false)
	end)
end)
