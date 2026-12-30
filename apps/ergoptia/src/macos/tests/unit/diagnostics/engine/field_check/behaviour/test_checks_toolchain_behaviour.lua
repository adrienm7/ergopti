--- tests/unit/diagnostics/engine/field_check/behaviour/test_checks_toolchain_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Definitions, Toolchain Behaviour
--- DESCRIPTION:
--- The timer bound, the toolchain commands and their limits, and the verdicts read
--- from the signature tools.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_checks_fixture")

local APP = Fixture.APP
local run = Fixture.run
local make_ports = Fixture.make_ports





-- =============================
-- =============================
-- ======= 1/ Toolchain ========
-- =============================
-- =============================

local function toolchain_ports(late_ms)
	local probes = {}
	local ports, world = make_ports({
		timer_probe = function(seconds, callback)
			probes[#probes + 1] = seconds
			callback(late_ms or 0)
		end,
	})
	return ports, world, probes
end

--- The signature and Gatekeeper steps for scripted tool answers.
local function signature(codesign, spctl)
	local ports, world = toolchain_ports()
	world.existing[APP] = true
	world.outputs["/usr/bin/codesign"] = codesign
	world.outputs["/usr/sbin/spctl"] = spctl
	local _, by_id, logged = run("toolchain", ports)
	return by_id.karabiner_signature, by_id.karabiner_gatekeeper, logged
end

local ORIGIN = "origin=Developer ID Application: X (G43BCU2T37)"
local DETRITUS = "a: Disallowed xattr com.apple.FinderInfo found"

helpers.describe("field checks: toolchain steps", function()
	helpers.it("probes a quarter second and fails a timer later than 250 ms", function()
		local function timer(late)
			local ports, _, probes = toolchain_ports(late)
			local _, by_id = run("toolchain", ports)
			helpers.assert_eq(probes, { 0.25 })
			return by_id.timer_late_ms
		end
		helpers.assert_eq(timer(250), "pass:250")
		helpers.assert_eq(timer(250.5), "fail:250")
		helpers.assert_eq(timer(-3), "pass:0")
	end)

	helpers.it("runs its commands in order with their limits, preferring the Apple silicon brew", function()
		local ports, world = toolchain_ports()
		world.existing["/usr/bin/shortcuts"] = true
		world.existing["/opt/homebrew/bin/brew"] = true
		world.existing["/usr/local/bin/brew"] = true
		world.existing[APP] = true
		local _, by_id = run("toolchain", ports)
		helpers.assert_eq(world.commands, {
			"/usr/bin/shortcuts list @5",
			"/usr/bin/shortcuts run ergopti-field-check-absent-shortcut @5",
			"/opt/homebrew/bin/brew --version @20",
			"/usr/bin/codesign --verify --deep --strict --verbose=4 " .. APP .. " @5",
			"/usr/sbin/spctl --assess -vv " .. APP .. " @5",
		})
		helpers.assert_eq(by_id.brew_present, "info:yes")
		helpers.assert_eq(by_id.brew_version, "fail:exit_0")
	end)

	helpers.it("looks for the cask beside the brew it found and names a failed version", function()
		local ports, world = toolchain_ports()
		world.existing["/usr/local/bin/brew"] = true
		world.existing["/usr/local/Caskroom/karabiner-elements"] = true
		world.outputs["/usr/local/bin/brew"] = { 2, "Homebrew 4.6.3" }
		local _, by_id = run("toolchain", ports)
		helpers.assert_eq(by_id.karabiner_cask, "info:installed")
		helpers.assert_eq(by_id.brew_version, "fail:exit_2")
	end)

	helpers.it("names both tools missing", function()
		local list = run("toolchain", (toolchain_ports()))
		helpers.assert_eq(list, {
			"timer_late_ms=pass:0", "shortcuts_cli=fail:no", "shortcuts_list=skip:no_cli",
			"shortcuts_refusal=skip:no_cli", "brew_present=info:no", "brew_version=skip:no_brew",
			"karabiner_cask=skip:no_brew", "karabiner_signature=skip:not_installed",
		})
	end)
end)

helpers.describe("field checks: a tool that answered without a text", function()
	helpers.it("logs that each signature tool wrote nothing", function()
		local _, _, logged = signature({ 0 }, { 0 })
		local said = table.concat(logged, "\n")
		helpers.assert_contains(said, "strict signature verification: exit=0, none")
		helpers.assert_contains(said, "Gatekeeper assessment: exit=0, none")
		for _, tool in ipairs({ "strict signature verification", "Gatekeeper assessment" }) do
			local written = { { 0, "a word" }, { 0, nil, "a word" } }
			for _, answer in ipairs(written) do
				_, _, logged = signature(answer, answer)
				helpers.assert_contains(table.concat(logged, "\n"), tool .. ": exit=0, a word")
			end
		end
	end)

	helpers.it("counts no shortcut", function()
		local ports, world = toolchain_ports()
		world.existing["/usr/bin/shortcuts"] = true
		world.outputs["/usr/bin/shortcuts"] = { 0 }
		local _, by_id = run("toolchain", ports)
		helpers.assert_eq(by_id.shortcuts_list, "pass:0")
	end)
end)

helpers.describe("field checks: signature verdicts", function()
	helpers.it("trusts the app only on a successful, accepted assessment by the pqrs team", function()
		local strict, gate = signature({ 1, DETRITUS }, { 0, "a: accepted", ORIGIN })
		helpers.assert_eq(strict, "info:strict_only:finder_detritus")
		helpers.assert_eq(gate, "pass:accepted")
		strict, gate = signature({ 1, DETRITUS }, { 1, "a: accepted", ORIGIN })
		helpers.assert_eq(strict, "fail:exit_1:finder_detritus")
		helpers.assert_eq(gate, "fail:rejected:exit_1")
		strict, gate = signature({ 1, DETRITUS }, { 0, "a: rejected", ORIGIN })
		helpers.assert_eq(strict, "fail:exit_1:finder_detritus")
		helpers.assert_eq(gate, "fail:rejected:exit_0")
	end)

	helpers.it("never excuses a verification that timed out", function()
		local strict, gate = signature({ nil, DETRITUS }, { 0, "a: accepted", ORIGIN })
		helpers.assert_eq(strict, "fail:timeout")
		helpers.assert_eq(gate, "pass:accepted")
		local _, late = signature({ 0 }, { nil, "a: accepted", ORIGIN })
		helpers.assert_eq(late, "fail:timeout")
	end)

	helpers.it("reads and logs both streams of each tool on separate lines", function()
		local strict, gate, logged = signature(
			{ 1, "one", "code object is not signed at all" },
			{ 3, "source=Alpha", "origin=Developer ID Application: X (ZZZ)" })
		helpers.assert_eq(strict, "fail:exit_1:not_signed")
		helpers.assert_eq(gate, "fail:rejected:alpha")
		helpers.assert_eq(logged, {
			"Karabiner-Elements strict signature verification: exit=1, one | code object is not signed at all",
			"Karabiner-Elements Gatekeeper assessment: exit=3, source=Alpha | "
				.. "origin=Developer ID Application: X (ZZZ)",
		})
	end)
end)
