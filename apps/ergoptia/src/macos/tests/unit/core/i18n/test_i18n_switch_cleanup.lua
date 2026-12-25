--- tests/unit/core/i18n/test_i18n_switch_cleanup.lua

--- ==============================================================================
--- MODULE: i18n Switch Cleanup, Reload and Scope Tests
--- DESCRIPTION:
--- What happens after a switch: storage cleanup that refuses, the debounced
--- reload racing a write, and the settings scope. A reload over unfinished
--- cleanup, or a restored setting the user had committed, changes the language
--- behind their back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.i18n.switch_fixture")

local with_i18n = Fixture.with_i18n
local count = Fixture.count
local last = Fixture.last
local names = Fixture.names
local fire = Fixture.fire

--- Commits "de" with one cleanup step refusing, then lets it succeed.
local PENDING_CLEANUPS = {
	{ name = "the release", plan = { release = false }, repeated = "release", skipped = "forget" },
	{ name = "the receipt", plan = { forget = false }, repeated = "forget", skipped = "read" },
	{ name = "another content in the backup", plan = { read = { "other", "ok" } }, repeated = "read", skipped = "remove" },
	{ name = "an unreadable backup", plan = { read = { nil, "unreadable" } }, repeated = "read", skipped = "remove" },
	{ name = "a refused removal", plan = { remove_refused = true }, repeated = "remove" },
}

