--- tests/unit/ai/engine/local_servers/test_remaining_edges_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Remaining Edges
--- DESCRIPTION:
--- Superseded discovery sweeps, catalogue rows at their limits, address flags,
--- template refusals and what a finished bootstrap budget lets go of.
--- ==============================================================================

local helpers = require("tests.helpers")

local Budget = require("ai.engine.bootstrap.budget")
local Capabilities = require("ai.engine.local_servers.model_capabilities")
local Catalogue = require("ai.engine.local_servers.model_catalogue")
local Discovery = require("ai.engine.local_servers.discovery")
local Ports = require("ai.engine.local_servers.ports_core")
local Template = require("ai.engine.api.url_template")

local UP = { ok = true, status = 200, body = '{"data":[{"id":"m"}]}' }





-- ==============================
-- ==============================
-- ======= 1/ Discovery =========
-- ==============================
-- ==============================

local function world()
	local w = { clock = 100, errors = {}, published = 0, settles = {} }
	w.controller = Discovery.new({ order = { "a" },
		clock = function() return w.clock end, max_age = function() return 10 end,
		on_error = function(kind) w.errors[#w.errors + 1] = kind end })
	function w.sweep(on_done)
		return w.controller.sweep({ { id = "a", base_url = "u" } }, function(_, settle)
			w.settles[#w.settles + 1] = settle
			return true
		end, on_done)
	end
	return w
end

helpers.describe("discovery supersessions", function()
	local supersessions = {
		invalidated = function(c) c.invalidate() end,
		["given a new view"] = function(c) c.set_order({ "a", "b" }) end,
		["paused and resumed"] = function(c) c.pause() c.resume() end,
		["rebound while paused"] = function(c) c.pause() c.set_order({ "a", "b" }) c.resume() end,
	}
	for label, supersede in pairs(supersessions) do
		helpers.it("never publishes a sweep started before it was " .. label, function()
			local w = world()
			local done = 0
			w.sweep(function() done = done + 1 end)
			supersede(w.controller)
			w.sweep()
			-- The older sweep answers last-started first: only the newer one counts
			w.settles[1](UP)
			helpers.assert_eq(w.controller.result("a"), nil)
			helpers.assert_eq(done, 0)
		end)
	end

	helpers.it("ignores an old answer after a view change made while paused", function()
		local w = world()
		w.sweep()
		w.controller.pause()
		w.controller.set_order({ "a", "b" })
		w.settles[1](UP)
		helpers.assert_eq(w.controller.result("a"), nil)
	end)

	helpers.it("drops a superseded sweep that settles first", function()
		local w = world()
		w.sweep()
		w.sweep()
		w.settles[1](UP)
		helpers.assert_eq(w.controller.result("a"), nil)
		helpers.assert_eq(w.controller.is_sweeping(), true)
	end)

	helpers.it("reports nothing for a published sweep without a hook or a raising caller", function()
		local w = world()
		w.sweep(function() end)
		w.settles[1](UP)
		helpers.assert_eq(w.errors, {})
	end)

	helpers.it("holds nothing when a pause follows a write made while running", function()
		local w = world()
		w.sweep()
		w.settles[1](UP)
		w.controller.invalidate()
		w.controller.pause()
		helpers.assert_eq(w.controller.is_held(), false)
	end)

	helpers.it("keeps the age its verdicts had at the pause", function()
		local w = world()
		w.sweep()
		w.settles[1](UP)
		w.clock = 104
		w.controller.pause()
		w.clock = 500
		w.controller.resume()
		w.clock = 505
		helpers.assert_eq(w.controller.is_stale(), false)
		w.clock = 506
		helpers.assert_eq(w.controller.is_stale(), true)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Catalogues ==========
-- ================================
-- ================================

local function rows(model)
	return Catalogue.build({ { families = { { models = { model } } } } }, "ollama")
end

helpers.describe("catalogue rows at their limits", function()
	helpers.it("compares a value that is no name as empty", function()
		helpers.assert_eq(Catalogue.normalise_name(5), "")
	end)

	helpers.it("reads the unit letter anywhere in a parameter count", function()
		helpers.assert_eq(Catalogue.parse_billions("M500"), 0.5)
		helpers.assert_eq(Catalogue.parse_billions("B500M"), 500)
	end)

	helpers.it("names nothing for a model that is no table", function()
		helpers.assert_eq(Catalogue.runtime_name(5, "ollama"), nil)
	end)

	helpers.it("calls a model a mixture only for a smaller positive active count", function()
		local function mixture(active)
			return rows({ name = "m", parameters = { total = "8B", active = active },
				urls = { ollama = "https://ollama.com/library/m" } }).models[1]
		end
		helpers.assert_eq(mixture("500M").is_moe, true)
		helpers.assert_eq(mixture("0").is_moe, false)
	end)

	helpers.it("skips a listed item that is no object", function()
		local listing, key = next(Capabilities.LISTINGS)
		helpers.assert_eq(Capabilities.parse(listing, { [key] = { 5 } }), {})
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Ports And Template =======
-- =====================================
-- =====================================

helpers.describe("address flags and templates", function()
	helpers.it("reads the address a flag is followed by", function()
		local descriptor = assert(Ports.descriptor("srv", { process_names = { "srv" }, address_flags = { "--address" } }))
		local found = Ports.resolve("srv", descriptor, "http://127.0.0.1:1234/v1",
			{ { pid = 1, command = "srv --address 127.0.0.1:5001" } }, { os = "linux", home = "/home/u" })
		helpers.assert_eq(found.port, 5001)
	end)

	helpers.it("blames the caller of a refused expansion", function()
		for _, arguments in ipairs({ { 5, {} }, { "a", "x" }, { "a}", {} } }) do
			local ok, reason = pcall(function() Template.expand(arguments[1], arguments[2]) end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(reason:match("test_remaining_edges_mutation%.lua:%d+: api_url_template") ~= nil, reason)
		end
	end)

	helpers.it("refuses a host suffix that starts with two dots", function()
		helpers.assert_eq(Template.optional_problem({ field = "f", template = "https://{f}",
			host_suffix = "..example.com" }), "no host suffix")
	end)
end)





-- =============================
-- =============================
-- ======= 4/ The Budget =======
-- =============================
-- =============================

--- @param ending function ending(owner, expire) ends the budget.
--- @return boolean released Whether the cancellation listener was let go.
local function releases_listener(ending)
	local expire
	local timer = { is_settled = function() return true end, cancel = function() return true end,
		on_settled = function() return true end }
	local owner, capability = Budget.new(10, { now_ms = function() return 0 end,
		after = function(_, fire) expire = fire return timer end })
	local weak = setmetatable({}, { __mode = "v" })
	do
		local held = {}
		weak[1] = held
		capability.on_cancel(function() return held end)
	end
	ending(owner, expire)
	collectgarbage("collect")
	collectgarbage("collect")
	-- The budget itself stays referenced, so only its own release frees the listener
	helpers.assert_true(owner ~= nil and capability ~= nil)
	return weak[1] == nil
end

helpers.describe("bootstrap budget release", function()
	helpers.it("lets its listeners go once finished", function()
		helpers.assert_eq(releases_listener(function(owner)
			owner:retire()
			helpers.assert_eq(owner:finish(), true)
		end), true)
	end)

	helpers.it("lets its listeners go once they were told of the expiry", function()
		helpers.assert_eq(releases_listener(function(_, expire) expire() end), true)
	end)
end)
