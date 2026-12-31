--- tests/unit/core/i18n/test_i18n_switch_transaction.lua

--- ==============================================================================
--- MODULE: i18n Locale Switch Transaction Tests
--- DESCRIPTION:
--- Drives set_locale, persist_locale, the debounced reload and the settings
--- scope over doubles of the owned storage, the timer port and the configured
--- row. A refusal at any step must leave the previous language, give the
--- storage claim back and keep any earlier accepted reload, or the user gets a
--- language they refused, or none at all after a restart.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.i18n.switch_fixture")

local with_i18n = Fixture.with_i18n
local count = Fixture.count
local last = Fixture.last
local names = Fixture.names
local fire = Fixture.fire

local REFUSED_SWITCHES = {
	{ name = "an unknown locale", code = "zz", plan = {}, want = { "acquire", "capture", "restore", "release", "forget" } },
	{ name = "a refused storage claim", plan = { acquire = false }, want = { "acquire" } },
	{ name = "a refused capture", plan = { capture = false }, want = { "acquire", "capture", "release" } },
	{ name = "a refused configured row", plan = { rewrite_refused = true },
		want = { "acquire", "capture", "rewrite", "restore", "release", "forget", "restore_config" } },
	{ name = "a refused reload timer", plan = { after = "refused" },
		want = { "acquire", "capture", "rewrite", "restore", "release", "forget", "restore_config" } },
	{ name = "a refused settings write", plan = { publish = false },
		want = { "acquire", "capture", "rewrite", "path", "encode", "publish", "cancel",
			"restore", "release", "forget", "read", "remove", "restore_config" } },
	{ name = "a configured row changed before publication", plan = { verify = false },
		want = { "acquire", "capture", "rewrite", "path", "encode", "publish", "verify", "cancel",
			"restore", "release", "forget", "read", "remove", "restore_config" } },
	{ name = "a verification that raises", plan = { verify = function() error("x") end },
		want = { "acquire", "capture", "rewrite", "path", "encode", "publish", "verify", "cancel",
			"restore", "release", "forget", "read", "remove", "restore_config" } },
	{ name = "no config path", plan = { path = "" },
		want = { "acquire", "capture", "rewrite", "path", "cancel", "restore", "release", "forget", "restore_config" } },
	{ name = "a non-string config path", plan = { path = 4 },
		want = { "acquire", "capture", "rewrite", "path", "cancel", "restore", "release", "forget", "restore_config" } },
	{ name = "a settings backup that cannot be encoded", plan = { encode = false, read = { nil, "absent" } },
		want = { "acquire", "capture", "rewrite", "path", "encode", "cancel", "restore", "release", "forget",
			"read", "restore_config" } },
}

helpers.describe("i18n: a committed switch", function()
	helpers.it("claims, writes, publishes, cleans and reloads once", function()
		with_i18n(function(f)
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(names(f), { "acquire", "capture", "rewrite", "path", "encode", "publish",
				"verify", "release", "forget", "read", "remove" })
			helpers.assert_eq(last(f, "acquire")[2], { "i18n_locale" })
			helpers.assert_eq(last(f, "rewrite")[1], require("settings._generated.keys").KEY.SCRIPT_LOCALE)
			helpers.assert_eq(last(f, "rewrite")[2], "de")
			helpers.assert_eq(last(f, "path")[1], "ConfigTomlPath")
			helpers.assert_eq(last(f, "encode")[1].format, "ergopti-owned-settings-v1")
			helpers.assert_true(rawequal(last(f, "encode")[1].cells, f.cells))
			local publish = last(f, "publish")
			helpers.assert_true(rawequal(publish[1], last(f, "acquire")[1]))
			helpers.assert_true(rawequal(publish[2], f.receipt))
			helpers.assert_eq(publish[3], { i18n_locale = { present = true, value = "de" } })
			helpers.assert_eq(publish[4], "/cfg/config.toml.locale-77-1.settings")
			helpers.assert_true(rawequal(publish[5], package.loaded["core.fs.adapters.file_system"]))
			helpers.assert_true(rawequal(last(f, "verify")[1], f.config_receipt))
			helpers.assert_true(rawequal(last(f, "forget")[2], f.receipt))
			helpers.assert_eq(last(f, "read")[1], publish[4])
			helpers.assert_eq(last(f, "remove")[1], publish[4])
			helpers.assert_eq(last(f, "remove")[2], { status = "ok", content = "backup-bytes" })
			helpers.assert_eq(f.i18n.get_locale(), "de")
			helpers.assert_eq(f.timers[1].delay, 0.15)
			helpers.assert_eq(f.reloads, 0)
			fire(f)
			helpers.assert_eq(f.reloads, 1)
			helpers.assert_nil(f.timers[1].timer)
			fire(f)
			helpers.assert_eq(f.reloads, 1)
			helpers.assert_eq(f.errors, 0)
		end)
	end)

	helpers.it("numbers successive backups apart", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.i18n.set_locale("es")
			helpers.assert_eq(last(f, "publish")[4], "/cfg/config.toml.locale-77-2.settings")
		end)
	end)

	helpers.it("writes nothing when the choice is already saved", function()
		with_i18n(function(f)
			f.saved = "fr"
			helpers.assert_eq(f.i18n.set_locale("fr"), true)
			helpers.assert_eq(names(f), { "acquire", "capture", "release", "forget" })
			helpers.assert_eq(#f.timers, 0)
		end)
	end)

	helpers.it("writes the language shown when nothing is saved yet", function()
		with_i18n(function(f)
			helpers.assert_eq(f.i18n.set_locale("fr"), true)
			helpers.assert_eq(count(f, "publish"), 1)
			helpers.assert_eq(#f.timers, 1)
		end)
	end)

	helpers.it("replaces a pending reload so only the last choice reloads", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.i18n.set_locale("es")
			helpers.assert_nil(f.timers[1].timer)
			fire(f, 1)
			helpers.assert_eq(f.reloads, 0)
			fire(f, 2)
			helpers.assert_eq(f.reloads, 1)
			helpers.assert_eq(f.i18n.get_locale(), "es")
		end)
	end)
end)

