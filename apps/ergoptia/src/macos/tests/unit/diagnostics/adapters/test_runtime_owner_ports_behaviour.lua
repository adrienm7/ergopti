--- tests/unit/diagnostics/adapters/test_runtime_owner_ports_behaviour.lua

--- ==============================================================================
--- MODULE: Owned Runtime Ports Behaviour (macOS)
--- DESCRIPTION:
--- Pins what diagnostics/adapters/runtime_owner_ports.lua hands to each owned
--- runtime collaborator and what it answers: the manifest reads, the artifact
--- receipt and the lazily built fetcher, updater and installer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.runtime_owner_ports_fixture")

local Origin = require("keyboard.engine.runtime_install_names").ORIGIN
local with_module = Fixture.with_module
local manifest_fake = Fixture.manifest_fake
local MANIFEST = Fixture.MANIFEST





-- =================================
-- =================================
-- ======= 1/ Manifest Facts =======
-- =================================
-- =================================

helpers.describe("owned runtime ports: manifest reads", function()
	helpers.it("loads the vendored manifest beside the driver", function()
		with_module({ fakes = { ["keyboard.adapters.runtime.manifest"] = manifest_fake() },
			manifest = { missing = { "a", "b" }, pkg = "8.5", ext = "1.8" } }, function(module, world)
			helpers.assert_eq(module.unpinned_count(), 2)
			helpers.assert_eq(module.virtual_hid_version(), "8.5")
			helpers.assert_eq(module.virtual_hid_extension_version(), "1.8")
			helpers.assert_true(world.dofiles[1]:match("/%.%./%.%./vendor/remap%-runtime/manifest%.lua$") ~= nil, world.dofiles[1])
		end)
	end)

	helpers.it("answers nothing when the manifest raises or is not a table", function()
		for _, manifest in ipairs({ "raise", "text", false }) do
			with_module({ fakes = { ["keyboard.adapters.runtime.manifest"] = manifest_fake() }, manifest = manifest },
				function(module)
					helpers.assert_nil(module.unpinned_count())
					helpers.assert_nil(module.virtual_hid_version())
					helpers.assert_nil(module.virtual_hid_extension_version())
				end)
		end
	end)
end)

helpers.describe("owned runtime ports: artifact receipt", function()
	local receipt = "/home/u/art/1.2.3/receipt"

	helpers.it("is unpinned without a manifest, runtime, version or digest", function()
		for _, manifest in ipairs({ false, {}, { runtime = "x" }, { runtime = { sha256 = "abc" } },
			{ runtime = { version = "1.2.3" } }, { runtime = { version = 3, sha256 = "abc" } },
			{ runtime = { version = "1.2.3", sha256 = 7 } } }) do
			with_module({ manifest = manifest }, function(module, world)
				world.files[receipt] = "abc\n"
				helpers.assert_eq(module.artifact_receipt_state(), "unpinned")
			end)
		end
	end)

	helpers.it("compares the receipt of the pinned version with the digest and a newline", function()
		with_module({}, function(module, world)
			helpers.assert_eq(module.artifact_receipt_state(), "absent")
			world.files[receipt] = "abc\n"
			helpers.assert_eq(module.artifact_receipt_state(), "fetched:1.2.3")
			for _, other in ipairs({ "abc", "abd\n", "abc\n\n" }) do
				world.files[receipt] = other
				helpers.assert_eq(module.artifact_receipt_state(), "mismatch")
			end
		end)
	end)
end)





-- ========================================
-- ========================================
-- ======= 2/ Fetcher And Installer =======
-- ========================================
-- ========================================

