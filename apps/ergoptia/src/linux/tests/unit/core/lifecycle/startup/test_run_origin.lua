--- tests/unit/core/lifecycle/startup/test_run_origin.lua

--- ==============================================================================
--- MODULE: Where This Daemon Runs From
--- DESCRIPTION:
--- The running process's own answers of the installation and developer-source
--- modules: the packaged root under an install prefix, and the clone resolved
--- once from the developer launcher's variable, with what a run outside a clone
--- answers. The pure resolutions are covered by test_installation.lua and
--- test_dev_source.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Installation = require("core.lifecycle.engine.installation")
local DevSource = helpers.fresh_module("core.lifecycle.engine.dev_source")

local DRIVER = DevSource.DRIVER_SUBPATH

--- Runs a callback as a daemon of `root` started with one developer variable.
--- @param variable string|nil Value of the developer launcher's variable.
--- @param root string Clone the running driver sits in.
--- @param callback function
local function running_from(variable, root, callback)
	local Paths = require("core.fs.engine.paths")
	local getenv, driver_root = os.getenv, Paths.driver_root
	os.getenv = function(name)
		if name == DevSource.ENVIRONMENT then return variable end
		return getenv(name)
	end
	Paths.driver_root = function() return root .. DRIVER end
	DevSource._reset_for_test()
	local ok, detail = pcall(callback)
	os.getenv, Paths.driver_root = getenv, driver_root
	DevSource._reset_for_test()
	if not ok then error(detail, 0) end
end

helpers.describe("installation: packaged root", function()
	helpers.it("sits under an absolute install prefix", function()
		helpers.assert_eq(Installation.packaged_root("/usr"), Installation.SYSTEM_ROOT)
		helpers.assert_eq(Installation.packaged_root("/app"), (Installation.SYSTEM_ROOT:gsub("^/usr", "/app")))
		for _, prefix in ipairs({ "app", "", "a/b", 7, false }) do
			local ok, detail = pcall(Installation.packaged_root, prefix)
			helpers.assert_eq(ok, false, tostring(prefix))
			helpers.assert_contains(detail, "absolute install prefix", tostring(prefix))
		end
	end)
end)

helpers.describe("developer source: the running process", function()
	helpers.it("resolves its clone once", function()
		running_from("/home/dev/clone", "/home/dev/clone", function()
			helpers.assert_eq(DevSource.root(), "/home/dev/clone")
			helpers.assert_eq(DevSource.is_active(), true)
			local getenv = os.getenv
			os.getenv = function() error("the environment is read once") end
			local ok, root = pcall(DevSource.root)
			os.getenv = getenv
			helpers.assert_eq({ ok, root }, { true, "/home/dev/clone" })
			local launcher = "/home/dev/clone" .. DevSource.LAUNCHER_SUBPATH
			helpers.assert_eq(DevSource.restart_context(), { kind = "standalone", wrapper = launcher, launcher = launcher })
			helpers.assert_eq(DevSource.source_dirs(),
				{ "/home/dev/clone" .. DRIVER, "/home/dev/clone" .. DevSource.SHARED_LUA_SUBPATH })
		end)
	end)

	helpers.it("offers nothing to relay or watch outside a developer run", function()
		running_from(nil, Installation.SYSTEM_ROOT, function()
			helpers.assert_eq({ DevSource.root() == nil, DevSource.is_active() }, { true, false })
			helpers.assert_nil(DevSource.restart_context())
			helpers.assert_nil(DevSource.source_dirs())
		end)
	end)

	helpers.it("remembers that it is no developer run", function()
		running_from(nil, "/opt/driver", function()
			helpers.assert_nil(DevSource.root())
			local getenv = os.getenv
			os.getenv = function() error("the environment is read once") end
			local ok, root = pcall(DevSource.root)
			os.getenv = getenv
			helpers.assert_eq({ ok, root == nil }, { true, true })
		end)
	end)
end)
