--- tests/unit/ai/adapters/test_python_interpreter_ready_state.lua

--- ==============================================================================
--- MODULE: Python Resolver — Ready State And Unresolved Links
--- DESCRIPTION:
--- A resolved interpreter is reported as ready, and a link the system resolves
--- to nothing is judged by its own path.
--- ==============================================================================

local helpers = require("tests.helpers")

local ARM = "\207\250\237\254\12\0\0\1"
local INTEL = "\207\250\237\254\7\0\0\1"

helpers.describe("native Python resolution state", function()
	helpers.it("says ready with the interpreter it names", function()
		local resolver = helpers.healthy_python_resolver()
		local path, state = resolver.resolve()
		helpers.assert_eq({ path, state.kind }, { helpers.HEALTHY_PYTHON, "ready" })
	end)

	helpers.it("checks the framework app when the link resolves to an empty name", function()
		helpers.with_stub_scope({ "ai.adapters.python_interpreter" }, function()
			local resolver = helpers.load_with_stubs("ai.adapters.python_interpreter")
			hs.fs.pathToAbsolute = function() return "" end
			local version = "/x/Versions/3.12"
			resolver._set_deps({ read_head = function(path)
				return path:find("Python.app", 1, true) and INTEL or ARM
			end })
			local native, detail = resolver.inspect(version .. "/bin/python3", "arm64")
			resolver._set_deps(nil)
			helpers.assert_eq({ native, detail.reason }, { false, "app_no_arm64_slice" })
		end)
	end)
end)

return true
