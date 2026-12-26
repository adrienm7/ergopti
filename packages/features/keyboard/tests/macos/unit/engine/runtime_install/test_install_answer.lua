--- tests/unit/keyboard/engine/runtime_install/test_install_answer.lua

--- ==============================================================================
--- MODULE: Owned Runtime Install Answer
--- DESCRIPTION:
--- What each answer line of the signed launcher is read as, for the install and
--- the repair: the reason, the detail the log shows and the closed cause the
--- field report carries.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local MODULE = "keyboard.adapters.runtime.install"
local TRAIL = "started,refused-source-root:Worker.swift:12,refused-second:Other.swift:3,ended"

--- Asserts what each { code, stdout, ...expected } case is read as.
local function assert_answers(parser, cases)
	Harness.with_module(MODULE, function(Install)
		for index, case in ipairs(cases) do
			helpers.assert_eq(table.pack(Install[parser](case[1], case[2])), case[3],
				parser .. " case " .. index .. ": " .. tostring(case[2]))
		end
	end)
end

--- The packed answer of a refusal, with its detail and its cause.
local function refusal(reason, detail, cause)
	return { false, reason, detail, cause, n = cause and 4 or 3 }
end

--- The same, whose cause is answered although there is none.
local function without_cause(reason, detail)
	return { false, reason, detail, nil, n = 4 }
end

helpers.describe("owned runtime install answer: the helper's result", function()
	helpers.it("reads a full success, a half-finished install and an unknown result", function()
		local head = "OWNED_RUNTIME_INSTALL|1|"
		local installed = "files-published-services-observed-staging-retired"
		local pending = "files-published-service-cleanup-pending"
		local unfinished = "the runtime files were published but a service step did not finish"
		assert_answers("parse", {
			{ 0, head .. installed .. "\n", { true, n = 1 } },
			{ 0, head .. installed, { true, n = 1 } },
			{ 0, head .. pending .. "\n", without_cause("install_cleanup_pending", unfinished) },
			{ 0, head .. pending .. "|" .. TRAIL .. "\n",
				refusal("install_cleanup_pending", unfinished .. ", trail " .. TRAIL, "source-root") },
			{ 0, head .. installed .. "|" .. TRAIL .. "\n",
				refusal("install_unanswered", "unknown helper result " .. installed .. "|" .. TRAIL) },
			{ 0, head .. "other\n", refusal("install_unanswered", "unknown helper result other") },
			{ 1, head .. installed .. "\n", refusal("install_unanswered", "unexpected answer: " .. head .. installed) },
			{ nil, head .. installed .. "\n", refusal("install_unanswered", "unexpected answer: " .. head .. installed) },
			{ 0, "", refusal("install_unanswered", "unexpected answer: ") },
			{ 0, head .. installed .. "\nmore\n", refusal("install_unanswered", "no answer line") },
			{ 0, nil, refusal("install_unanswered", "no answer line") },
			{ 0, 5, refusal("install_unanswered", "no answer line") },
		})
	end)

	helpers.it("reads the repair's own results and never the install's", function()
		local head = "OWNED_RUNTIME_REPAIR|1|"
		local unfinished = "a service of the installed runtime was restarted but another step did not finish"
		assert_answers("parse_repair", {
			{ 0, head .. "service-repaired-observed\n", { true, n = 1 } },
			{ 0, head .. "service-repair-pending\n", without_cause("repair_pending", unfinished) },
			{ 0, head .. "service-repair-pending|" .. TRAIL .. "\n",
				refusal("repair_pending", unfinished .. ", trail " .. TRAIL, "source-root") },
			{ 1, "OWNED_RUNTIME_REPAIR_REQUEST|1|cancelled\n", { false, "install_cancelled", nil, n = 3 } },
			{ 75, "OWNED_RUNTIME_REPAIR_REQUEST|1|failed|77|helper\n", without_cause("install_refused",
				"the staged helper failed its checks or refused the repair (the installed runtime is not this release's"
				.. " exact copy, or an owned service file is not Ergopti's own) at step helper") },
			{ 1, "OWNED_RUNTIME_INSTALL_REQUEST|1|cancelled\n",
				refusal("install_unanswered", "unexpected answer: OWNED_RUNTIME_INSTALL_REQUEST|1|cancelled") },
		})
	end)
end)

