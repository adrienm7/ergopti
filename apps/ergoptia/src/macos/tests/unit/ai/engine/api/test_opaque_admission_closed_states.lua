--- tests/unit/ai/engine/api/test_opaque_admission_closed_states.lua

--- ==============================================================================
--- MODULE: Opaque Admission — Closed States Stay Closed
--- DESCRIPTION:
--- Once the admission phase accepted or gave up, nothing more is read from the
--- child, and a refusal stays one only while the wrapper says nothing else.
--- ==============================================================================

local helpers = require("tests.helpers")
local Admission = require("ai.engine.api.opaque_network_admission")

local REFUSAL = Admission.refusal_prefix .. "verified:unavailable\n"
local ACCEPTED = Admission.accepted_line .. "\n"
local TOO_LONG = string.rep("x", require("_generated.registry_limits")
	.count("limits", "opaque_admission_frame_bytes") + 1)

--- Asserts a phase reads nothing more, whatever it is handed.
local function assert_closed(phase, label)
	helpers.assert_eq(phase.push("child noise\n"), false, label)
	helpers.assert_eq(phase.push(nil), false, label)
end

helpers.describe("opaque admission after its verdict", function()
	helpers.it("reads nothing once accepted", function()
		local phase = Admission.new()
		helpers.assert_eq(phase.push(ACCEPTED), true)
		assert_closed(phase, "accepted")
	end)

	helpers.it("reads nothing once the wrapper broke the protocol", function()
		for label, lines in pairs({
			["accepted after a refusal"] = REFUSAL .. ACCEPTED,
			["a second refusal"] = REFUSAL .. REFUSAL,
			["unknown refusal facts"] = Admission.refusal_prefix .. "guessed\n",
			["an unknown admission line"] = Admission.accepted_line .. "x\n",
			["a line over the frame"] = TOO_LONG .. "\n",
			["an unfinished line over the frame"] = TOO_LONG,
		}) do
			local phase = Admission.new()
			phase.push(lines)
			assert_closed(phase, label)
			helpers.assert_nil(phase.finish(Admission.refusal_exit_code), label)
		end
	end)
end)

helpers.describe("opaque admission framing", function()
	helpers.it("takes an empty line after a refusal as a whole line", function()
		local phase = Admission.new()
		phase.push(REFUSAL)
		phase.push("\n")
		helpers.assert_eq(phase.finish(Admission.refusal_exit_code).stage, "proxy_resolve")
	end)

	helpers.it("names what it was handed instead of bytes", function()
		local ok, message = pcall(Admission.new().push, 42)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(message):find("admission receives only stderr bytes", 1, true) ~= nil,
			tostring(message))
	end)
end)

helpers.describe("direct fallback marker", function()
	helpers.it("reads a marker that follows another with no stage between them", function()
		local stage = next(Admission.pac_fallback_stages())
		helpers.assert_eq(Admission.pac_fallback_stage(
			Admission.pac_fallback_marker .. Admission.pac_fallback_marker .. stage), stage)
	end)
end)

return true
