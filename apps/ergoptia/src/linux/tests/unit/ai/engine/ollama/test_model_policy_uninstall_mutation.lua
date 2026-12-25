--- tests/unit/ai/engine/ollama/test_model_policy_uninstall_mutation.lua

--- ==============================================================================
--- MODULE: Model Policy And Uninstall Edges
--- DESCRIPTION:
--- What the local model policy admits at its limits, and what an uninstall does
--- with a port that answers twice, raises or is missing.
--- ==============================================================================

local helpers = require("tests.helpers")

local Policy = require("ai.engine.ollama.local_model_policy")
local Uninstall = require("ai.engine.ollama.runtime_uninstall")

local HERE = "test_model_policy_uninstall_mutation%.lua:%d+: "





-- ================================
-- ================================
-- ======= 1/ Model Policy ========
-- ================================
-- ================================

helpers.describe("local model policy limits", function()
	helpers.it("keeps a tag that opens the name", function()
		helpers.assert_eq(Policy.normalize(":x"), ":x")
	end)

	helpers.it("skips an entry that is no object", function()
		helpers.assert_eq(Policy.names({ 5 }), {})
	end)

	helpers.it("lists only a successful answer", function()
		for _, result in ipairs({ { ok = true, status = 404, body = '{"models":[]}' },
			{ ok = false, status = 200, body = '{"models":[]}' } }) do
			local names, reason = Policy.list_receipt(result)
			helpers.assert_eq(names, nil)
			helpers.assert_eq(reason, "model_list_unavailable")
		end
		helpers.assert_eq(Policy.response_failure(5, "u"), nil)
	end)

	helpers.it("calls a load failure from the first client error status", function()
		helpers.assert_eq(Policy.load_failed(400, "Unable To Load Model"), true)
		helpers.assert_eq(Policy.load_failed(399, "unable to load model"), false)
	end)

	helpers.it("recognises a load failure only with a model and an address", function()
		local failure = Policy.load_failure("m", "u")
		helpers.assert_eq(failure.reason, "model_load_failed")
		helpers.assert_eq(Policy.is_load_failure(failure), true)
		helpers.assert_eq(Policy.is_load_failure({ reason = "model_load_failed", model = "", base_url = "u" }), false)
		helpers.assert_eq(Policy.is_load_failure({ reason = "model_load_failed", model = "m" }), false)
		helpers.assert_eq(Policy.is_load_failure({ reason = "other", model = "m", base_url = "u" }), false)
	end)

	helpers.it("notifies once about a named model", function()
		helpers.assert_eq(Policy.should_notify({}, "M"), true)
		helpers.assert_eq(Policy.should_notify({ ["m:latest"] = true }, "M"), false)
		helpers.assert_eq(Policy.should_notify({}, ""), false)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Uninstall ========
-- =============================
-- =============================

--- @param change function|nil change(ports) replaces some ports.
--- @return table ports Ports that answer success at once.
--- @return table outcomes Every outcome told.
local function ports(change)
	local p = {
		busy = function() return false end,
		delete_models = function(done) done(true) end,
		stop = function(done) done(true) end,
		remove_files = function(_, done) done(true) end,
	}
	if change then change(p) end
	return p, {}
end

local function run(change)
	local p, told = ports(change)
	local ok, err = pcall(Uninstall.run, false, p, function(outcome) told[#told + 1] = outcome end)
	return told, ok, err
end

helpers.describe("uninstall ports that misbehave", function()
	helpers.it("tells one outcome for a deletion answered twice", function()
		local told = {}
		Uninstall.delete_each({ "a" }, function(_, done) done(false) done(false) return true end,
			function(ok, name) told[#told + 1] = { ok, name } end)
		helpers.assert_eq(told, { { false, "a" } })
	end)

	helpers.it("ends a deletion that is not dispatched", function()
		local told = {}
		Uninstall.delete_each({ "a", "b" }, function() return nil end,
			function(ok, name) told[#told + 1] = { ok, name } end)
		helpers.assert_eq(told, { { false, "a" } })
	end)

	helpers.it("advances once for a step answered twice", function()
		local removals = 0
		local told = run(function(p)
			p.stop = function(done) done(true) done(true) end
			p.remove_files = function(_, done) removals = removals + 1 done(true) end
		end)
		helpers.assert_eq(removals, 1)
		helpers.assert_eq(#told, 1)
	end)

	helpers.it("waits for a deletion that was dispatched", function()
		local told = 0
		Uninstall.delete_each({ "a" }, function() return true end, function() told = told + 1 end)
		helpers.assert_eq(told, 0)
	end)

	helpers.it("does not finish on a second answer while the next step runs", function()
		local told = run(function(p)
			p.stop = function(done) done(true) done(true) end
			p.remove_files = function() end
		end)
		helpers.assert_eq(#told, 0)
	end)

	helpers.it("tells one refusal and raises the port's own error", function()
		local told, ok, err = run(function(p)
			p.stop = function() error("port broke", 0) end
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err, "port broke")
		helpers.assert_eq(#told, 1)
		helpers.assert_eq(told[1].ok, false)
		helpers.assert_eq(told[1].step, "stop")
	end)

	helpers.it("tells one outcome for a port that refuses then raises", function()
		local told, ok = run(function(p)
			p.stop = function(done) done(false) error("late", 0) end
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(#told, 1)
	end)

	helpers.it("blames the caller for a wrong argument", function()
		local complete = ports()
		local calls = {
			{ "runtime_uninstall: remove_models must be a boolean", function() Uninstall.run(1, complete, print) end },
			{ "runtime_uninstall: missing callback or ports", function() Uninstall.run(false, complete, 1) end },
			{ "runtime_uninstall: missing callback or ports", function() Uninstall.run(false, 1, print) end },
			{ "runtime_uninstall: missing port busy", function() Uninstall.run(false, {}, print) end },
		}
		for _, row in ipairs(calls) do
			local ok, reason = pcall(row[2])
			helpers.assert_eq(ok, false)
			helpers.assert_true(reason:match("^.-" .. HERE) ~= nil, reason)
			helpers.assert_eq((reason:gsub("^.-" .. HERE, "")), row[1])
		end
	end)
end)
