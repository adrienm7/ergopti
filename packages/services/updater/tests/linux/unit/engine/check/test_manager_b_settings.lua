--- tests/unit/updater/engine/check/test_manager_b_settings.lua

--- ==============================================================================
--- MODULE: Updater Settings Refusals (Linux)
--- DESCRIPTION:
--- An interval that cannot be saved is refused with its reason, and init applies
--- only the options it was given.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

--- A manager whose config writer answers as write says.
local function boot(write)
	local name = "core.text.engine.toml_codec.writer"
	local held = package.loaded[name]
	package.loaded[name] = { batch_write = write or function() return true end }
	local h = Transport.boot()
	package.loaded[name] = held
	require("core.lifecycle.engine.installation")
	return h, h.manager
end

local function init(m, options)
	options = options or {}
	options.config_path = options.config_path or "/nonexistent/config.toml"
	m.init(options)
	m.stop_background_checks()
end

local function another(m) return m.get_check_interval() == 3600 and 21600 or 3600 end

helpers.describe("check interval saving", function()
	helpers.it("(interval-nowhere) refuses to save without a config path", function()
		local h, m = boot()
		helpers.assert_eq(m.set_check_interval(another(m)), false)
		helpers.assert_true(h.said("cannot be saved: the updater has no config path (init not run)."))
		init(m)
		m.init({ config_path = "" })
		m.stop_background_checks()
		local before = m.get_check_interval()
		helpers.assert_eq(m.set_check_interval(another(m)), false)
		helpers.assert_eq(m.get_check_interval(), before)
	end)

	helpers.it("(interval-reason) says why the write failed", function()
		for _, case in ipairs({
			{ write = function() return false, "disk full" end, reason = "disk full" },
			{ write = function() error("volume gone", 0) end, reason = "volume gone" },
			{ write = function() return nil, "read only" end, reason = "read only" },
		}) do
			local h, m = boot(case.write)
			init(m)
			helpers.assert_eq(m.set_check_interval(another(m)), false)
			helpers.assert_true(h.said(": " .. case.reason .. "."), case.reason)
		end
	end)

	helpers.it("(interval-saved) says the interval it keeps", function()
		local h, m = boot()
		init(m)
		local wanted = another(m)
		helpers.assert_eq(m.set_check_interval(wanted), true)
		helpers.assert_true(h.said("info Check interval set to " .. wanted .. "s (persisted)."))
	end)
end)

helpers.describe("init options", function()
	helpers.it("(init-absent) applies no channel or interval it was not given", function()
		local h, m = boot()
		init(m)
		helpers.assert_true(not h.said("Unknown channel"))
		helpers.assert_true(not h.said("Check interval 'nil' refused"))
	end)

	helpers.it("(init-blame) blames the caller for a pause test that is not a function", function()
		local _, m = boot()
		local ok, problem = pcall(function() m.init({ is_paused = 5 }) end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(problem:match("test_manager_b_settings%.lua:%d+: updater%.init: is_paused") ~= nil, problem)
	end)
end)
