--- tests/unit/platform/input/synthetic_input/records/test_foreign_handles.lua

--- ==============================================================================
--- MODULE: Synthetic Input Foreign Handles
--- DESCRIPTION:
--- Every call that takes a transaction or a batch names a foreign one as such,
--- before it reads or changes any field of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- A table that refuses to be read beyond its missing marker.
local function foreign()
	return setmetatable({}, { __index = function(_, field)
		if field ~= "_marker" then error("read the foreign field " .. field, 0) end
	end, __newindex = function(_, field) error("changed the foreign field " .. field, 0) end })
end

--- Every call refuses the handle, by the same name.
local function assert_named(synthetic, reason, calls)
	for name, arguments in pairs(calls) do
		local ok, err = pcall(synthetic[name], foreign(), table.unpack(arguments))
		assert_eq(ok, false, name)
		helpers.assert_true(tostring(err):find(reason, 1, true) ~= nil, name .. " names it, got: " .. tostring(err))
	end
end

helpers.describe("synthetic input: foreign handles", function()
	helpers.it("are no transaction to any call that takes one", function()
		World.run(nil, function(synthetic)
			local nothing = function() end
			assert_named(synthetic, "invalid transaction", { begin_callback = {}, begin_batch = {}, retain = {},
				release = { {} }, on_dispatched = { nothing }, on_complete = { nothing }, seal = {}, cancel = {},
				fail = { "why" }, with_transaction = { nothing }, prepare_collected_paced = { 1, 20000, {} } })
		end)
	end)

	helpers.it("are no batch to any call that takes one", function()
		World.run(nil, function(synthetic)
			assert_named(synthetic, "invalid batch", { discard_batch = {}, keyStroke = { {}, "a" },
				loopbackKeyStroke = { {}, "f16" }, keyStrokes = { "a" }, finish_callback = { true }, dispatch = {} })
		end)
	end)
end)

helpers.describe("synthetic input: the ledger of older sessions", function()
	helpers.it("refuses a size that keeps nothing, and works from one", function()
		World.run(nil, function(synthetic)
			local pair = synthetic.begin("unit", "action")
			local batch = synthetic.begin_callback(pair)
			synthetic.keyStroke(batch, {}, "a")
			local tag = World.tag_of(batch.events[1])
			-- One reservation block earlier: a key an older session typed.
			local older = tag - (1 << 21)
			for _, limit in ipairs({ 0, -1, 0.5 }) do
				synthetic.STALE_CONTEXT_DEDUPE_LIMIT = limit
				local ok, err = pcall(synthetic.claim_tag, older, "keymap")
				assert_eq(ok, false, "limit " .. limit)
				helpers.assert_true(tostring(err):find("must be positive", 1, true) ~= nil, "limit " .. limit .. " is named")
			end
			synthetic.STALE_CONTEXT_DEDUPE_LIMIT = 1
			for round = 1, 3 do
				synthetic.claim_tag(older - round, "keymap")
				synthetic.claim_tag(older - round, "llm")
				assert_eq(synthetic.stats().action_handoffs, round, "each older key counts once")
			end
			assert_eq(synthetic.stats().stale_context_tags, 1)
		end)
	end)
end)