helpers.describe("i18n: a refused switch", function()
	for _, case in ipairs(REFUSED_SWITCHES) do
		helpers.it("keeps the locale and unwinds after " .. case.name, function()
			with_i18n(function(f)
				f.plan = case.plan
				helpers.assert_eq(f.i18n.set_locale(case.code or "de"), false)
				helpers.assert_eq(names(f), case.want)
				helpers.assert_eq(f.i18n.get_locale(), "fr")
				for _, timer in ipairs(f.timers) do timer.fn() end
				helpers.assert_eq(f.reloads, 0)
				f.plan = {}
				helpers.assert_eq(f.i18n.set_locale("de"), true)
			end)
		end)
	end

	helpers.it("survives a storage claim that raises", function()
		with_i18n(function(f)
			f.plan.acquire = function() error("boom") end
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			f.plan = {}
			helpers.assert_eq(f.i18n.set_locale("de"), true)
		end)
	end)

	helpers.it("retires an uncommitted timer it could not release", function()
		with_i18n(function(f)
			f.plan.after = "retained"
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			f.plan = {}
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_nil(f.timers[1].timer)
		end)
	end)

	helpers.it("refuses while the pending reload cannot be cancelled", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.plan.cancel = false
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(#f.timers, 1)
			helpers.assert_eq(f.i18n.get_locale(), "de")
			f.plan = {}
			fire(f, 1)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("hands the earlier accepted reload back", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.plan.publish = false
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(#f.timers, 3)
			fire(f, 1)
			fire(f, 2)
			helpers.assert_eq(f.reloads, 0)
			fire(f, 3)
			helpers.assert_eq(f.reloads, 1)
			helpers.assert_eq(f.i18n.get_locale(), "de")
		end)
	end)

	helpers.it("hands no reload back when none was accepted", function()
		with_i18n(function(f)
			f.plan.after = "retained"
			f.i18n.set_locale("de")
			f.plan = { publish = false }
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(#f.timers, 2)
		end)
	end)
end)

helpers.describe("i18n: persist_locale", function()
	helpers.it("saves without a timer or an in-memory change", function()
		with_i18n(function(f)
			helpers.assert_eq(f.i18n.persist_locale("de"), true)
			helpers.assert_eq(names(f), { "acquire", "capture", "rewrite", "path", "encode", "publish",
				"verify", "release", "forget", "read", "remove" })
			helpers.assert_eq(last(f, "publish")[3].i18n_locale.value, "de")
			helpers.assert_eq(f.i18n.get_locale(), "fr")
			helpers.assert_eq(#f.timers, 0)
		end)
	end)

	local refusals = {
		{ name = "an unknown locale", code = "zz", plan = {}, restored = 1 },
		{ name = "a refused configured row", plan = { rewrite_refused = true }, restored = 1 },
		{ name = "a refused write", plan = { publish = false }, restored = 1 },
		{ name = "a changed configured row", plan = { verify = false }, restored = 1 },
	}
	for _, case in ipairs(refusals) do
		helpers.it("answers false after " .. case.name, function()
			with_i18n(function(f)
				f.plan = case.plan
				helpers.assert_eq(f.i18n.persist_locale(case.code or "de"), false)
				helpers.assert_eq(count(f, "restore"), case.restored)
				if case.code then helpers.assert_eq(count(f, "rewrite"), 0) end
				if case.plan.rewrite_refused then helpers.assert_eq(count(f, "publish"), 0) end
			end)
		end)
	end
end)

return true
