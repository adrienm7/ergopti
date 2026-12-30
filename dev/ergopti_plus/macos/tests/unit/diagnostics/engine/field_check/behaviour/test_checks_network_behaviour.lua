--- tests/unit/diagnostics/engine/field_check/behaviour/test_checks_network_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Definitions, Network and Signature Behaviour
--- DESCRIPTION:
--- What the network check hands to the shared runner, and the trust rules that read
--- the signature and Gatekeeper diagnostics.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_checks_fixture")

local with_checks = Fixture.with_checks
local make_ports = Fixture.make_ports





-- ====================================
-- ====================================
-- ======= 1/ Network Bindings ========
-- ====================================
-- ====================================

--- Captures what the network definition hands to the shared runner.
--- @param ports table Ports.
--- @return table deps
local function network_deps(ports)
	local deps
	with_checks(function(Checks)
		local shared = require("core.network.engine.field_check_network")
		local original = shared.run
		shared.run = function(given) deps = given end
		local ok, err = pcall(Checks.network, ports, {}, function() end)
		shared.run = original
		assert(ok, err)
	end)
	return deps
end

helpers.describe("field checks: network bindings", function()
	local PAC = "ProxyAutoConfigEnable : 1\nProxyAutoConfigURLString : http://pac.example/p.pac\n"

	helpers.it("reads the proxy settings with scutil and names a failed read", function()
		local ports, world = make_ports({ relay_policy = function() return "policy" end })
		local deps = network_deps(ports)
		local function settings(code)
			world.outputs["/usr/sbin/scutil --proxy"] = { code, PAC }
			local answer
			deps.proxy_settings(function(given) answer = given end)
			return answer
		end
		helpers.assert_eq(settings(0), { kinds = "pac", pac_url = "http://pac.example/p.pac" })
		helpers.assert_eq(settings(1), { failure = "unreadable" })
		helpers.assert_eq(settings(nil), { failure = "timeout" })
		helpers.assert_eq(world.commands[1], "/usr/sbin/scutil --proxy @5")
		helpers.assert_eq(deps.relay, "policy")
	end)

	helpers.it("passes the ports through and parses the helper only when it succeeded", function()
		local code = 0
		local ports = make_ports({
			relay_policy = function() return {} end,
			fetch_pac = function() end,
			route_plan = function() end,
			relay_probe = function() end,
			network_chain = function(callback) callback(code, "step tls pass trusted\n") end,
		})
		local deps = network_deps(ports)
		helpers.assert_true(deps.fetch_pac == ports.fetch_pac)
		helpers.assert_true(deps.route_plan == ports.route_plan)
		helpers.assert_true(deps.relay_probe == ports.relay_probe)
		local got_code, got_steps
		local function collect(given_code, steps) got_code, got_steps = given_code, steps end
		deps.chain(collect)
		helpers.assert_eq(got_code, 0)
		helpers.assert_eq(got_steps, { tls = { state = "pass", value = "trusted" } })
		code = 2
		deps.chain(collect)
		helpers.assert_eq(got_code, 2)
		helpers.assert_eq(got_steps, {})
	end)

	helpers.it("takes the direct fallback stages from the admission policy", function()
		local deps = network_deps(make_ports({ relay_policy = function() return {} end }))
		local Admission = require("ai.engine.api.opaque_network_admission")
		local stage = next(Admission.pac_fallback_stages())
		helpers.assert_eq(deps.pac_fallback(stage), true)
		helpers.assert_eq(deps.pac_fallback("not_a_stage"), false)
	end)

	helpers.it("refuses to run without the shared relay contract", function()
		local ok, err = pcall(network_deps, make_ports({ relay_policy = function() return nil end }))
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "the shared relay contract is unreadable")
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Signature ========
-- =============================
-- =============================

helpers.describe("field checks: signature diagnostics", function()
	helpers.it("names each known cause with its own token", function()
		with_checks(function(Checks)
			for message, token in pairs({
				["resource fork, Finder information, or similar detritus not allowed"] = "finder_detritus",
				["Disallowed xattr com.apple.FinderInfo"] = "finder_detritus",
				["a sealed resource is missing or invalid"] = "sealed_resource_invalid",
				["nested code is modified or invalid"] = "nested_code_invalid",
				["code object is not signed at all"] = "not_signed",
				["code or signature have been modified"] = "signature_modified",
				["no resources but signature indicates they must be present"] = "resources_missing",
				["resource envelope is obsolete"] = "envelope_obsolete",
				["unsealed contents present in the bundle root"] = "unsealed_root_contents",
				["invalid Info.plist"] = "info_plist_invalid",
				["main executable or Info.plist must be a regular file"] = "main_not_regular",
				["invalid resource directory"] = "resource_dir_invalid",
				["failed to satisfy specified code requirement"] = "requirement_unsatisfied",
				["unsupported format for signature"] = "unsupported_format",
				["CSSMERR_TP_CERT_REVOKED"] = "certificate_revoked",
				["CSSMERR_TP_CERT_EXPIRED"] = "certificate_expired",
				["CSSMERR_TP_NOT_TRUSTED"] = "certificate_not_trusted",
				["No such file or directory"] = "no_such_file",
			}) do
				helpers.assert_eq(Checks.signature_cause("/x: " .. message .. " (y)"), token, message)
			end
			helpers.assert_nil(Checks.signature_cause("invalid InfoXplist"), "messages are literal text")
			helpers.assert_nil(Checks.signature_cause(nil))
			helpers.assert_eq(Checks.signature_cause("hello\nnot found: No such file or directory\n"
				.. "code object is not signed at all"), "no_such_file", "the first line with a cause wins")
		end)
	end)

	helpers.it("calls a diagnostic benign only when Finder detritus is all it knows", function()
		with_checks(function(Checks)
			local finder = "Disallowed xattr com.apple.FinderInfo found"
			helpers.assert_eq(Checks.only_finder_detritus(finder .. "\nfile: x"), true)
			helpers.assert_eq(Checks.only_finder_detritus("unknown words"), false)
			helpers.assert_eq(Checks.only_finder_detritus(nil), false)
			helpers.assert_eq(Checks.only_finder_detritus(finder .. " invalid Info.plist"), false)
			helpers.assert_eq(Checks.only_finder_detritus("invalid Info.plist\n" .. finder), false)
		end)
	end)
end)

helpers.describe("field checks: signature verdicts and excerpt", function()
	helpers.it("reads Gatekeeper's verdict, source and team", function()
		with_checks(function(Checks)
			local accepted, source, team = Checks.parse_assessment(
				"/a: accepted\nsource=  Notarized Developer-ID!\norigin=Developer ID: X (ABC123)\n")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(source, "notarized_developer_id")
			helpers.assert_eq(team, "ABC123")
			helpers.assert_eq(Checks.parse_assessment("/a: accepted"), true)
			helpers.assert_eq(Checks.parse_assessment("/a: accepted  \nx"), true)
			helpers.assert_eq(Checks.parse_assessment("/a: acceptedly"), false)
			helpers.assert_eq(Checks.parse_assessment("/a: rejected"), false)
			local _, long = Checks.parse_assessment("source=" .. string.rep("a", 40))
			helpers.assert_eq(long, string.rep("a", 30))
			local _, none, no_team = Checks.parse_assessment("source=!!!")
			helpers.assert_nil(none)
			helpers.assert_nil(no_team)
		end)
	end)

	helpers.it("bounds the excerpt exactly at its line and length limits", function()
		with_checks(function(Checks)
			local function lines(count)
				local out = {}
				for index = 1, count do out[index] = "l" .. index end
				return table.concat(out, "\n")
			end
			local twelve = "l1 | l2 | l3 | l4 | l5 | l6 | l7 | l8 | l9 | l10 | l11 | l12"
			helpers.assert_eq(Checks.diagnostic_excerpt(lines(12) .. "\n   \n", "/App"), twelve)
			helpers.assert_eq(Checks.diagnostic_excerpt(lines(14), "/App"), twelve .. " | …")
			local exact = string.rep("x", 200)
			helpers.assert_eq(Checks.diagnostic_excerpt(exact, "/App"), exact)
			helpers.assert_eq(Checks.diagnostic_excerpt(exact .. "y", "/App"), exact .. "…")
			helpers.assert_eq(Checks.diagnostic_excerpt("/App/App: /App/x", "/App"), "<app><app>: <app>/x")
			helpers.assert_eq(Checks.diagnostic_excerpt(" \n", "/App"), "none")
			helpers.assert_eq(Checks.diagnostic_excerpt(nil, "/App"), "none")
		end)
	end)
end)
