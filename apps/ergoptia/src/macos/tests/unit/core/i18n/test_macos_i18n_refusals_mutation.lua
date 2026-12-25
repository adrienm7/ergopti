--- tests/unit/core/i18n/test_macos_i18n_refusals_mutation.lua

--- ==============================================================================
--- MODULE: macOS i18n Refusal Tests
--- DESCRIPTION:
--- Refused changes of the macOS locale manager and the compensation each
--- one owes before another change is accepted.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n, joined, OPEN, UNDO = fixture.with_i18n, fixture.joined, fixture.OPEN, fixture.UNDO





-- ====================================
-- ====================================
-- ======= 4/ Refusals and undo =======
-- ====================================
-- ====================================

--- Runs a switch whose port answers badly and returns the world it left.
local function failed_switch(port, answer)
	local result
	with_i18n(nil, function(i18n, w)
		w.answer(port, answer)
		helpers.assert_eq(i18n.set_locale("de"), false)
		helpers.assert_eq(i18n.get_locale(), "fr")
		result = w
		w.i18n = i18n
	end)
	return result
end


--- Refusals of the alias, the capture and the rewrite.
local function cases_refused_before_publication()
	helpers.it("stops before anything when the alias cannot be acquired", function()
		with_i18n(nil, function(i18n, w)
			for _, answer in ipairs({ false, "yes" }) do
				w.clear()
				w.answer("acquire", answer)
				helpers.assert_eq(i18n.set_locale("de"), false)
				helpers.assert_eq(w.journal, { "acquire i18n_locale" })
				helpers.assert_eq(w.logs, {})
			end
		end)
	end)

	helpers.it("releases an alias whose capture is refused, with nothing to restore", function()
		with_i18n(nil, function(i18n, w)
			w.answer("capture", false)
			helpers.assert_eq(i18n.set_locale("de"), false)
			helpers.assert_eq(w.journal, joined(OPEN, { "release" }))
			helpers.assert_eq(w.logs, {})
		end)
	end)

	for _, setter in ipairs({ "set_locale", "persist_locale" }) do
		helpers.it(setter .. " undoes a refused config rewrite", function()
			with_i18n(nil, function(i18n, w)
				w.answer("rewrite", false)
				helpers.assert_eq(i18n[setter]("de"), false)
				helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale de" }, UNDO, { "unrewrite de" }))
				helpers.assert_eq(w.logs, { "error Configured locale rewrite was refused: disk says no." })
			end)
		end)

		helpers.it(setter .. " refuses a truthy rewrite answer that is not true", function()
			with_i18n(nil, function(i18n, w)
				w.answer("rewrite", "yes")
				helpers.assert_eq(i18n[setter]("de"), false)
			end)
		end)
	end
end

--- Refused publications and verifications of a switch.
local function cases_refused_publication()
	helpers.it("retires the reload of a refused publication", function()
		for _, answer in ipairs({ false, "yes" }) do
			local w = failed_switch("publish", answer)
			helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale de", "after 0.15 ok",
				"publish de true", "cancel 1" }, { "restore", "release", "forget", "read", "remove", "unrewrite de" }))
			helpers.assert_eq(w.logs[2], "error Locale persistence failed; locale remains unchanged.")
			helpers.assert_eq(#w.logs, 2)
		end
	end)

	helpers.it("retires the reload when the config changed before publication", function()
		local w = failed_switch("verify", false)
		helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale de", "after 0.15 ok", "publish de true",
			"verify", "cancel 1" }, { "restore", "release", "forget", "read", "remove", "unrewrite de" }))
		helpers.assert_eq(w.logs[2], "error Configured locale changed before publication; locale remains unchanged.")
		for _, answer in ipairs({ "raise", "yes" }) do failed_switch("verify", answer) end
	end)

	helpers.it("a retired reload that refused to stop never fires", function()
		with_i18n(nil, function(i18n, w)
			w.answer("publish", false)
			w.answer("cancel", false)
			assert(i18n.set_locale("de") == false)
			w.clear()
			w.timers[1].callback()
			helpers.assert_eq(w.journal, {})
			assert(i18n.set_locale("en"))
			helpers.assert_eq(w.journal[4], "cancel 1", "the retained timer is stopped by the next switch")
		end)
	end)
end

--- Refusals and failures of a persisted choice.
local function cases_refused_persistence()
	for _, case in ipairs({
		{ port = "publish", log = "error Locale persistence without reload was refused; selection remains unsaved.",
			journal = { "rewrite script.locale de", "publish de true" } },
		{ port = "verify", log = "error Configured locale changed before publication; selection was refused.",
			journal = { "rewrite script.locale de", "publish de true", "verify" } },
	}) do
		helpers.it("persist_locale undoes a refused " .. case.port, function()
			with_i18n(nil, function(i18n, w)
				w.answer(case.port, false)
				helpers.assert_eq(i18n.persist_locale("de"), false)
				helpers.assert_eq(w.journal,
					joined(OPEN, case.journal, { "restore", "release", "forget", "read", "remove", "unrewrite de" }))
				helpers.assert_eq(w.logs, { case.log })
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "the config path is no text", act = function(w) w.config = 5 end },
		{ name = "the config path is empty", act = function(w) w.config = "" end },
		{ name = "the backup cannot be encoded", act = function(w) w.encoded_bytes = false end },
	}) do
		helpers.it("publishes nothing when " .. case.name, function()
			with_i18n(nil, function(i18n, w)
				case.act(w)
				helpers.assert_eq(i18n.persist_locale("de"), false)
				for _, entry in ipairs(w.journal) do
					helpers.assert_eq(entry:find("publish", 1, true), nil)
				end
				helpers.assert_eq(w.logs, { "error Locale persistence without reload was refused; selection remains unsaved." })
			end)
		end)
	end

	helpers.it("undoes a change that raised", function()
		with_i18n(nil, function(i18n, w)
			w.answer("publish", "raise")
			helpers.assert_eq(i18n.persist_locale("de"), false)
			helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale de", "publish de true",
				"restore", "release", "forget", "read", "remove", "unrewrite de" }))
			helpers.assert_eq(w.logs, { "error Locale change raised; its config rollback was attempted." })
			helpers.assert_eq(i18n.persist_locale("de"), true, "the writer is free again")
		end)
	end)
end

helpers.describe("macOS i18n: refused changes", function()
	cases_refused_before_publication()
	cases_refused_publication()
	cases_refused_persistence()
end)
