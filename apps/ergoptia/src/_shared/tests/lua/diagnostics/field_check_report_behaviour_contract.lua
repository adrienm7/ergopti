--- _shared/tests/lua/diagnostics/field_check_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Field Check Report Behaviour
--- DESCRIPTION:
--- The shared evidence model at its edges: the closed value grammar, each
--- refusal of a report, the evidence line, the translation of value tokens and
--- step ids, and the rendered text.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local Report = require("diagnostics.engine.field_check.report")

local function raises(fragment, fn)
	helpers.assert_contains(tostring(helpers.assert_throws(fn)), fragment)
end

--- A lookup over a catalogue: a missing key answers with itself.
local function catalogue(entries, asked)
	return function(key)
		if asked then asked[#asked + 1] = key end
		return entries[key] or key
	end
end

local V = "field_check.value."

--- Registers the "field check report: values and records" cases.
local function describe_records()
	helpers.describe("field check report: values and records", function()
		helpers.it("keeps a value of the closed grammar up to 48 characters and redacts the rest", function()
			helpers.assert_eq(Report.MAX_VALUE_LENGTH, 48)
			helpers.assert_eq(Report.sanitize_value("aZ0_.:+-"), "aZ0_.:+-")
			helpers.assert_eq(Report.sanitize_value(string.rep("a", 48)), string.rep("a", 48))
			helpers.assert_eq(Report.sanitize_value(string.rep("a", 49)), "redacted")
			for _, bad in ipairs({ "a b", "/home/x", "a@b", "é" }) do
				helpers.assert_eq(Report.sanitize_value(bad), "redacted", bad)
			end
			helpers.assert_eq(Report.sanitize_value(12), "12")
			helpers.assert_eq(Report.sanitize_value(false), "false")
			helpers.assert_nil(Report.sanitize_value(nil))
			helpers.assert_nil(Report.sanitize_value(""))
		end)

		helpers.it("refuses a nameless check or step, an unknown state and a second record", function()
			for _, bad in ipairs({ "", 1 }) do
				raises("field check: check id must be a non-empty string", function() Report.new_report(bad) end)
			end
			local report = Report.new_report("c")
			for _, bad in ipairs({ "", 1 }) do
				raises("field check: step id must be a non-empty string", function() report.step(bad, "pass") end)
			end
			raises("field check: unknown step state maybe", function() report.step("s", "maybe") end)
			helpers.assert_eq(report.has("s"), false)
			report.step("s", "pass")
			helpers.assert_eq(report.has("s"), true)
			raises("field check: step recorded twice: s", function() report.step("s", "fail") end)
		end)

		helpers.it("records a not-run code once, a closed code only", function()
			local report = Report.new_report("c")
			for _, bad in ipairs({ "a b", "", 5 }) do
				raises("field check: not-run code must be a closed code", function() report.not_run(bad) end)
			end
			raises("field check: not-run code must be a closed code", function() report.not_run("redacted") end)
			helpers.assert_nil(report.result().not_run)
			report.not_run("no_python")
			helpers.assert_eq(report.result().not_run, "no_python")
			raises("field check: not-run recorded twice", function() report.not_run("other") end)
		end)

		helpers.it("fails only on a failed step and snapshots sanitized copies", function()
			local report = Report.new_report("c")
			report.step("a", "pass", "ok")
			report.step("b", "info", "a b")
			report.step("c", "skip")
			local first = report.result()
			helpers.assert_eq(first, { check = "c", passed = true, steps = { { id = "a", state = "pass", value = "ok" },
				{ id = "b", state = "info", value = "redacted" }, { id = "c", state = "skip" } } })
			first.steps[1].state = "fail"
			helpers.assert_eq(report.result().passed, true)
			report.step("d", "fail")
			helpers.assert_eq(report.result().passed, false)
		end)

		helpers.it("writes the evidence line with its verdict, a not-run check being a skip", function()
			local steps = { { id = "a", state = "pass", value = "1" }, { id = "b", state = "info" } }
			helpers.assert_eq(Report.format_log_line({ check = "c", passed = true, steps = steps }),
				"check=c verdict=pass steps=2 a=pass:1 b=info")
			helpers.assert_eq(Report.format_log_line({ check = "c", passed = false, steps = {} }),
				"check=c verdict=fail steps=0 ")
			helpers.assert_eq(Report.format_log_line({ check = "c", passed = true, not_run = "x", steps = {} }),
				"check=c verdict=skip steps=0 ")
		end)
	end)
end

--- Registers cases of "field check report: translation".
local function token_cases()
	helpers.it("probes a value token without logging its miss, and logs every other miss", function()
		local got = {}
		local translate = Report.translator(function(key) got[#got + 1] = key; return "G" end,
			function(key) return key == V .. "known" end)
		helpers.assert_eq(translate(V .. "known"), "G")
		helpers.assert_eq(translate(V .. "open"), V .. "open")
		helpers.assert_eq(translate("field_check.step.open"), "G")
		helpers.assert_eq(got, { V .. "known", "field_check.step.open" })
		for _, pair in ipairs({ { nil, function() end }, { function() end, nil } }) do
			raises("report.translator(): get and has are required", function()
				Report.translator(pair[1], pair[2])
			end)
		end
	end)

	helpers.it("shows numbers and versions as they are, without a lookup", function()
		local asked = {}
		for _, token in ipairs({ "12", "-3", "1.5", "12.", "16.3.0-ergopti.7", "2.1b" }) do
			helpers.assert_eq({ Report.display_token(token, catalogue({}, asked)) }, { token, true }, token)
		end
		helpers.assert_eq(asked, {})
		helpers.assert_eq({ Report.display_token("3abc", catalogue({})) }, { "3abc", false })
		helpers.assert_eq({ Report.display_token("x1.2", catalogue({})) }, { "x1.2", false })
	end)

	helpers.it("spells each family with its subject, before any exact key", function()
		local cases = {
			{ "http_200_direct", "http_n_direct", "200" }, { "http_404", "http_n", "404" },
			{ "required_https", "required_scheme", "https" }, { "past_3", "past_n", "3" },
			{ "within_2", "within_n", "2" }, { "held_150", "held_n", "150" },
		}
		for _, case in ipairs(cases) do
			local asked = {}
			local translate = catalogue({ [V .. case[2]] = "<{1}>" }, asked)
			helpers.assert_eq({ Report.display_token(case[1], translate) }, { "<" .. case[3] .. ">", true }, case[1])
			helpers.assert_eq(asked, { V .. case[2] }, case[1])
		end
		helpers.assert_eq({ Report.display_token("http_200", catalogue({ [V .. "http_200"] = "OK" })) }, { "OK", true })
	end)

	helpers.it("takes the exact key, else names an open code as a code", function()
		helpers.assert_eq({ Report.display_token("ok", catalogue({ [V .. "ok"] = "fine" })) }, { "fine", true })
		local other = catalogue({ [V .. "other"] = "code {1} ({1})" })
		helpers.assert_eq({ Report.display_token("a%1", other) }, { "code a%1 (a%1)", false })
		helpers.assert_eq({ Report.display_token("zz", catalogue({})) }, { "zz", false })
		helpers.assert_eq({ Report.display_token("zz", function() return nil end) }, { "zz", false })
	end)
end

--- Registers cases of "field check report: translation".
local function rendering_cases()
	helpers.it("names the tokens of a value the catalogue does not spell", function()
		local translate = catalogue({ [V .. "a"] = "A", [V .. "other"] = "code {1}" })
		helpers.assert_eq(Report.unknown_tokens("a+b:c+5", translate), { "b", "c" })
		helpers.assert_eq(Report.unknown_tokens("a", translate), {})
	end)

	helpers.it("joins alternatives and pairs a name with its detail", function()
		local translate = catalogue({ [V .. "reg"] = "Registry", [V .. "blob"] = "Blob", [V .. "direct"] = "Direct" })
		helpers.assert_eq(Report.display_value("reg:direct+blob:direct", translate), "Registry: Direct, Blob: Direct")
		helpers.assert_eq(Report.display_value("reg:blob:direct", translate), "Registry: Blob: Direct")
		helpers.assert_eq(Report.display_value("reg:", translate), "Registry")
		helpers.assert_eq(Report.display_value(":direct", translate), ":direct")
		helpers.assert_eq(Report.display_value(7, translate), "7")
	end)

	helpers.it("labels a run-time step id by its family and a literal one by its own key", function()
		local P = "field_check.step_family."
		local cases = {
			{ "host_github", "host", "github" }, { "server_ollama", "server", "ollama" }, { "tap_keyDown", "tap", "keyDown" },
			{ "idle_timer_2", "idle_timer", "2" }, { "memory_region_4", "memory_region", "4" },
			{ "menu_slowest_1", "menu_slowest", "1" }, { "app_crash_3", "app_crash", "3" },
		}
		for _, case in ipairs(cases) do
			local translate = catalogue({ [P .. case[2]] = "fam {1}" })
			helpers.assert_eq(Report.step_label(case[1], translate), "fam " .. case[3], case[1])
		end
		for _, id in ipairs({ "tap_running", "tap_watchdog", "idle_timer_x", "plain" }) do
			local asked = {}
			helpers.assert_eq(Report.step_label(id, catalogue({ [P .. "tap"] = "fam {1}" }, asked)),
				"field_check.step." .. id)
			helpers.assert_eq(asked, { "field_check.step." .. id }, id)
		end
		helpers.assert_eq(Report.step_label("host_x", catalogue({ ["field_check.step.host_x"] = "own" })), "own")
	end)

	helpers.it("renders the verdict, a blank line and one marked line per step", function()
		local translate = catalogue({ ["field_check.verdict_pass"] = "PASS", ["field_check.verdict_fail"] = "FAIL",
			[V .. "yes"] = "Yes", ["common.label_value"] = "{1} = {2}" })
		local result = { passed = true, steps = { { id = "a", state = "pass", value = "yes" }, { id = "b", state = "fail" },
			{ id = "c", state = "info" }, { id = "d", state = "skip" } } }
		helpers.assert_eq(Report.format_text(result, translate), table.concat({ "PASS", "",
			"✅ field_check.step.a = Yes", "❌ field_check.step.b", "ℹ️ field_check.step.c", "➖ field_check.step.d" }, "\n"))
		helpers.assert_eq(Report.format_text({ passed = false, steps = {} }, translate), "FAIL\n")
	end)
end

--- Registers the "field check report: translation" cases.
local function describe_translation()
	helpers.describe("field check report: translation", function()
		token_cases()
		rendering_cases()
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_records()
	describe_translation()
end