helpers.describe("i18n: retained cleanup", function()
	helpers.it("blocks every change until the configured row is restored", function()
		for _, refusal in ipairs({ false, function() error("x") end }) do
			with_i18n(function(f)
				f.plan = { rewrite_refused = true, restore_config = refusal }
				helpers.assert_eq(f.i18n.set_locale("de"), false)
				helpers.assert_true(rawequal(last(f, "restore_config")[1], f.config_receipt))
				helpers.assert_eq(f.i18n.init(), false)
				f.saved = "es"
				helpers.assert_eq(f.i18n.adopt_saved_locale(), false)
				helpers.assert_eq(f.i18n.set_locale_no_reload("es"), false)
				helpers.assert_eq(f.i18n.set_locale_injector(nil), false)
				f.calls = {}
				helpers.assert_eq(f.i18n.set_locale("de"), false)
				helpers.assert_eq(names(f), { "restore_config", "restore_config" })
				f.plan = {}
				helpers.assert_eq(f.i18n.set_locale("de"), true)
			end)
		end
	end)

	for _, case in ipairs(PENDING_CLEANUPS) do
		helpers.it("delays the reload while cleanup of " .. case.name .. " is pending", function()
			with_i18n(function(f)
				f.plan = case.plan
				helpers.assert_eq(f.i18n.set_locale("de"), true)
				helpers.assert_eq(f.i18n.get_locale(), "de")
				helpers.assert_eq(f.errors, 1)
				if case.skipped then helpers.assert_eq(count(f, case.skipped), 0) end
				helpers.assert_eq(f.i18n.init(), false)
				helpers.assert_eq(f.i18n.adopt_saved_locale(), false)
				helpers.assert_eq(f.i18n.set_locale_no_reload("es"), false)
				helpers.assert_eq(f.i18n.set_locale_injector(nil), false)
				fire(f, 1)
				helpers.assert_eq(f.reloads, 0)
				helpers.assert_eq(#f.timers, 2)
				helpers.assert_eq(count(f, case.repeated), 2)
				f.plan = {}
				fire(f, 2)
				helpers.assert_eq(f.reloads, 1)
				helpers.assert_eq(count(f, "restore"), 0)
			end)
		end)
	end
end)

helpers.describe("i18n: cleanup retries and restorations", function()
	helpers.it("never restores committed settings at a later change", function()
		with_i18n(function(f)
			f.plan.release = false
			f.i18n.set_locale("de")
			f.plan = {}
			helpers.assert_eq(f.i18n.set_locale("es"), true)
			helpers.assert_eq(count(f, "restore"), 0)
		end)
	end)

	helpers.it("never reloads for a refused choice whose timer stayed armed", function()
		with_i18n(function(f)
			f.plan = { publish = false, cancel = false }
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			f.plan = {}
			fire(f, 1)
			helpers.assert_eq(f.reloads, 0)
		end)
	end)

	helpers.it("accepts an absent backup as cleaned", function()
		with_i18n(function(f)
			f.plan.read = { nil, "absent" }
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(count(f, "remove"), 0)
			helpers.assert_eq(f.errors, 0)
		end)
	end)

	helpers.it("retries a removal through the handle it was given", function()
		with_i18n(function(f)
			local retried = 0
			f.plan = { remove_refused = true, retry = function() retried = retried + 1; return retried > 1 end }
			f.i18n.set_locale("de")
			fire(f, 1)
			helpers.assert_eq(retried, 1)
			helpers.assert_eq(f.reloads, 0)
			f.plan = { read = { nil, "absent" } }
			fire(f, 2)
			helpers.assert_eq(retried, 2)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)
end)

helpers.describe("i18n: refused restorations", function()
	helpers.it("keeps the claim until a refused restoration succeeds", function()
		with_i18n(function(f)
			f.plan = { publish = false, restore = false }
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			helpers.assert_eq(count(f, "release"), 0)
			helpers.assert_true(f.errors >= 1)
			f.calls = {}
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			helpers.assert_eq(names(f), { "restore", "restore" })
			f.calls, f.plan = {}, {}
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(names(f)[1], "restore")
		end)
	end)

	helpers.it("restores once even when the release then refuses", function()
		with_i18n(function(f)
			f.plan = { publish = false, release = false }
			f.i18n.set_locale("de")
			helpers.assert_eq(count(f, "restore"), 1)
			f.plan = {}
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(count(f, "restore"), 1)
		end)
	end)

	helpers.it("waits when the storage module was replaced", function()
		with_i18n(function(f)
			f.plan.publish = function()
				package.loaded["core.fs.adapters.storage"] = {}
				return false
			end
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			helpers.assert_eq(count(f, "release"), 0)
			package.loaded["core.fs.adapters.storage"] = f.storage
			f.plan = {}
			helpers.assert_eq(f.i18n.set_locale("de"), true)
		end)
	end)
end)

helpers.describe("i18n: the reload timer", function()
	helpers.it("waits for a write it interrupts, then reloads", function()
		with_i18n(function(f)
			f.plan.publish = function() fire(f, 1); helpers.assert_eq(f.reloads, 0); return true end
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(#f.timers, 2)
			helpers.assert_nil(f.timers[1].timer)
			fire(f, 2)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("drops an interrupted reload whose write is refused", function()
		with_i18n(function(f)
			f.plan.publish = function() fire(f, 1); return false end
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			helpers.assert_eq(#f.timers, 1)
		end)
	end)

	helpers.it("keeps an interrupted reload whose timer cannot be cancelled", function()
		with_i18n(function(f)
			f.plan.publish = function() fire(f, 1); f.plan.cancel = false; return true end
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(#f.timers, 2, "a spent timer that cannot be stopped still hands over to a new reload")
			helpers.assert_eq(f.errors, 0)
			fire(f, 2)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("reloads once although its spent timer cannot be cancelled", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.plan.cancel = false
			fire(f, 1)
			helpers.assert_eq(f.reloads, 1)
			f.plan = {}
			fire(f, 1)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)
end)

helpers.describe("i18n: the settings scope", function()
	local function token() return { pending = function() return false end } end

	helpers.it("refuses a claim when the backend is not ready on the published locale", function()
		local breaks = {
			function(f) f.current = "de" end,
			function(f) f.strings = {} end,
			function(f) f.i18n.set_locale_injector(nil) end,
			function(f) f.i18n.set_locale("de"); f.current = "de" end,
			function(f) f.plan.rewrite_refused = true; f.plan.restore_config = false; f.i18n.set_locale("de") end,
		}
		for _, spoil in ipairs(breaks) do
			with_i18n(function(f)
				spoil(f)
				helpers.assert_eq(f.i18n.scope_acquire(token()), false)
			end)
		end
	end)

	helpers.it("applies and restores a locale, refusing switches meanwhile", function()
		with_i18n(function(f)
			local owner = token()
			helpers.assert_eq(f.i18n.scope_acquire(owner), true)
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(f.i18n.persist_locale("es"), false)
			helpers.assert_eq(count(f, "rewrite"), 0)
			local receipt = f.i18n.scope_capture(owner)
			helpers.assert_eq(f.i18n.scope_apply(owner, receipt, "de"), true)
			helpers.assert_eq(f.i18n.get_locale(), "de")
			helpers.assert_eq(f.current, "de")
			helpers.assert_eq(f.i18n.scope_restore(owner, receipt), true)
			helpers.assert_eq(f.i18n.get_locale(), "fr")
			helpers.assert_eq(f.current, "fr")
		end)
	end)

	helpers.it("maps the neutral value to the system language", function()
		with_i18n(function(f)
			local owner = token()
			f.i18n.scope_acquire(owner)
			helpers.assert_eq(f.i18n.scope_apply(owner, f.i18n.scope_capture(owner), ""), true)
			helpers.assert_eq(f.i18n.get_locale(), "sv")
		end)
	end)

	helpers.it("refuses an unknown value, a non-string and a refusing backend", function()
		for _, value in ipairs({ "zz", 4, false }) do
			with_i18n(function(f)
				local owner = token()
				f.i18n.scope_acquire(owner)
				helpers.assert_eq(f.i18n.scope_apply(owner, f.i18n.scope_capture(owner), value), false)
				helpers.assert_eq(f.current, "fr")
			end)
		end
		with_i18n(function(f)
			local owner = token()
			f.i18n.scope_acquire(owner)
			local receipt = f.i18n.scope_capture(owner)
			f.injector = function() return false end
			helpers.assert_eq(f.i18n.scope_apply(owner, receipt, "de"), false)
			helpers.assert_eq(f.i18n.get_locale(), "fr")
		end)
	end)
end)

return true
