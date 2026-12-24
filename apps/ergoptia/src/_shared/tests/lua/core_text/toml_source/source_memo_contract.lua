--- _shared/tests/lua/core_text/toml_source/source_memo_contract.lua

--- ==============================================================================
--- MODULE: TOML Source Memo Contract
--- DESCRIPTION:
--- Pins toml_codec/source_memo.lua on both Lua runners: which texts are built
--- again and what each caller receives.
--- ==============================================================================

local M = {}

local MEMO_MODULE = "core.text.engine.toml_codec.source_memo"

--- A memo and a build function counting its runs per text.
--- @param capacity number Texts kept.
--- @return function fetch
--- @return table builds Runs per text.
local function counted(capacity)
	local memo, builds = require(MEMO_MODULE).new(capacity), {}
	local function fetch(content, variant)
		return memo.fetch(content, variant or false, function()
			builds[content] = (builds[content] or 0) + 1
			return { text = content, variant = variant or false }
		end)
	end
	return fetch, builds, memo
end

--- Registers the capacity and which texts keep a slot.
--- @param helpers table Driver test API.
local function register_slots(helpers)
	local SourceMemo = require(MEMO_MODULE)

	helpers.describe("TOML source memo: slots", function()
		helpers.it("(toml-source-support) a memo capacity is a positive integer", function()
			for _, capacity in ipairs({ 0, -1, 1.5, "2", false }) do
				local ok, failure = pcall(SourceMemo.new, capacity)
				helpers.assert_eq(ok, false, tostring(capacity))
				helpers.assert_contains(tostring(failure), "capacity must be a positive integer")
			end
			local ok, failure = pcall(SourceMemo.new)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "capacity must be a positive integer")
			helpers.assert_eq(type(SourceMemo.new(1).fetch), "function")
		end)

		helpers.it("(toml-source-support) a text and variant are built once", function()
			local fetch, builds = counted(8)
			helpers.assert_eq(fetch("a"), { text = "a", variant = false })
			helpers.assert_eq(fetch("a"), { text = "a", variant = false })
			helpers.assert_eq(builds.a, 1)
			helpers.assert_eq(fetch("b").text, "b", "another text is its own entry")
			helpers.assert_eq(fetch("a", "other").variant, "other", "another variant is its own entry")
			helpers.assert_eq(fetch("a").variant, false)
			helpers.assert_eq(fetch("a", "other").variant, "other")
			helpers.assert_eq(builds.a, 2)
			helpers.assert_eq(builds.b, 1)
		end)

		helpers.it("(toml-source-support) keeps the newest texts, up to its capacity", function()
			local fetch, builds = counted(2)
			fetch("a"); fetch("b")
			fetch("a") -- now newer than b
			fetch("c") -- drops b
			fetch("a"); fetch("c")
			helpers.assert_eq(builds, { a = 1, b = 1, c = 1 })
			fetch("b") -- drops a
			helpers.assert_eq(builds.b, 2)
			fetch("c")
			helpers.assert_eq(builds.c, 1)
			fetch("a")
			helpers.assert_eq(builds.a, 2)

			local one, single = counted(1)
			one("a"); one("a"); one("b"); one("a")
			helpers.assert_eq(single, { a = 2, b = 1 })
		end)
	end)
end

--- Registers what a caller receives.
--- @param helpers table Driver test API.
local function register_results(helpers)
	local SourceMemo = require(MEMO_MODULE)

	helpers.describe("TOML source memo: results", function()
		helpers.it("(toml-source-support) a refusal returns its detail and is built again", function()
			local memo, runs = SourceMemo.new(1), 0
			memo.fetch("kept", false, function() return "value" end)
			local function refuse() runs = runs + 1; return nil, "line 3" end
			for _ = 1, 2 do
				local value, detail = memo.fetch("bad", false, refuse)
				helpers.assert_nil(value)
				helpers.assert_eq(detail, "line 3")
			end
			helpers.assert_eq(runs, 2)
			helpers.assert_eq(memo.fetch("kept", false, function() return "rebuilt" end), "value",
				"a refusal takes no slot")
		end)

		helpers.it("(toml-source-support) false is a result, not a refusal", function()
			local memo, runs = SourceMemo.new(1), 0
			local function build() runs = runs + 1; return false, "ignored" end
			helpers.assert_eq(memo.fetch("a", false, build), false)
			helpers.assert_eq(memo.fetch("a", false, build), false)
			helpers.assert_eq(runs, 1)
			helpers.assert_eq(select("#", memo.fetch("a", false, build)), 1)
		end)

		helpers.it("(toml-source-support) every caller gets its own copy of the whole graph", function()
			local memo = SourceMemo.new(1)
			local shared, key = { "s" }, { "k" }
			local built = { left = shared, right = shared, receipts = { [key] = "r" }, key = key }
			built.self = built
			local function build() return built end
			local first = memo.fetch("a", false, build)
			local second = memo.fetch("a", false, build)
			for _, copy in ipairs({ first, second }) do
				helpers.assert_true(copy ~= built and copy.left ~= shared and copy.key ~= key, "a private copy")
				helpers.assert_true(copy.left == copy.right, "shared tables stay shared")
				helpers.assert_true(copy.self == copy, "a cycle stays a cycle")
				helpers.assert_eq(copy.receipts[copy.key], "r", "a receipt keyed by a table names the copy's table")
				helpers.assert_eq(copy.left, { "s" })
				helpers.assert_eq(copy.key, { "k" })
			end
			helpers.assert_true(first ~= second and first.left ~= second.left)
			first.left[1] = "changed"
			helpers.assert_eq(second.left[1], "s")
			helpers.assert_eq(memo.fetch("a", false, build).left[1], "s")
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_slots(helpers)
	register_results(helpers)
end

return M
