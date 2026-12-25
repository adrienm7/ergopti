--- tests/unit/ai/engine/mlx/test_bootstrap_diagnosis_wording.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Diagnosis Wording
--- DESCRIPTION:
--- The sentence, the quoted proof and the dialog paragraphs of each cause. The
--- translator is replaced by one that shows the key and its arguments, and the
--- last case checks that every key used here has an English text.
--- ==============================================================================

local helpers = require("tests.helpers")
local I18N = "core.i18n.engine.i18n"

-- Every key the scenario of one speaking() call asked for.
local used

--- Runs a scenario with the visible translator.
local function speaking(callback)
	return function()
		used = {}
		helpers.with_fresh_modules({ I18N, "ai.engine.local_servers.mlx_bootstrap_diagnosis" }, function()
			package.loaded[I18N] = {
				get = function(key) used[key] = true; return "<" .. key .. ">" end,
				format = function(key, ...)
					used[key] = true
					return "<" .. key .. "|" .. table.concat({ ... }, "|") .. ">"
				end,
			}
			callback(require("ai.engine.local_servers.mlx_bootstrap_diagnosis"))
		end)
	end
end

local SENTENCES = {
	{ { kind = "permission", path = "/x" }, "<mlx.cause_permission|/x>" },
	{ { kind = "permission" }, "<mlx.cause_permission_generic>" },
	{ { kind = "unsupported", machine = "Intel" }, "<mlx.cause_unsupported|Intel>" },
	{ { kind = "unsupported" }, "<mlx.cause_unsupported|?>" },
	{ { kind = "foreign_path", path = "/x" }, "<mlx.cause_foreign_path|/x>" },
	{ { kind = "venv_not_native", archs = "x86_64" }, "<mlx.cause_venv_not_native|x86_64>" },
	{ { kind = "venv_not_native" }, "<mlx.cause_venv_not_native|?>" },
	{ { kind = "developer_tools" }, "<mlx.cause_developer_tools|<mlx.repair_button>>" },
	{ { kind = "gatekeeper" }, "<mlx.cause_gatekeeper>" },
	{ { kind = "disk_full" }, "<mlx.cause_disk_full>" },
	{ { kind = "import_failed" }, "<mlx.cause_import>" },
	{ { kind = "python" }, "<mlx.cause_python>" },
	{ { kind = "certificate" }, "<network.failure.certificate>" },
	{ { kind = "proxy" }, "<network.failure.proxy>" },
	{ { kind = "host_blocked" }, "<network.failure.host_blocked>" },
	{ { kind = "offline" }, "<network.failure.offline>" },
	{ { kind = "network_unknown" }, "<network.failure.unknown>" },
	{ { kind = "no_native_python" }, "<mlx.cause_no_native_python>" },
	{ { kind = "exit", exit_code = 137 }, "<mlx.cause_exit|137>" },
	{ { kind = "exit" }, "<mlx.cause_exit|?>" },
	{ { kind = "permission", path = "/x", network_report = { message_key = "network.failure.timeout" } }, "<network.failure.timeout>" },
}

helpers.describe("MLX diagnosis wording: sentence", function()
	helpers.it("names each cause with its own message and arguments", speaking(function(Diagnosis)
		for _, case in ipairs(SENTENCES) do
			helpers.assert_eq(Diagnosis.cause_sentence(case[1]), case[2])
		end
	end))

	helpers.it("falls back to the unknown exit without a usable cause", speaking(function(Diagnosis)
		helpers.assert_eq(Diagnosis.cause_sentence(nil), "<mlx.cause_exit|?>")
		helpers.assert_eq(Diagnosis.cause_sentence("cause"), "<mlx.cause_exit|?>")
		helpers.assert_eq(Diagnosis.cause_sentence({ kind = "python", network_report = "report" }), "<mlx.cause_python>")
	end))

	helpers.it("describes the machine from the probes that answered", speaking(function(Diagnosis)
		helpers.assert_eq(Diagnosis.describe_machine("x86_64", 13), "<mlx.machine_intel>, macOS 13")
		helpers.assert_eq(Diagnosis.describe_machine("arm64", 12), "<mlx.machine_apple_silicon>, macOS 12")
		helpers.assert_eq(Diagnosis.describe_machine(nil, 13), "macOS 13")
		helpers.assert_eq(Diagnosis.describe_machine("arm64", nil), "<mlx.machine_apple_silicon>")
		helpers.assert_eq(Diagnosis.describe_machine("ppc", "unknown"), "")
	end))
end)

