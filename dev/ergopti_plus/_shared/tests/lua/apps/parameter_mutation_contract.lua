--- _shared/tests/lua/apps/parameter_mutation_contract.lua

--- ==============================================================================
--- MODULE: Application Parameter Boundary Contract
--- DESCRIPTION:
--- Pins both sides of every bound of the open_app parameter rule: which bytes
--- refuse a value and which values macOS opens by bundle identifier.
--- ==============================================================================

return function(helpers)
	local Parameter = require("apps.engine.parameter")

	helpers.describe("open_app parameter boundaries", function()
		helpers.it("accepts only non-empty strings without surrounding white space", function()
			for _, value in ipairs({ "a", "Safari", "Visual Studio Code", "~", "é", "/Applications/A.app" }) do
				helpers.assert_eq(Parameter.is_valid(value), true, value)
			end
			for _, value in ipairs({ "", " ", " a", "a ", "\ta", "a\n" }) do
				helpers.assert_eq(Parameter.is_valid(value), false, string.format("%q", value))
			end
			for _, value in ipairs({ 1, true, {} }) do helpers.assert_eq(Parameter.is_valid(value), false) end
			helpers.assert_eq(Parameter.is_valid(nil), false)
		end)

		helpers.it("refuses every control byte wherever it stands, and no other byte", function()
			for _, byte in ipairs({ 0, 1, 30, 31, 127 }) do
				local control = string.char(byte)
				for _, value in ipairs({ control .. "ab", "a" .. control .. "b", "ab" .. control }) do
					helpers.assert_eq(Parameter.is_valid(value), false, "byte " .. byte)
				end
			end
			for _, byte in ipairs({ 32, 33, 126, 128, 255 }) do
				helpers.assert_eq(Parameter.is_valid("a" .. string.char(byte) .. "b"), true, "byte " .. byte)
			end
		end)

		helpers.it("opens a reverse-DNS identifier of three components or more with -b", function()
			for _, value in ipairs({ "com.apple.Safari", "a.b.c", "org.my-app.tool.x1", "com.apple.apps",
				"com.example.zapp", "com.app.tool" }) do
				helpers.assert_eq(Parameter.macos_open_args(value), { "-b", value }, value)
			end
		end)

		helpers.it("opens a name or a path with -a", function()
			for _, value in ipairs({ "Safari", "a.b", "com.apple.Safari.app", "com.apple.Safari.APP",
				"a..b.c", "a.b.c.", ".a.b.c", "a b.c.d", "a.b_c.d", "/Applications/a.b.c", "é.b.c" }) do
				helpers.assert_eq(Parameter.macos_open_args(value), { "-a", value }, value)
			end
		end)

		helpers.it("gives no arguments for an invalid value", function()
			for _, value in ipairs({ "", " com.apple.Safari", "a\1b" }) do
				helpers.assert_nil(Parameter.macos_open_args(value))
			end
			helpers.assert_nil(Parameter.macos_open_args(nil))
		end)
	end)
end
