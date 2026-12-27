--- tests/unit/keyboard/engine/text_and_network/test_download_route_and_evidence.lua

--- ==============================================================================
--- MODULE: Remap Download Refusals and Caps Lock Evidence (macOS)
--- DESCRIPTION:
--- Two small answers another owner reports to a person: why a remap download
--- never started or never left the Mac, and how often the physical Ctrl+Caps
--- Lock chord was seen in this session.
---
--- COVERAGE:
--- 1. A refused proxy route is named also when the shell's last line has no
---    line end; a route that cannot be built answers its reason and no command.
--- 2. A session starts with no press and no delivery, and counts them apart.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local NETWORK_ENV = "ai.engine.api.network_env"

--- Loads the route with a prelude double and a file reader over the real files.
local function with_route(prelude, scenario)
	Recorded.with("keyboard.engine.network_download", {
		[NETWORK_ENV] = { opaque_prelude = prelude },
		["core.fs.engine.paths"] = { shared = function(rel) return helpers.shared(rel) end },
		["core.fs.adapters.file_system"] = { read = Recorded.read_file },
	}, scenario)
end





-- =====================================
-- =====================================
-- ======= 1/ The download route =======
-- =====================================
-- =====================================

helpers.describe("Remap download route refusals", function()
	helpers.it("names a refused route whether or not its line is finished", function()
		with_route(function() return "" end, function(route)
			local Admission = require("ai.engine.api.opaque_network_admission")
			local refusal, code = Admission.refusal_prefix .. "verified:unavailable", Admission.refusal_exit_code
			local cause = Admission.report({ stage = "proxy_resolve", proxy_resolution_status = "unavailable",
				failure_provenance = "verified" }, {}).cause
			helpers.assert_eq(type(cause), "string")
			for _, stderr in ipairs({ refusal, refusal .. "\n" }) do
				local described = route.describe_failure(code, stderr)
				helpers.assert_eq(described, "the proxy route could not be resolved (" .. cause .. ")")
			end
			for _, own in ipairs({ { code, nil }, { code, 7 }, { 6, refusal }, { nil, refusal } }) do
				helpers.assert_nil(route.describe_failure(own[1], own[2]), "curl's own failure keeps its own words")
			end
		end)
	end)

	helpers.it("answers why the route cannot be built, and no command to run", function()
		with_route(function() return nil, "no shared policy" end, function(route)
			helpers.assert_eq({ route.command("REMAP", { "-L" }) }, { nil, "no shared policy" })
		end)
	end)

	helpers.it("refuses a download without its curl arguments", function()
		with_route(function(tag, options)
			helpers.assert_eq({ tag, options }, { "REMAP", { pac_probe_client = "karabiner" } })
			return "prelude;"
		end, function(route)
			local ok, err = pcall(route.command, "REMAP", nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "a remap download needs its curl arguments")
			local shell, args, describe = route.command("REMAP", { "-L", "https://x" })
			helpers.assert_eq(shell, "/bin/sh")
			helpers.assert_eq(args, { "-c", 'prelude;exec /usr/bin/curl "$@"', "REMAP", "-L", "https://x" })
			helpers.assert_true(describe == route.describe_failure)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ The Caps Lock chord =======
-- ======================================
-- ======================================

helpers.describe("Ctrl+Caps Lock evidence", function()
	helpers.it("starts at nothing seen and counts presses and deliveries apart", function()
		helpers.with_fresh_modules({ "keyboard.engine.keys.capslock_chord_evidence" }, function()
			local evidence = require("keyboard.engine.keys.capslock_chord_evidence")
			helpers.assert_eq(evidence.counts(), { presses = 0, deliveries = 0 })
			evidence.note_press()
			evidence.note_press()
			evidence.note_delivery()
			helpers.assert_eq(evidence.counts(), { presses = 2, deliveries = 1 })
			evidence.reset()
			helpers.assert_eq(evidence.counts(), { presses = 0, deliveries = 0 })
		end)
	end)
end)
