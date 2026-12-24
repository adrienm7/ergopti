--- _shared/tests/lua/core_text/text_utils_quoting_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Quoting Contract
--- DESCRIPTION:
--- Pins what text_helpers_contract.lua leaves open in the trimming, encoding and
--- quoting helpers of _shared/core/text/engine/utils_core.lua: the place a refusal
--- blames, the AppleScript escapes and the escape of a gsub replacement.
--- ==============================================================================

local M = {}

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	local TextUtils = require("core.text.engine.utils_core")

	helpers.describe("text_utils: trim and percent_encode refusals", function()
		helpers.it("a refused value is blamed on the line of the caller", function()
			for _, name in ipairs({ "trim", "percent_encode" }) do
				for _, value in ipairs({ 5, false }) do
					local calling_line
					local function call()
						calling_line = debug.getinfo(1, "l").currentline + 1
						local text = TextUtils[name](value)
						return text
					end
					-- The outer frame sits on another line, so blaming it would show.
					local failure = helpers.assert_throws(function()
						local text = call()
						return text
					end)
					local place, line, message = failure:match("^(.-):(%d+): (.*)$")
					helpers.assert_true(place ~= nil and place:find("text_utils_quoting_contract.lua", 1, true) ~= nil,
						name .. " blames the file of its caller: " .. failure)
					helpers.assert_eq(tonumber(line), calling_line, name .. " blames the line of its caller")
					helpers.assert_eq(message, "text_utils." .. name .. " expects a string, got " .. type(value))
				end
			end
		end)
	end)

	helpers.describe("text_utils: AppleScript and gsub escapes", function()
		helpers.it("applescript_escape protects backslashes and quotes, and nothing else", function()
			for _, row in ipairs({
				{ "", "" }, { "plain", "plain" }, { 'a"b"', 'a\\"b\\"' }, { "a\\b\\", "a\\\\b\\\\" },
				{ '\\"', '\\\\\\"' }, { "it's %d $x\n", "it's %d $x\n" }, { 42, "42" }, { true, "true" },
			}) do
				helpers.assert_eq(TextUtils.applescript_escape(row[1]), row[2], "escape of " .. tostring(row[1]))
			end
		end)

		helpers.it("applescript_format escapes each string and leaves numbers to their placeholder", function()
			-- table.pack is absent from LuaJIT, where the formatter cannot run; only the
			-- macOS driver, on Lua 5.4, speaks AppleScript.
			if not table.pack then return end
			helpers.assert_eq(TextUtils.applescript_format('say "%s" %d "%s"', 'a"b', 3, "c\\"),
				'say "a\\"b" 3 "c\\\\"')
			helpers.assert_eq(TextUtils.applescript_format("beep"), "beep", "no value to interpolate")
			helpers.assert_eq(TextUtils.applescript_format("%s %s %s", nil, '"', nil), 'nil \\" nil',
				"a nil value neither hides the next ones nor shortens the list")
			helpers.assert_eq(TextUtils.applescript_format("%.17g", 1 / 3), "0.33333333333333331",
				"a number keeps the precision a conversion to text would lose")
			helpers.assert_eq(TextUtils.applescript_format("%s", true), "true", "a boolean passes through")
		end)

		helpers.it("escape_gsub_replacement makes any text a literal replacement", function()
			for _, row in ipairs({ { "", "" }, { "plain", "plain" }, { "100%", "100%%" }, { "%1%%", "%%1%%%%" }, { 42, "42" } }) do
				local escaped = TextUtils.escape_gsub_replacement(row[1])
				helpers.assert_eq(escaped, row[2], "escape of " .. tostring(row[1]))
				helpers.assert_eq((("<x>"):gsub("x", escaped)), "<" .. tostring(row[1]) .. ">",
					"the replacement lands as written")
			end
		end)
	end)
end

return M