helpers.describe("MLX diagnosis wording: proof", function()
	helpers.it("quotes the failing line after the sentence", speaking(function(Diagnosis)
		helpers.assert_eq(Diagnosis.summary({ kind = "python", line = "bad" }), "<mlx.cause_python> <mlx.repair_detail|bad>")
	end))

	helpers.it("quotes nothing without a line, or when the sentence says it all", speaking(function(Diagnosis)
		helpers.assert_eq(Diagnosis.summary({ kind = "python" }), "<mlx.cause_python>")
		helpers.assert_eq(Diagnosis.summary({ kind = "python", line = "" }), "<mlx.cause_python>")
		helpers.assert_eq(Diagnosis.summary({ kind = "python", line = 7 }), "<mlx.cause_python>")
		helpers.assert_eq(Diagnosis.summary({ kind = "unsupported", machine = "m", line = "bad" }), "<mlx.cause_unsupported|m>")
		helpers.assert_eq(Diagnosis.summary({ kind = "foreign_path", path = "/x", line = "bad" }), "<mlx.cause_foreign_path|/x>")
		helpers.assert_eq(Diagnosis.summary(nil), "<mlx.cause_exit|?>")
	end))

	helpers.it("cuts a proof only past 240 characters", speaking(function(Diagnosis)
		local whole = ("x"):rep(240)
		helpers.assert_eq(Diagnosis.summary({ kind = "python", line = whole }), "<mlx.cause_python> <mlx.repair_detail|" .. whole .. ">")
		helpers.assert_eq(Diagnosis.summary({ kind = "python", line = whole .. "yz" }),
			"<mlx.cause_python> <mlx.repair_detail|" .. whole .. "…>")
	end))
end)

helpers.describe("MLX diagnosis wording: dialog", function()
	local REPAIR = "\n\n<mlx.repair_action|/venv|<mlx.repair_button>>"

	helpers.it("explains the repair of a repairable cause and names the log", speaking(function(Diagnosis)
		helpers.assert_eq(Diagnosis.describe({ kind = "python", line = "bad", repairable = true }, { venv = "/venv", log_path = "/log" }),
			"<mlx.cause_python>\n<mlx.repair_detail|bad>" .. REPAIR .. "\n\n<mlx.repair_log|/log>")
		helpers.assert_eq(Diagnosis.describe({ kind = "disk_full", repairable = true }, { venv = "/venv", log_path = "" }),
			"<mlx.cause_disk_full>" .. REPAIR)
	end))

	helpers.it("promises no repair that the button does not make", speaking(function(Diagnosis)
		for _, kind in ipairs({ "certificate", "proxy", "host_blocked", "offline", "network_unknown" }) do
			local cause = { kind = kind, repairable = true }
			helpers.assert_eq(Diagnosis.describe(cause, { venv = "/venv" }), Diagnosis.cause_sentence(cause), kind)
		end
		helpers.assert_eq(Diagnosis.describe({ kind = "disk_full", repairable = true,
			network_report = { message_key = "network.failure.disk" } }, { venv = "/venv" }), "<network.failure.disk>")
		helpers.assert_eq(Diagnosis.describe({ kind = "python", repairable = false }, { venv = "/venv" }), "<mlx.cause_python>")
		helpers.assert_eq(Diagnosis.describe({ kind = "python", repairable = true }, { venv = 7 }), "<mlx.cause_python>")
	end))

	helpers.it("offers the other backends to an unsupported Mac", speaking(function(Diagnosis)
		helpers.assert_eq(Diagnosis.describe({ kind = "unsupported", machine = "m", repairable = true }, { venv = "/venv" }),
			"<mlx.cause_unsupported|m>\n\n<mlx.cause_unsupported_alternatives>")
	end))

	helpers.it("works without options or a cause", speaking(function(Diagnosis)
		helpers.assert_eq(Diagnosis.describe({ kind = "python", repairable = true }), "<mlx.cause_python>")
		helpers.assert_eq(Diagnosis.describe({ kind = "python", repairable = true }, "options"), "<mlx.cause_python>")
		helpers.assert_eq(Diagnosis.describe(nil, { venv = "/venv", log_path = 7 }), "<mlx.cause_exit|?>")
	end))

	helpers.it("has an English text for every message it can ask", speaking(function(Diagnosis)
		for _, case in ipairs(SENTENCES) do
			Diagnosis.describe({ kind = case[1].kind, line = "bad", repairable = true, network_report = case[1].network_report },
				{ venv = "/venv", log_path = "/log" })
			Diagnosis.cause_sentence(case[1])
		end
		Diagnosis.describe_machine("arm64")
		Diagnosis.describe_machine("x86_64")
		local missing, count = {}, 0
		helpers.with_fresh_modules({ "core.i18n.engine.locale" }, function()
			local Locale = require("core.i18n.engine.locale")
			Locale.set_locale("en")
			for key in pairs(used) do
				count = count + 1
				local text = Locale.get(key)
				if type(text) ~= "string" or text == "" or text == key then missing[#missing + 1] = key end
			end
		end)
		helpers.assert_eq(missing, {}, "a renamed key would show the user its name")
		helpers.assert_true(count >= 20, "the scenario asked for too few messages: " .. count)
	end))
end)