helpers.describe("owned runtime install answer: a refused request", function()
	helpers.it("gives each launcher refusal its reason and its token", function()
		local reasons = {
			launcher_unsigned = "install_launcher_unsigned",
			launcher_signature_invalid = "install_launcher_signature",
			launcher_code_unavailable = "install_launcher_signature",
			launcher_requirement_unavailable = "install_launcher_signature",
			launcher_requirement_mismatch = "install_launcher_identity",
			launcher_identifier_mismatch = "install_launcher_identity",
			launcher_not_app_bundle = "install_launcher_identity",
			launcher_process_identity = "install_launcher_identity",
			launcher_stage_location = "install_launcher_identity",
			launcher_leaf_changed = "install_launcher_changed",
			launcher_image_changed = "install_launcher_changed",
			launcher_path_mismatch = "install_launcher_location",
			launcher_tree_refused = "install_launcher_location",
			launcher_executable_refused = "install_launcher_location",
			launcher_path_translocated = "install_launcher_translocated",
		}
		local cases = {}
		for token, reason in pairs(reasons) do
			for _, relayed in ipairs({ token, token .. "-status--67054" }) do
				cases[#cases + 1] = { 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|" .. relayed .. "\n",
					refusal(reason, relayed, relayed) }
			end
		end
		assert_answers("parse", cases)
	end)

	helpers.it("tells an unknown launcher refusal from another refusal", function()
		local head = "OWNED_RUNTIME_INSTALL_REQUEST|1|"
		assert_answers("parse", {
			{ 77, head .. "refused|launcher_new-guard\n",
				refusal("install_unanswered", "unknown launcher refusal launcher_new-guard", "launcher_new-guard") },
			{ 77, head .. "refused|artifact_download_absent\n",
				refusal("install_refused", "artifact_download_absent", "artifact_download_absent") },
			{ 1, head .. "cancelled\n", { false, "install_cancelled", nil, n = 3 } },
			{ 1, head .. "postponed\n", refusal("install_unanswered", "unexpected answer: " .. head .. "postponed") },
		})
	end)
end)

helpers.describe("owned runtime install answer: a failed administrator shell", function()
	helpers.it("names the status, the step and the helper's trail", function()
		local head = "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|"
		local refused = "the staged helper failed its checks or refused the install"
			.. " (an earlier install is still on this Mac)"
		local pending, shell = "the helper left cleanup pending", "administrator shell status "
		local traced = " at step helper, trail " .. TRAIL
		assert_answers("parse", {
			{ 75, head .. "77\n", without_cause("install_refused", refused) },
			{ 75, head .. "77|helper\n", without_cause("install_refused", refused .. " at step helper") },
			{ 75, head .. "77|helper|" .. TRAIL .. "\n", refusal("install_refused", refused .. traced, "source-root") },
			{ 75, head .. "77|install_busy\n",
				refusal("install_busy", "another install's helper still holds its journal, so nothing was stopped or removed") },
			{ 75, head .. "75\n", without_cause("install_cleanup_pending", pending) },
			{ 75, head .. "75|helper\n", without_cause("install_cleanup_pending", pending .. " at step helper") },
			{ 75, head .. "75|helper|" .. TRAIL .. "\n",
				refusal("install_cleanup_pending", pending .. traced, "source-root") },
			{ 75, head .. "78|driver\n",
				refusal("install_driver_failed", "the kept VirtualHIDDevice package failed its digest check as root") },
			{ 75, head .. "79|driver\n",
				refusal("install_driver_failed", "the kept VirtualHIDDevice package failed its signature check as root") },
			{ 75, head .. "1\n", without_cause("install_failed", shell .. "1") },
			{ 75, head .. "-9|install_busy\n", without_cause("install_failed", shell .. "-9 at step install_busy") },
			{ 75, head .. "1|helper|" .. TRAIL .. "\n", refusal("install_failed", shell .. "1" .. traced, "source-root") },
			{ 75, head .. "signal\n", without_cause("install_failed", shell .. "signal") },
			{ 75, head .. "1|helper|a b\n", refusal("install_unanswered", "unexpected answer: " .. head .. "1|helper|a b") },
		})
	end)

	helpers.it("reads no answer in a line that only ends like one", function()
		local cases = {}
		for _, answer in ipairs({
			"|1|files-published-services-observed-staging-retired", "|1|files-published-service-cleanup-pending|" .. TRAIL,
			"_REQUEST|1|cancelled", "_REQUEST|1|refused|launcher_unsigned", "_REQUEST|1|failed|1",
			"_REQUEST|1|failed|1|helper", "_REQUEST|1|failed|1|helper|" .. TRAIL,
		}) do
			local line = "note: OWNED_RUNTIME_INSTALL" .. answer
			cases[#cases + 1] = { 0, line .. "\n", refusal("install_unanswered", "unexpected answer: " .. line) }
		end
		assert_answers("parse", cases)
	end)
end)

helpers.describe("owned runtime install answer: the closed cause", function()
	helpers.it("takes the first refusal, or else the last note, without its source line", function()
		local cases = {
			{ TRAIL, "source-root" },
			{ "started,refused-destination@Owner.swift:62", "destination" },
			{ "started,publish-failed", "publish-failed" },
			{ "failed:Owner.swift", "failed:Owner.swift" },
			{ "mutated", "mutated" },
			{ "refused-a b%c_1.2+3", "abc_1.2+3" },
			{ ",", nil }, { "%%", nil }, { "", nil }, { nil, nil }, { 5, nil },
		}
		Harness.with_module(MODULE, function(Install)
			for index = 1, 11 do
				helpers.assert_eq(Install.trail_cause(cases[index][1]), cases[index][2], "case " .. index)
			end
			local limit = require("diagnostics.engine.field_check.report").MAX_VALUE_LENGTH
			local long = "abcdefghij" .. string.rep("x", limit)
			helpers.assert_eq(Install.trail_cause("refused-" .. long), long:sub(1, limit))
		end)
	end)
end)
