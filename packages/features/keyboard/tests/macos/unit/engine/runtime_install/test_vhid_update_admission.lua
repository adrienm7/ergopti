--- tests/unit/keyboard/engine/runtime_install/test_vhid_update_admission.lua

--- ==============================================================================
--- MODULE: VirtualHIDDevice Update Pin And Privileged Shell
--- DESCRIPTION:
--- Which driver pin is complete, the whole shell the administrator prompt runs,
--- and what each osascript failure is read as.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")
local AppDirs = require("core.fs._generated.app_dirs")

local MODULE = "keyboard.adapters.runtime.vhid_update"
local FILE = "driver-1.pkg"
local URL = "https://example.org/r/driver-1.pkg"
local DIGEST = string.rep("ab", 32)

--- A complete driver pin with some fields replaced.
--- @param changes table|nil Replacements; the value `false` removes the field.
local function pin(changes)
	local candidate = { version = "8.5.0", team_identifier = "G43BCU2T37", file_name = FILE, source_url = URL,
		sha256 = DIGEST, size = 4096 }
	for key, value in pairs(changes or {}) do candidate[key] = value or nil end
	return candidate
end

helpers.describe("VirtualHIDDevice driver update: the pin", function()
	helpers.it("is complete only with every field well formed", function()
		local refused = {
			{ version = false }, { version = 8 }, { version = "8.5" }, { version = "8.5.0-beta" },
			{ team_identifier = false }, { team_identifier = 5 }, { team_identifier = "g43bcu2t37" },
			{ team_identifier = "G43BCU2T3" }, { team_identifier = "G43BCU2T377" },
			{ file_name = false }, { file_name = 5 },
			{ file_name = "driver-1.dmg", source_url = "https://example.org/r/driver-1.dmg" },
			{ source_url = false }, { source_url = 5 }, { source_url = "http://example.org/r/" .. FILE },
			{ source_url = "https://example.org/a'b/" .. FILE }, { source_url = 'https://example.org/a"b/' .. FILE },
			{ source_url = "https://example.org/a\\b/" .. FILE }, { source_url = "https://example.org/a b/" .. FILE },
			{ source_url = URL .. "?x" }, { source_url = "https://example.org/r/driver-1xpkg" },
			{ sha256 = false }, { sha256 = 5 }, { sha256 = string.rep("a", 63) }, { sha256 = DIGEST .. "a" },
			{ sha256 = string.rep("zz", 32) }, { sha256 = DIGEST:upper() },
			{ size = false }, { size = 0 }, { size = 1.5 }, { size = "4096" },
		}
		Harness.with_module(MODULE, function(Update)
			helpers.assert_eq(Update.complete_pin(pin()), true)
			helpers.assert_eq(Update.complete_pin(pin({ size = 1 })), true, "a one-byte package")
			helpers.assert_eq(Update.complete_pin(nil), false)
			helpers.assert_eq(Update.complete_pin("8.5.0"), false)
			for index, changes in ipairs(refused) do
				helpers.assert_eq(Update.complete_pin(pin(changes)), false, "case " .. index)
			end
		end)
	end)

	helpers.it("keeps each driver version in its own folder", function()
		Harness.with_module(MODULE, function(Update)
			helpers.assert_eq(Update.home_for("8.5.0"),
				"~/" .. AppDirs.macos.support_relative .. "/RemapRuntime/VirtualHIDDevice/8.5.0")
		end)
	end)
end)

