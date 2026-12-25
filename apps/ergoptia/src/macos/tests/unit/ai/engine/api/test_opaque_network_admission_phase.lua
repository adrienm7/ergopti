--- tests/unit/ai/engine/api/test_opaque_network_admission_phase.lua

--- ==============================================================================
--- MODULE: Opaque Admission Phase Framing
--- DESCRIPTION:
--- Pins the wire protocol shared with the shell, the bounded line framing and
--- the single terminal receipt of one admission phase.
--- ==============================================================================

local helpers = require("tests.helpers")
local Admission = require("ai.engine.api.opaque_network_admission")

local ACCEPTED = "__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted"
local REFUSED = "__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:"
local VERIFIED = REFUSED .. "verified:unavailable\n"
local LIMIT = require("_generated.registry_limits").count("limits", "opaque_admission_frame_bytes")

local function refused_phase()
	local phase = Admission.new()
	helpers.assert_eq(phase.push(VERIFIED), true)
	return phase
end

local function assert_receipt(receipt, provenance)
	helpers.assert_eq(receipt.stage, "proxy_resolve")
	helpers.assert_eq(receipt.proxy_resolution_status, "unavailable")
	helpers.assert_eq(receipt.failure_provenance, provenance)
end

helpers.describe("opaque admission protocol", function()
	helpers.it("keeps the constants the shell prints", function()
		helpers.assert_eq(Admission.accepted_line, ACCEPTED)
		helpers.assert_eq(Admission.refusal_prefix, REFUSED)
		helpers.assert_eq(Admission.refusal_exit_code, 78)
		helpers.assert_eq(Admission.pac_fallback_marker, "__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:")
	end)

	helpers.it("mints the receipt of each refusal fact pair, split anywhere", function()
		assert_receipt(refused_phase().finish(78), "verified")
		local phase = Admission.new()
		local line = REFUSED .. "unavailable:unavailable\n"
		helpers.assert_eq(phase.push(line:sub(1, 10)), true)
		helpers.assert_eq(phase.push(line:sub(11)), true)
		assert_receipt(phase.finish(78), "unavailable")
	end)

	helpers.it("answers one terminal call only, and takes no bytes after it", function()
		local phase = refused_phase()
		assert_receipt(phase.finish(78), "verified")
		helpers.assert_nil(phase.finish(78))
		helpers.assert_eq(phase.push("late\n"), false)
		local other = refused_phase()
		helpers.assert_nil(other.finish(1))
		helpers.assert_nil(other.finish(78), "the first terminal is the only one")
	end)

	helpers.it("needs the refusal exit code and a complete last line", function()
		for _, code in ipairs({ 0, 77, 79 }) do helpers.assert_nil(refused_phase().finish(code)) end
		local phase = refused_phase()
		helpers.assert_eq(phase.push("unterminated"), true)
		helpers.assert_nil(phase.finish(78))
		helpers.assert_nil(Admission.new().finish(78))
	end)

	helpers.it("keeps the receipt across later ordinary lines", function()
		local phase = refused_phase()
		helpers.assert_eq(phase.push("some child text\n"), true)
		assert_receipt(phase.finish(78), "verified")
	end)
end)

helpers.describe("opaque admission framing limits", function()
	helpers.it("closes admission at acceptance", function()
		local phase = Admission.new()
		helpers.assert_eq(phase.push("noise\n" .. ACCEPTED .. "\n" .. VERIFIED), true)
		helpers.assert_eq(phase.push(VERIFIED), false)
		helpers.assert_nil(phase.finish(78))
	end)

	helpers.it("invalidates contradictory, unknown and repeated frames", function()
		local cases = {
			refused_then_accepted = VERIFIED .. ACCEPTED .. "\n",
			refused_twice = VERIFIED .. VERIFIED,
			unknown_facts = VERIFIED:gsub("verified:unavailable", "verified:selected"),
			unknown_facts_after = REFUSED .. "unknown:unavailable\n" .. VERIFIED,
			unknown_frame = "__ERGOPTI_OPAQUE_ADMISSION_V1__:other\n" .. VERIFIED,
		}
		for label, bytes in pairs(cases) do
			local phase = Admission.new()
			helpers.assert_eq(phase.push(bytes), false, label)
			helpers.assert_eq(phase.push(VERIFIED), false, label)
			helpers.assert_nil(phase.finish(78), label)
		end
	end)

	helpers.it("bounds a line to the registered frame size, terminated or not", function()
		helpers.assert_eq(Admission.new().push(string.rep("x", LIMIT) .. "\n"), true)
		helpers.assert_eq(Admission.new().push(string.rep("x", LIMIT)), true)
		for _, bytes in ipairs({ string.rep("x", LIMIT + 1) .. "\n", string.rep("x", LIMIT + 1) }) do
			local phase = refused_phase()
			helpers.assert_eq(phase.push(bytes), false)
			helpers.assert_eq(phase.push("\n"), false)
			helpers.assert_nil(phase.finish(78))
		end
	end)

	helpers.it("rejects anything but bytes", function()
		local phase = Admission.new()
		helpers.assert_true(not pcall(phase.push, 7))
		helpers.assert_true(not pcall(phase.push, nil))
	end)
end)

return true
