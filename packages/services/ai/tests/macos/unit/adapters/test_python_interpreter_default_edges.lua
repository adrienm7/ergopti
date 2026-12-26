--- tests/unit/ai/adapters/test_python_interpreter_default_edges.lua

--- ==============================================================================
--- MODULE: Native Python Resolver Default Edge Restoration
--- DESCRIPTION:
--- Pins the default native edges that stay in force without a test override,
--- and the refusal log line for a single found interpreter.
--- ==============================================================================

local helpers = require("tests.helpers")

local SCOPE = { "ai.adapters.python_interpreter", "core.logger.engine.logger" }

--- Runs body over a freshly loaded resolver, restoring io.open and os.getenv.
local function with_resolver(getenv, body)
	helpers.with_stub_scope(SCOPE, function()
		local logs = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...) logs[#logs + 1] = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["ai.adapters.python_interpreter"] = nil
		local native_getenv, native_open = os.getenv, io.open
		if getenv then os.getenv = getenv end
		local ran, err = pcall(function()
			local resolver = helpers.load_with_stubs("ai.adapters.python_interpreter")
			os.getenv = native_getenv
			body(resolver, logs)
		end)
		os.getenv, io.open = native_getenv, native_open
		assert(ran, err)
	end)
end

helpers.describe("native Python default edges", function()
	helpers.it("reads DEVELOPER_DIR from the process environment", function()
		local function environment(name)
			if name == "DEVELOPER_DIR" then return "/from/environment" end
		end
		with_resolver(environment, function(resolver)
			helpers.assert_eq(resolver.developer_dir(), "/from/environment")
		end)
	end)

	helpers.it("restores the native edges after an override", function()
		with_resolver(nil, function(resolver)
			resolver._set_deps({ read_head = function() return "#!/bin/sh\n" end })
			helpers.assert_eq(select(2, resolver.file_archs("/nonexistent/python3")), "script")
			resolver._set_deps(nil)
			helpers.assert_eq(select(2, resolver.file_archs("/nonexistent/python3")), "missing")
		end)
	end)

	helpers.it("closes the executable it read", function()
		with_resolver(nil, function(resolver)
			local closed = 0
			io.open = function()
				return {
					read = function() return "#!/bin/sh\n" end,
					close = function() closed = closed + 1; return true end,
				}
			end
			resolver.file_archs("/python3")
			helpers.assert_eq(closed, 1)
		end)
	end)

	helpers.it("never reads a refused or silent uname as a processor", function()
		with_resolver(nil, function(resolver)
			hs.processInfo = nil
			for _, execute in ipairs({ function() error("arm64", 0) end, function() return nil end }) do
				hs.execute = execute
				resolver._set_deps(nil)
				helpers.assert_nil(resolver.native_arch())
			end
			resolver._set_deps(nil)
		end)
	end)

	helpers.it("lists a single refused interpreter in the error line", function()
		with_resolver(nil, function(resolver, logs)
			resolver._set_deps({
				read_head = function(path) if path == "/usr/local/bin/python3" then return "#!/bin/sh\n" end end,
				getenv = function() return nil end,
				select_link_target = function() return nil end,
				process_arch = function() return "arm64" end,
			})
			resolver.resolve()
			helpers.assert_eq(logs, { "No arm64 Python 3 on this Mac (python_not_native): "
				.. "/usr/local/bin/python3 [script]." })
		end)
	end)
end)

return true
