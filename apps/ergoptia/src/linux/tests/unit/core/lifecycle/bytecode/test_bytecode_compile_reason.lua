--- tests/unit/core/lifecycle/bytecode/test_bytecode_compile_reason.lua

--- ==============================================================================
--- MODULE: Bytecode Compiler Names The Source It Refused
--- DESCRIPTION:
--- The compiler dropped the loader's message: a source LuaJIT cannot read was
--- reported as "cannot compile x: nil", without the line at fault.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.describe("bytecode compiler: reason", function()
	helpers.it("names the syntax error of the source it refused", function()
		local Package = helpers.fresh_module("core.lifecycle.engine.bytecode_package")
		local root = os.tmpname()
		os.remove(root)
		assert(os.execute("mkdir -p '" .. root .. "/linux/install' && cp '" .. helpers.driver_root()
			.. "/install/ownership_schema.sh' '" .. root .. "/linux/install/' && printf 'return return' > '" .. root .. "/linux/zeta.lua'"))
		local ok, detail = Package.compile(root, { { relative = "linux/zeta.lua", digest = string.rep("a", 64) } })
		os.execute("rm -rf -- '" .. root .. "'")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "zeta.lua:1:")
	end)
end)
