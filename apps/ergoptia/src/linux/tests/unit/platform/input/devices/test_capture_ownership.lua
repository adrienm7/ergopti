--- tests/unit/platform/input/devices/test_capture_ownership.lua

--- ==============================================================================
--- MODULE: Ownership Of The Captured Input
--- DESCRIPTION:
--- A window that receives text owns the input until it says otherwise, and only
--- the page that took it may give it back. The cases follow the epochs: which
--- page may acquire, which may release, and what a guarded callback answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Gate = helpers.fresh_module("platform.input.capture_gate")

-- What is no owner, and what is no epoch.
local NO_OWNERS = { "", 5, true, {} }
local NO_EPOCHS = { -1, 1.5, "3", true, 1 / 0 }

--- A gate and the count of its transitions to blocked.
local function counted_gate()
	local count = { blocks = 0 }
	return Gate.new({ on_block = function() count.blocks = count.blocks + 1 end }), count
end

helpers.describe("capture ownership: acquiring", function()
	helpers.it("refuses what names no owner or no epoch, and blocks nothing", function()
		local gate, count = counted_gate()
		for _, owner in ipairs(NO_OWNERS) do
			helpers.assert_eq({ gate.acquire(owner, 1) }, { false }, "owner " .. tostring(owner))
		end
		helpers.assert_eq(gate.acquire(nil, 1), false)
		for _, epoch in ipairs(NO_EPOCHS) do
			helpers.assert_eq({ gate.acquire("editor", epoch) }, { false }, "epoch " .. tostring(epoch))
		end
		helpers.assert_eq(gate.blocks_text(), false)
		helpers.assert_eq(count.blocks, 0)
	end)

	helpers.it("accepts the first epoch, zero, and numbers the pages that bring none", function()
		local gate = Gate.new()
		helpers.assert_eq({ gate.acquire("editor", 0) }, { true, 0 })
		helpers.assert_eq({ gate.acquire("other") }, { true, 1 })
		helpers.assert_eq({ gate.acquire("other") }, { true, 2 })
		helpers.assert_eq({ gate.acquire("editor", 9) }, { true, 9 })
		helpers.assert_eq({ gate.acquire("other") }, { true, 10 }, "never below an epoch a page brought")
		helpers.assert_eq({ gate.acquire("editor", 9) }, { true, 9 })
		helpers.assert_eq({ gate.acquire("third", 4) }, { true, 4 }, "each owner has its own epochs")
		helpers.assert_eq({ gate.acquire("other") }, { true, 11 }, "a lower epoch elsewhere takes nothing back")
	end)

	helpers.it("refuses a page older than the last one, even once that one is gone", function()
		local gate = Gate.new()
		gate.acquire("editor", 5)
		helpers.assert_eq({ gate.acquire("editor", 4) }, { false }, "the current page keeps the input")
		helpers.assert_true(gate.release("editor", 5))
		helpers.assert_eq({ gate.acquire("editor", 4) }, { false }, "a late event of an old page takes nothing")
		helpers.assert_eq(gate.blocks_text(), false)
		helpers.assert_eq({ gate.acquire("editor", 5) }, { true, 5 }, "the same page may focus again")
	end)

	helpers.it("announces the block once until every owner is gone", function()
		local gate, count = counted_gate()
		gate.acquire("editor", 1)
		gate.acquire("editor", 2)
		gate.acquire("other", 1)
		helpers.assert_eq(count.blocks, 1, "one transition for three acquisitions")
		gate.release("editor", 2)
		helpers.assert_true(gate.blocks_text(), "the other window still owns the input")
		gate.release("other", 1)
		helpers.assert_eq(gate.blocks_text(), false)
		gate.acquire("other", 2)
		helpers.assert_eq(count.blocks, 2, "a new block is announced again")
	end)
end)

helpers.describe("capture ownership: releasing", function()
	helpers.it("refuses what names no owner or no epoch, and frees nothing", function()
		local gate = Gate.new()
		gate.acquire("editor", 3)
		for _, owner in ipairs(NO_OWNERS) do
			helpers.assert_eq(gate.release(owner), false, "owner " .. tostring(owner))
		end
		for _, epoch in ipairs(NO_EPOCHS) do
			helpers.assert_eq(gate.release("editor", epoch), false, "epoch " .. tostring(epoch))
		end
		helpers.assert_true(gate.blocks_text())
	end)

	helpers.it("frees the page in place, by its epoch or as a whole", function()
		local gate = Gate.new()
		gate.acquire("editor", 3)
		helpers.assert_eq(gate.release("editor", 4), false, "a page that never acquired frees nothing")
		helpers.assert_true(gate.blocks_text())
		helpers.assert_eq(gate.release("editor", 3), true)
		gate.acquire("editor", 4)
		helpers.assert_eq(gate.release("editor"), true, "a lifecycle reset needs no epoch")
		helpers.assert_eq(gate.blocks_text(), false)
	end)

	helpers.it("answers a repeated release by whether it is the last page's", function()
		local gate = Gate.new()
		helpers.assert_eq(gate.release("editor", 7), true, "an owner never seen has nothing to free")
		helpers.assert_eq(gate.release("editor"), true)
		gate.acquire("editor", 3)
		gate.release("editor", 3)
		helpers.assert_eq(gate.release("editor", 3), true, "the same release again")
		helpers.assert_eq(gate.release("editor"), true, "a reset of a free owner")
		helpers.assert_eq(gate.release("editor", 2), false, "a stale page")
	end)

	helpers.it("remembers the epochs of the owners a shutdown freed", function()
		local gate = Gate.new()
		gate.acquire("editor", 3)
		gate.release_all()
		helpers.assert_eq(gate.blocks_text(), false)
		helpers.assert_eq({ gate.acquire("editor", 2) }, { false })
	end)
end)

helpers.describe("capture ownership: guarded callbacks", function()
	helpers.it("pass their arguments and answers through while the input is free", function()
		local gate = Gate.new()
		local guarded = gate.guard(function(...) return select("#", ...), ... end)
		helpers.assert_eq({ guarded("x", 45) }, { 2, "x", 45 })
	end)

	helpers.it("answer nothing and say why while it is owned", function()
		local gate, heard = Gate.new(), nil
		local plain = gate.guard(function() return "ran" end)
		local noted = gate.guard(function() return "ran" end, function(...) heard = { ... } end)
		gate.acquire("editor", 1)
		for _, guarded in ipairs({ plain, noted }) do
			local answer, reason = guarded("x", 45)
			helpers.assert_eq(answer, nil)
			helpers.assert_eq(reason, "input capture blocked")
		end
		helpers.assert_eq(heard, { "x", 45 }, "the bookkeeping gets the same arguments")
	end)

	helpers.it("are refused when they are no functions, naming which", function()
		local gate = Gate.new()
		local refusals = {
			{ "on_block", function() return Gate.new({ on_block = true }) end },
			{ "callback", function() return gate.guard(nil) end },
			{ "callback", function() return gate.guard("text") end },
			{ "on_blocked", function() return gate.guard(print, true) end },
		}
		for _, refusal in ipairs(refusals) do
			local accepted, failure = pcall(refusal[2])
			helpers.assert_eq(accepted, false, refusal[1])
			helpers.assert_contains(failure, refusal[1] .. " must be a function")
		end
		helpers.assert_eq(Gate.new("no options").blocks_text(), false, "options that are none are ignored")
	end)
end)
