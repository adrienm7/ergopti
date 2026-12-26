--- tests/unit/core/i18n/test_i18n_log_trail.lua

--- ==============================================================================
--- MODULE: i18n Log Trail and Cleanup Steps
--- DESCRIPTION:
--- The level of every line each path logs, under the module's tag: a user whose
--- language did not change sends this log. Also the cleanup steps already done
--- that must not run again, and the scope refusing a replaced backend.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.i18n.switch_fixture")
local Reads = require("tests.support.core.i18n.reads_fixture")

local with_i18n, count, fire, levels = Fixture.with_i18n, Fixture.count, Fixture.fire, Fixture.levels

helpers.describe("i18n: the log trail of reads", function()
	local cases = {
		{ "a mapped system locale", { system = "de_DE" }, "detect_system_locale", "debug" },
		{ "an unmapped one", { system = "zz_ZZ" }, "detect_system_locale", "debug" },
		{ "no locale API", { host = false }, "detect_system_locale", "debug" },
		{ "init", { saved = "de" }, "init", "trace done" },
		{ "init over an unknown saved code", { saved = "zz", system = "de_DE" }, "init",
			"trace debug warn done" },
		{ "adopting", { saved = "de" }, "adopt_saved_locale", "info" },
	}
	for _, case in ipairs(cases) do
		helpers.it("logs " .. case[1], function()
			Reads.with_i18n(case[2], function(f)
				f.i18n[case[3]]()
				helpers.assert_eq(Reads.levels(f), case[4])
			end)
		end)
	end

	helpers.it("warns about an unknown locale set in memory", function()
		Reads.with_i18n({}, function(f)
			f.i18n.set_locale_no_reload("zz")
			helpers.assert_eq(Reads.levels(f), "warn")
		end)
	end)
end)

helpers.describe("i18n: the log trail of a change", function()
	local cases = {
		{ "a committed switch", "set_locale", "de", {}, "start" },
		{ "an unknown code", "set_locale", "zz", {}, "warn" },
		{ "a refused configured row", "set_locale", "de", { rewrite_refused = true }, "error" },
		{ "a refused write", "set_locale", "de", { publish = false }, "start error" },
		{ "a change that raises", "set_locale", "de", { acquire = function() error("x") end }, "error" },
		{ "a restoration refused", "set_locale", "de", { publish = false, restore = false }, "start error error" },
		{ "a row that stays unrestored", "set_locale", "de", { rewrite_refused = true, restore_config = false },
			"error error" },
		{ "a saved choice", "persist_locale", "de", {}, "debug" },
		{ "an unknown saved choice", "persist_locale", "zz", {}, "warn" },
		{ "a refused save", "persist_locale", "de", { publish = false }, "error" },
		{ "a save over a changed row", "persist_locale", "de", { verify = false }, "error" },
	}
	for _, case in ipairs(cases) do
		helpers.it("logs " .. case[1], function()
			with_i18n(function(f)
				f.plan = case[4]
				f.i18n[case[2]](case[3])
				helpers.assert_eq(levels(f), case[5])
			end)
		end)
	end

	helpers.it("logs a switch blocked by the pending reload, then applies the saved one", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.logs, f.plan.cancel = {}, false
			f.i18n.set_locale("es")
			helpers.assert_eq(levels(f), "start error")
			f.logs = {}
			fire(f, 1)
			helpers.assert_eq(levels(f), "warn success", "a spent timer that cannot be stopped is only worth a warning")
		end)
	end)

	helpers.it("logs a deferred reload whose spent timer cannot be stopped", function()
		with_i18n(function(f)
			f.plan.publish = function() fire(f, 1); f.plan.cancel = false; return true end
			f.i18n.set_locale("de")
			helpers.assert_eq(levels(f), "start warn")
		end)
	end)
end)

helpers.describe("i18n: cleanup steps done once", function()
	--- Runs a committed switch and two deliveries under one refusing step.
	local function delivered_twice(f, plan)
		f.plan = plan
		f.i18n.set_locale("de")
		fire(f, 1)
	end

	helpers.it("forgets the receipt once", function()
		with_i18n(function(f)
			delivered_twice(f, { remove_refused = true })
			helpers.assert_eq(count(f, "forget"), 1)
			helpers.assert_eq(count(f, "release"), 1)
		end)
	end)

	helpers.it("calls a successful removal retry once", function()
		with_i18n(function(f)
			local retried = 0
			f.plan = { remove_refused = true, retry = function() retried = retried + 1; return true end }
			f.i18n.set_locale("de")
			f.plan = { read = { nil, "unreadable" } }
			fire(f, 1)
			fire(f, 2)
			helpers.assert_eq(retried, 1)
		end)
	end)

	helpers.it("keeps no retry that cannot be called", function()
		with_i18n(function(f)
			delivered_twice(f, { remove_refused = true, retry = "not a function" })
			f.plan = { read = { nil, "absent" } }
			fire(f, 2)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("leaves nothing pending after a clean commit", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			helpers.assert_nil(f.i18n.set_locale_no_reload("es"))
			helpers.assert_eq(f.i18n.get_locale(), "es")
		end)
	end)

	helpers.it("touches no storage while the module is replaced", function()
		with_i18n(function(f)
			f.plan.publish = function() package.loaded["core.fs.adapters.storage"] = {}; return false end
			f.i18n.set_locale("de")
			f.plan, f.calls = {}, {}
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			helpers.assert_eq(f.calls, {})
			package.loaded["core.fs.adapters.storage"] = f.storage
		end)
	end)
end)

helpers.describe("i18n: the scope refuses replaced backends", function()
	for _, name in ipairs({ "core.i18n.engine.locale", "core.i18n.engine.core" }) do
		helpers.it("after " .. name .. " was replaced", function()
			with_i18n(function(f)
				local owner = { pending = function() return false end }
				helpers.assert_eq(f.i18n.scope_acquire(owner), true)
				local receipt = f.i18n.scope_capture(owner)
				local saved = package.loaded[name]
				package.loaded[name] = {}
				local applied = f.i18n.scope_apply(owner, receipt, "de")
				package.loaded[name] = saved
				helpers.assert_eq(applied, false)
				helpers.assert_eq(f.i18n.get_locale(), "fr")
			end)
		end)
	end
end)

return true
