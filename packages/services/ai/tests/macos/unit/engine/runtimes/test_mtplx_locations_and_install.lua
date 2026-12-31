--- tests/unit/ai/engine/runtimes/test_mtplx_locations_and_install.lua

--- ==============================================================================
--- MODULE: MTPLX Support, Locations and Install (macOS)
--- DESCRIPTION:
--- runtimes/mtplx over a fake host: a broken mtplx_runtime.json, the Macs it
--- supports, where its venv and packs live, when they count as installed, and
--- the shared install job with its causes of failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_runtime_host_fixture")
local Json = require("core.text.engine.json")

local CONFIG_PATH = "ai/data/mtplx_runtime.json"
local APP_DIRS = require("core.fs._generated.app_dirs").macos
local SUPPORT = "/Users/me/" .. APP_DIRS.support_relative

--- Starts an install and records every waiter call.
local function install(world, options)
	local outcomes = {}
	local started = world.Mtplx.install(function(ok, cause)
		outcomes[#outcomes + 1] = { ok = ok, cause = cause }
	end, options)
	return outcomes, started
end

helpers.describe("MTPLX configuration", function()
	helpers.it("is read once and again after the host changes", function()
		Fixture.with(function(world)
			local reads, read = 0, world.host.read_file
			world.host.read_file = function(path) reads = reads + 1 return read(path) end
			helpers.assert_true(world.Mtplx.config() == world.Mtplx.config())
			helpers.assert_eq(reads, 1)
			world.Mtplx.set_host(world.host)
			world.Mtplx.config()
			helpers.assert_eq(reads, 2)
		end)
	end)

	helpers.it("raises for an unresolvable, unreadable or incomplete file", function()
		local broken = { false, "{ broken", "4" }
		local full = { port_range = {}, serve_arguments = {}, pull_arguments = {}, platform = {} }
		for key in pairs(full) do
			local copy = {}
			for other, value in pairs(full) do if other ~= key then copy[other] = value end end
			copy.marker = 1
			broken[#broken + 1] = Json.encode(copy)
		end
		for _, content in ipairs(broken) do
			Fixture.with(function(world)
				world.host.contents[CONFIG_PATH] = content
				local ok, err = pcall(world.Mtplx.config)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("is missing or malformed", 1, true) ~= nil, tostring(err))
			end)
		end
		Fixture.with(function(world)
			world.host.shared_path = function() return nil end
			local ok, err = pcall(world.Mtplx.config)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("shared tree cannot be resolved", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("MTPLX support and locations", function()
	helpers.it("supports macOS from the minimum major, and refuses an unreadable one", function()
		Fixture.with(function(world)
			world.host.major = world.Mtplx.config().platform.min_macos_major
			local ok, reason = world.Mtplx.support()
			helpers.assert_eq(ok, true)
			helpers.assert_nil(reason)
			world.host.major = nil
			ok, reason = world.Mtplx.support()
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "model_browser.reason_mtplx_macos_too_old")
		end)
	end)

	helpers.it("keeps its venv beside a checkout, in Application Support under the launcher", function()
		Fixture.with(function(world)
			local Mtplx, host = world.Mtplx, world.host
			helpers.assert_eq(Mtplx.venv_dir(), "/drv/.venv-mtplx")
			helpers.assert_eq(Mtplx.executable(), "/drv/.venv-mtplx/bin/mtplx")
			host.env.ERGOPTI_CONFIG_DIR = "/cfg"
			helpers.assert_eq(Mtplx.venv_dir(), SUPPORT .. "/mtplx-venv")
			helpers.assert_eq(Mtplx.model_dir(), SUPPORT .. "/" .. Mtplx.config().model_dir)
			for _, home in ipairs({ false, "relative/home" }) do
				host.env.HOME = home or nil
				helpers.assert_nil(Mtplx.venv_dir())
				helpers.assert_nil(Mtplx.executable())
				helpers.assert_nil(Mtplx.model_dir())
				helpers.assert_eq(Mtplx.runtime_installed(), false)
				helpers.assert_eq(Mtplx.model_installed("org/m"), false)
			end
			host.env.ERGOPTI_CONFIG_DIR, host.root = nil, nil
			helpers.assert_nil(Mtplx.venv_dir())
		end)
	end)

	helpers.it("counts the runtime installed only with its script and its fingerprint", function()
		Fixture.with(function(world)
			local Mtplx, files = world.Mtplx, world.host.files
			files["/drv/.venv-mtplx/bin/mtplx"] = "file"
			helpers.assert_eq(Mtplx.runtime_installed(), false)
			files["/drv/.venv-mtplx/.last_sync_hash"] = "directory"
			helpers.assert_eq(Mtplx.runtime_installed(), false)
			files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
			helpers.assert_eq(Mtplx.runtime_installed(), true)
			files["/drv/.venv-mtplx/bin/mtplx"] = nil
			helpers.assert_eq(Mtplx.runtime_installed(), false)
		end)
	end)

	helpers.it("takes only owner/name repository ids, and a pack with its marker file", function()
		Fixture.with(function(world)
			local Mtplx = world.Mtplx
			helpers.assert_eq(Mtplx.valid_repo("Org-1/model_2.5"), true)
			for _, bad in ipairs({ "model", "a/b/c", "a b/c", "a/", 4 }) do
				helpers.assert_eq(Mtplx.valid_repo(bad), false, tostring(bad))
			end
			helpers.assert_eq(Mtplx.model_installed("model"), false)
			helpers.assert_eq(Mtplx.model_installed("org/m"), false)
			local marker = Mtplx.model_dir() .. "/org--m/" .. Mtplx.config().installed_marker
			world.host.files[marker] = "file"
			helpers.assert_eq(Mtplx.model_installed("org/m"), true)
			world.host.files[marker] = "directory"
			helpers.assert_eq(Mtplx.model_installed("org/m"), false)
		end)
	end)
end)

helpers.describe("MTPLX runtime install", function()
	helpers.it("refuses an unsupported Mac or an unknown driver folder", function()
		Fixture.with(function(world)
			world.host.arch_value = "x86_64"
			local outcomes, started = install(world)
			helpers.assert_eq(started, false)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].cause, "unsupported")
			helpers.assert_eq(world.Mtplx.install(), false, "a caller without a callback is refused too")
			world.host.arch_value, world.host.root = "arm64", nil
			outcomes, started = install(world)
			helpers.assert_eq(started, false)
			helpers.assert_eq(outcomes[1].cause, "failed")
			helpers.assert_eq(world.Mtplx.install(), false)
			helpers.assert_eq(#world.host.spawned, 0)
		end)
	end)

	helpers.it("runs the driver's script natively with the caller's prelude and interpreters", function()
		Fixture.with(function(world)
			local outcomes, started = install(world, { prelude = "export P=1", native_pythons = "/a:/b" })
			helpers.assert_eq(started, true)
			helpers.assert_eq(world.Mtplx.is_installing(), true)
			local spec = world.host.spawned[1].spec
			helpers.assert_eq(spec.command, "/bin/bash")
			helpers.assert_eq(spec.arguments[1], "/drv/ai/engine/ensure-mtplx-deps.sh")
			helpers.assert_eq(spec.environment.ERGOPTI_NATIVE_ARCH, "arm64")
			helpers.assert_eq(spec.environment.ERGOPTI_NATIVE_PYTHONS, "/a:/b")
			helpers.assert_eq(spec.prelude, "export P=1")
			world.host.spawned[1].on_line("syncing 40%")
			helpers.assert_true(LogFixture.find(world.logs, "info", "syncing 40%") ~= nil)
			world.host.spawned[1].on_exit(0)
			helpers.assert_eq(outcomes[1].ok, true)
			helpers.assert_nil(outcomes[1].cause)
			helpers.assert_eq(world.Mtplx.is_installing(), false)
			helpers.assert_true(LogFixture.find(world.logs, "success", "runtime is installed") ~= nil)
		end)
	end)

	helpers.it("omits the interpreters and prelude nobody gave", function()
		Fixture.with(function(world)
			install(world, {})
			local spec = world.host.spawned[1].spec
			helpers.assert_nil(spec.environment.ERGOPTI_NATIVE_PYTHONS)
			helpers.assert_nil(spec.prelude)
		end)
	end)
end)

helpers.describe("MTPLX runtime install sharing and failures", function()
	helpers.it("shares one install between callers, despite a raising or absent one", function()
		Fixture.with(function(world)
			local Mtplx = world.Mtplx
			Mtplx.install(function() error("caller bug") end)
			helpers.assert_eq(Mtplx.install(), true)
			local outcomes, started = install(world)
			helpers.assert_eq(started, true)
			helpers.assert_eq(#world.host.spawned, 1)
			world.host.spawned[1].on_exit(1)
			world.host.spawned[1].on_exit(0)
			helpers.assert_eq(#outcomes, 1, "settled once")
			helpers.assert_eq(outcomes[1].cause, "failed")
			helpers.assert_true(LogFixture.find(world.logs, "error", "install failed (failed)") ~= nil)
		end)
	end)

	helpers.it("says uv is missing from the script's status or from its line", function()
		for _, run in ipairs({
			function(child) child.on_exit(3) end,
			function(child) child.on_line("UV_MISSING") child.on_exit(1) end,
		}) do
			Fixture.with(function(world)
				local outcomes = install(world)
				run(world.host.spawned[1])
				helpers.assert_eq(outcomes[1].ok, false)
				helpers.assert_eq(outcomes[1].cause, "uv_missing")
			end)
		end
	end)

	helpers.it("reports an install that did not start", function()
		Fixture.with(function(world)
			world.host.spawn_error = "no bash"
			local outcomes, started = install(world)
			helpers.assert_eq(started, false)
			helpers.assert_eq(outcomes[1].cause, "failed")
			helpers.assert_eq(world.Mtplx.is_installing(), false)
			helpers.assert_true(LogFixture.find(world.logs, "error", "did not start: no bash") ~= nil)
		end)
	end)
end)
