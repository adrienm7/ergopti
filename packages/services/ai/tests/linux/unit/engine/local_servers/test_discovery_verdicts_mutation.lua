--- tests/unit/ai/engine/local_servers/test_discovery_verdicts_mutation.lua

--- ==============================================================================
--- MODULE: Local Discovery Verdicts
--- DESCRIPTION:
--- Pins response classification, the published change flag and the shared
--- address merge of ai.engine.local_servers.discovery.
--- ==============================================================================

local helpers = require("tests.helpers")
local Discovery = require("ai.engine.local_servers.discovery")

local URL = "http://127.0.0.1:8000/v1"

--- Builds a models response.
--- @param ids table Model ids.
--- @param owner string|nil owned_by of every model.
--- @return table
local function up(ids, owner)
	local rows = {}
	for _, id in ipairs(ids) do
		rows[#rows + 1] = ('{"id":"%s","owned_by":"%s"}'):format(id, owner or "none")
	end
	return { ok = true, status = 200, body = '{"data":[' .. table.concat(rows, ",") .. "]}" }
end

local DOWN = { ok = false, status = 0, body = "" }
local KEY = { ok = false, status = 401, body = "" }

--- Builds a controller and a helper running one immediately answered sweep.
--- @param order table
--- @param identities table|nil
--- @return table controller
--- @return function sweep (answers, urls) -> changed flag reported to the caller.
local function world(order, identities)
	local controller = Discovery.new({ order = order, identities = identities,
		clock = function() return 0 end, max_age = function() return 10 end })
	local function sweep(answers, urls, sequence)
		local targets, changed = {}, nil
		for _, id in ipairs(sequence or order) do
			if answers[id] then targets[#targets + 1] = { id = id, base_url = urls and urls[id] or URL } end
		end
		controller.sweep(targets, function(target, settle)
			settle(answers[target.id])
			return true
		end, function(value) changed = value end)
		return changed
	end
	return controller, sweep
end

--- Declares rows a and b (and c) as one shared address group fingerprinted by owner.
--- @return table
local function shared()
	local group = { "a", "b", "c" }
	local identities = {}
	for _, id in ipairs(group) do
		identities[id] = { group = group, rule = { model_field = "owned_by", equals = id } }
	end
	return identities
end





-- =====================================
-- =====================================
-- ======= 1/ Classification ===========
-- =====================================
-- =====================================

helpers.describe("local discovery classification", function()
	helpers.it("exports the four status words", function()
		helpers.assert_eq({ Discovery.STATUS_UP, Discovery.STATUS_NEEDS_KEY, Discovery.STATUS_DOWN,
			Discovery.STATUS_UNAVAILABLE }, { "up", "needs_key", "down", "unavailable" })
	end)

	helpers.it("classifies each response shape", function()
		local probe = { ok = false, status = 0, probe_error = true }
		local cases = {
			{ nil, "down" }, { "x", "down" }, { { status = 401 }, "needs_key" }, { { status = 403 }, "needs_key" },
			{ { ok = true, status = "401" }, "needs_key" }, { { status = 402 }, "down" },
			{ { status = 404 }, "down" }, { probe, "unavailable" },
			{ { ok = false, status = 0 }, "down" },
			{ { ok = false, status = 0, probe_error = 1 }, "down" },
			{ { ok = false, status = "0", probe_error = true }, "down" },
			{ { ok = false, status = 500, probe_error = true }, "down" },
			{ { status = 0, probe_error = true }, "down" },
			{ { ok = 1, status = 200, body = '{"data":[]}' }, "down" },
			{ { ok = true, status = 201, body = '{"data":[]}' }, "down" },
			{ { ok = true, status = 200, body = "nope" }, "down" },
		}
		for index, case in ipairs(cases) do
			local status, models = Discovery.classify(case[1])
			helpers.assert_eq(status, case[2], "case " .. index)
			helpers.assert_eq(models, nil, "case " .. index)
		end
	end)

	helpers.it("returns the served models of an up server", function()
		local status, models = Discovery.classify(up({ "m", "n" }))
		helpers.assert_eq(status, "up")
		helpers.assert_eq(models, { "m", "n" })
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Change detection =========
-- =====================================
-- =====================================

helpers.describe("local discovery change flag", function()
	helpers.it("reports a change for the first verdict and not for a repeat", function()
		local _, sweep = world({ "a" })
		helpers.assert_eq(sweep({ a = up({ "m" }) }), true)
		helpers.assert_eq(sweep({ a = up({ "m" }) }), false)
	end)

	helpers.it("reports nothing for a row that never had a verdict", function()
		local _, sweep = world({ "a", "silent" })
		sweep({ a = DOWN })
		helpers.assert_eq(sweep({ a = DOWN }), false)
	end)

	helpers.it("reports a verdict that disappears", function()
		local _, sweep = world({ "a", "b" })
		sweep({ a = DOWN, b = DOWN })
		helpers.assert_eq(sweep({ a = DOWN }), true)
	end)

	helpers.it("reports a status, address, count or model change", function()
		local _, sweep = world({ "a" })
		sweep({ a = DOWN })
		helpers.assert_eq(sweep({ a = KEY }), true, "status")
		helpers.assert_eq(sweep({ a = KEY }, { a = "http://127.0.0.1:1/v1" }), true, "address")
		sweep({ a = up({ "m" }) })
		helpers.assert_eq(sweep({ a = up({ "m", "n" }) }), true, "more models")
		helpers.assert_eq(sweep({ a = up({ "m" }) }), true, "fewer models")
		helpers.assert_eq(sweep({ a = up({ "z" }) }), true, "renamed model")
		sweep({ a = up({ "m", "n" }) })
		helpers.assert_eq(sweep({ a = up({ "m", "o" }) }), true, "second model renamed")
	end)

	helpers.it("reports a change of the answering server name alone", function()
		local controller, sweep = world({ "a" }, shared())
		sweep({ a = up({ "m" }, "b") })
		helpers.assert_eq(controller.result("a").server, "b")
		helpers.assert_eq(sweep({ a = up({ "m" }, "a") }), true)
		helpers.assert_eq(controller.result("a").server, nil)
		helpers.assert_eq(sweep({ a = up({ "m" }, "c") }), true)
		helpers.assert_eq(controller.result("a").server, "c")
	end)

	helpers.it("reports a change of the shadowing row alone", function()
		local controller, sweep = world({ "a", "b" }, shared())
		sweep({ a = up({ "m" }), b = up({ "m" }) })
		helpers.assert_eq(controller.result("b").shadowed_by, "a")
		helpers.assert_eq(sweep({ a = up({ "m" }), b = DOWN }), true)
		helpers.assert_eq(controller.result("b").shadowed_by, nil)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Shared addresses =========
-- =====================================
-- =====================================

helpers.describe("local discovery shared address merge", function()
	local function results(controller, ids)
		local out = {}
		for _, id in ipairs(ids) do out[id] = controller.result(id) end
		return out
	end

	helpers.it("keeps every row without identities", function()
		local controller, sweep = world({ "a", "b" })
		sweep({ a = up({ "m" }, "b"), b = up({ "m" }, "b") })
		helpers.assert_eq(controller.detected(), { "a", "b" })
	end)

	helpers.it("shadows the others with the exact down verdict, in controller order", function()
		local controller, sweep = world({ "a", "b", "c" }, shared())
		sweep({ a = KEY, b = KEY, c = KEY }, nil, { "c", "b", "a" })
		helpers.assert_eq(results(controller, { "a", "b", "c" }), {
			a = { status = "needs_key", base_url = URL, models = {} },
			b = { status = "down", base_url = URL, models = {}, shadowed_by = "a" },
			c = { status = "down", base_url = URL, models = {}, shadowed_by = "a" },
		})
	end)

	helpers.it("lets the fingerprinted member win without renaming it", function()
		local controller, sweep = world({ "a", "b" }, shared())
		sweep({ a = up({ "m" }, "b"), b = up({ "m" }, "b") })
		helpers.assert_eq(results(controller, { "a", "b" }), {
			a = { status = "down", base_url = URL, models = {}, shadowed_by = "b" },
			b = { status = "up", base_url = URL, models = { "m" } },
		})
	end)

	helpers.it("takes the first member's fingerprint when two disagree", function()
		local controller, sweep = world({ "a", "b" }, shared())
		sweep({ a = up({ "m" }, "b"), b = up({ "m" }, "a") })
		helpers.assert_eq(controller.detected(), { "b" })
	end)

	helpers.it("uses a later member's fingerprint when the first names none", function()
		local controller, sweep = world({ "a", "b" }, shared())
		sweep({ a = KEY, b = up({ "m" }, "b") })
		helpers.assert_eq(controller.detected(), { "b" })
	end)

	helpers.it("names the winner after a row that did not answer", function()
		local controller, sweep = world({ "a", "b" }, shared())
		sweep({ a = up({ "m" }, "c"), b = DOWN })
		helpers.assert_eq(controller.result("a").server, "c")
		helpers.assert_eq(controller.result("b"), { status = "down", base_url = URL, models = {} })
	end)

	helpers.it("never merges a down row or rows of different addresses", function()
		local controller, sweep = world({ "a", "b" }, shared())
		sweep({ a = DOWN, b = up({ "m" }) })
		helpers.assert_eq(controller.detected(), { "b" })
		helpers.assert_eq(controller.result("a").shadowed_by, nil)
		sweep({ a = up({ "m" }), b = up({ "m" }) }, { a = "http://127.0.0.1:1/v1" })
		helpers.assert_eq(controller.detected(), { "a", "b" })
	end)

	helpers.it("merges each shared address separately and leaves unshared rows", function()
		local identities = shared()
		local other = { "x", "y" }
		identities.x = { group = other }
		identities.y = { group = other }
		local controller, sweep = world({ "a", "b", "x", "y", "lone" }, identities)
		sweep({ a = KEY, b = KEY, x = KEY, y = KEY, lone = KEY })
		helpers.assert_eq(controller.detected(), { "a", "x", "lone" })
		helpers.assert_eq(controller.result("y").shadowed_by, "x")
		helpers.assert_eq(controller.result("b").shadowed_by, "a")
	end)
end)