--- Fakes of the three updater collaborators, recording their ports.
local function builders()
	local log = { fetchers = {}, ensured = {}, updaters = {}, updates = {}, fetches = {}, installers = {},
		installs = {}, diagnosed = {}, commands = {} }
	local fakes = {
		["keyboard.adapters.runtime.artifact_fetch"] = {
			new = function(ports)
				log.fetchers[#log.fetchers + 1] = ports
				return { ensure = function(runtime, cb) log.ensured[#log.ensured + 1] = { runtime, cb } end }
			end,
			installed_matches = function(...) log.matched = { ... } end,
		},
		["keyboard.adapters.runtime.vhid_update"] = {
			REASON = { UNPINNED = "vhid_unpinned" },
			new = function(ports)
				log.updaters[#log.updaters + 1] = ports
				return {
					update = function(device, cb) log.updates[#log.updates + 1] = { device, cb } end,
					fetch = function(device, cb) log.fetches[#log.fetches + 1] = { device, cb } end,
				}
			end,
		},
		["keyboard.adapters.runtime.install"] = { new = function(ports)
			log.installers[#log.installers + 1] = ports
			return {
				install = function(cb) log.installs[#log.installs + 1] = { "install", cb } end,
				repair = function(cb) log.installs[#log.installs + 1] = { "repair", cb } end,
			}
		end },
		["keyboard.engine.network_download"] = { command = function(tag, args)
			log.commands[#log.commands + 1] = { tag, args }
			return "curl:" .. tag
		end },
		["keyboard.adapters.karabiner.lease_helper"] = { resolve = function() return "/launcher" end },
		["keyboard.adapters.runtime.launcher_identity_diagnostic"] = {
			run_once = function(token) log.diagnosed[#log.diagnosed + 1] = token end },
	}
	return fakes, log
end

helpers.describe("owned runtime ports: artifact fetch", function()
	helpers.it("builds one fetcher with its ports and ensures the pinned runtime", function()
		local fakes, log = builders()
		with_module({ fakes = fakes }, function(module, world)
			local first, second = function() end, function() end
			module.fetch_artifact(first)
			module.fetch_artifact(second)
			helpers.assert_eq(#log.fetchers, 1)
			helpers.assert_eq(#log.ensured, 2)
			helpers.assert_true(rawequal(log.ensured[1][1], MANIFEST.runtime))
			helpers.assert_true(rawequal(log.ensured[2][2], second))
			local ports = log.fetchers[1]
			local fs = package.loaded["core.fs.adapters.file_system"]
			helpers.assert_true(rawequal(ports.exec, package.loaded["diagnostics.adapters.field_check_ports"].exec))
			helpers.assert_true(rawequal(ports.exists, fs.exists))
			helpers.assert_true(rawequal(ports.read, fs.read))
			helpers.assert_true(rawequal(ports.expand, fs.expand_path))
			helpers.assert_eq(ports.write("/p", "c"), true)
			helpers.assert_eq(world.written, { { "/p", "c" } })
			world.write_result = "yes"
			helpers.assert_eq(ports.write("/p", "c"), false)
			helpers.assert_eq(ports.network_command({ "-s" }), "curl:REMAP-RUNTIME")
			helpers.assert_eq(log.commands[1][2], { "-s" })
			helpers.assert_eq(ports.progress.origin, Origin.ARTIFACT_FETCH)
			helpers.assert_nil(ports.progress.retry)
		end)
	end)

	helpers.it("names an unreadable manifest without building a fetcher", function()
		local fakes, log = builders()
		with_module({ fakes = fakes, manifest = false }, function(module)
			local got
			module.fetch_artifact(function(...) got = { ... } end)
			helpers.assert_eq(got, { false, "artifact_unpinned", "the runtime manifest could not be read" })
			helpers.assert_eq(#log.fetchers, 0)
		end)
	end)
end)

helpers.describe("owned runtime ports: driver update", function()
	helpers.it("updates the driver through one updater wired to the driver route", function()
		local fakes, log = builders()
		with_module({ fakes = fakes }, function(module)
			local done = function() end
			module.update_virtual_hid(done)
			module.update_virtual_hid(done)
			helpers.assert_eq(#log.updaters, 1)
			helpers.assert_eq(#log.updates, 2)
			helpers.assert_true(rawequal(log.updates[1][1], MANIFEST.virtual_hid_device))
			helpers.assert_true(rawequal(log.updates[1][2], done))
			local ports = log.updaters[1]
			helpers.assert_true(rawequal(ports.exec, package.loaded["diagnostics.adapters.field_check_ports"].exec))
			helpers.assert_true(rawequal(ports.expand, package.loaded["core.fs.adapters.file_system"].expand_path))
			helpers.assert_eq(ports.network_command({ "u" }), "curl:VIRTUAL-HID")
			helpers.assert_eq(ports.progress.origin, Origin.DRIVER_UPDATE)
			helpers.assert_nil(ports.progress.retry)
		end)
	end)

	helpers.it("names an unreadable manifest to the update", function()
		local fakes, log = builders()
		with_module({ fakes = fakes, manifest = false }, function(module)
			local got
			module.update_virtual_hid(function(...) got = { ... } end)
			helpers.assert_eq(got, { false, "vhid_unpinned", "the runtime manifest could not be read" })
			helpers.assert_eq(#log.updaters, 0)
		end)
	end)
end)

helpers.describe("owned runtime ports: driver install", function()
	helpers.it("installs and repairs through one installer with its ports", function()
		local fakes, log = builders()
		with_module({ fakes = fakes }, function(module)
			local a, b = function() end, function() end
			module.install_runtime(a)
			module.repair_runtime(b)
			helpers.assert_eq(#log.installers, 1)
			helpers.assert_eq(log.installs[1][1], "install")
			helpers.assert_true(rawequal(log.installs[1][2], a))
			helpers.assert_eq(log.installs[2][1], "repair")
			helpers.assert_true(rawequal(log.installs[2][2], b))
			local ports = log.installers[1]
			helpers.assert_eq(ports.launcher(), "/launcher")
			helpers.assert_true(rawequal(ports.exec, package.loaded["diagnostics.adapters.field_check_ports"].exec))
			helpers.assert_true(rawequal(ports.exists, package.loaded["core.fs.adapters.file_system"].exists))
			ports.diagnose_launcher("tok")
			helpers.assert_eq(log.diagnosed, { "tok" })
			helpers.assert_eq(ports.progress.origin, Origin.INSTALL)
			helpers.assert_nil(ports.progress.retry)
			local fetched = function() end
			ports.fetch_driver(fetched)
			helpers.assert_true(rawequal(log.fetches[1][1], MANIFEST.virtual_hid_device))
			helpers.assert_true(rawequal(log.fetches[1][2], fetched))
		end)
	end)

	helpers.it("fails the driver fetch of an install without a manifest", function()
		local fakes, log = builders()
		with_module({ fakes = fakes, manifest = false }, function(module)
			module.install_runtime(function() end)
			local got
			log.installers[1].fetch_driver(function(...) got = { ... } end)
			helpers.assert_eq(got, { false, "vhid_unpinned", "the runtime manifest could not be read" })
			helpers.assert_eq(#log.fetches, 0)
		end)
	end)
end)