-- What the administrator prompt runs for the package /p/it's.pkg.
local ROOT_SCRIPT = table.concat({
	[[set -eu]],
	[[work=$(/usr/bin/mktemp -d /private/tmp/own-folder.XXXXXX)]],
	[[trap '/bin/rm -rf "$work"' EXIT]],
	[[/bin/cp -X '/p/it'\''s.pkg' "$work/driver.pkg"]],
	[[digest=$(/usr/bin/shasum -a 256 "$work/driver.pkg" | /usr/bin/cut -d' ' -f1)]],
	[[[ "$digest" = ]] .. DIGEST .. [[ ] || exit 78]],
	[[signature=$(/usr/sbin/pkgutil --check-signature "$work/driver.pkg") || exit 79]],
	[[printf '%s\n' "$signature" | /usr/bin/grep -q]]
		.. [[ '^ *Status: signed by a developer certificate issued by Apple' || exit 79]],
	[[printf '%s\n' "$signature" | /usr/bin/grep -Eq]]
		.. [[ '^ *1\. Developer ID Installer: .*\(G43BCU2T37\)$' || exit 79]],
	[[/usr/sbin/installer -pkg "$work/driver.pkg" -target /]],
}, "; ")

--- The command with the name of its own temporary folder, which only has to be one, made neutral.
local function with_own_folder(command)
	return (command:gsub("(/private/tmp/)[%w%-]+(%.XXXXXX)", "%1own-folder%2"))
end

helpers.describe("VirtualHIDDevice driver update: the privileged shell", function()
	helpers.it("checks its own copy's digest, signature and team before the installer", function()
		Harness.with_module(MODULE, function(Update)
			helpers.assert_eq(with_own_folder(Update.root_script("/p/it's.pkg", pin())), ROOT_SCRIPT)
			local quoted = ROOT_SCRIPT:gsub("\\", "\\\\"):gsub('"', '\\"')
			local args = Update.install_args("/p/it's.pkg", pin())
			args[2] = with_own_folder(args[2])
			helpers.assert_eq(args,
				{ "-e", 'do shell script "' .. quoted .. '" with administrator privileges' })
		end)
	end)

	helpers.it("is never built from an incomplete pin or a relative path", function()
		Harness.with_module(MODULE, function(Update)
			Harness.assert_raises("a complete VirtualHIDDevice pin is required", Update.root_script, "/p.pkg",
				pin({ sha256 = DIGEST .. "; rm" }))
			for _, path in ipairs({ "p.pkg", 5 }) do
				Harness.assert_raises("an absolute package path is required", Update.root_script, path, pin())
			end
		end)
	end)

	helpers.it("reads the status that ends osascript's error", function()
		local cases = {
			{ "0:12: execution error: User canceled. (-128)\n", -128, "vhid_update_cancelled" },
			{ "execution error: failed (128)", 128, "vhid_update_install_failed" },
			{ "execution error: failed (78)\n", 78, "vhid_update_digest_mismatch" },
			{ "execution error: failed (79)\n", 79, "vhid_update_signature_refused" },
			{ "installer: (78) then more", nil, "vhid_update_install_failed" },
			{ "no status", nil, "vhid_update_install_failed" },
		}
		Harness.with_module(MODULE, function(Update)
			for _, case in ipairs(cases) do
				helpers.assert_eq(Update.script_status(case[1]), case[2], case[1])
				helpers.assert_eq(Update.install_reason(case[1]), case[3], case[1])
			end
			helpers.assert_nil(Update.script_status(nil))
			helpers.assert_nil(Update.script_status(78))
			helpers.assert_eq(Update.install_reason(nil), "vhid_update_install_failed")
			helpers.assert_eq(Update.REASON.NOT_OFFERED, "vhid_update_not_offered", "the reason the facade answers with")
		end)
	end)
end)

helpers.describe("VirtualHIDDevice driver update: the ports", function()
	helpers.it("names each missing port, a broken reporter and a missing callback", function()
		Harness.with_module(MODULE, function(Update)
			Harness.assert_raises("Missing VirtualHIDDevice update ports", Update.new, nil)
			local function ports(missing)
				local offered = { exec = function() end, expand = function(path) return path end,
					network_command = function() end }
				if missing then offered[missing] = nil end
				return offered
			end
			for _, name in ipairs({ "exec", "expand", "network_command" }) do
				Harness.assert_raises("Missing VirtualHIDDevice update port: " .. name, Update.new, ports(name))
			end
			local broken = ports()
			broken.progress = 5
			Harness.assert_raises("Invalid VirtualHIDDevice update port: progress", Update.new, broken)
			local updater = Update.new(ports())
			Harness.assert_raises("Missing driver update callback", updater.update, pin(), nil)
			Harness.assert_raises("Missing driver update callback", updater.fetch, pin(), nil)
		end)
	end)
end)
