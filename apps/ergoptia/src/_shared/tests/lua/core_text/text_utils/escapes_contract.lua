--- _shared/tests/lua/core_text/text_utils/escapes_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Escapes Contract
--- DESCRIPTION:
--- Pins the decoded escapes and entities of utils_core.lua, and what
--- text_helpers_contract.lua leaves open in its encoding and quoting helpers: the
--- place a refusal blames, the AppleScript and the gsub replacement escapes.
--- ==============================================================================

local M = {}

local Copies = require("tests.lua.core_text.text_utils.module_copies")
local load_under, host_library, on_both = Copies.load_under, Copies.host_library, Copies.on_both
local raises = Copies.raises

--- Decoded escapes and entities.
--- @param helpers table Driver test API.
local function register_unescape(helpers)
	helpers.describe("text_utils: unescape_text", function()
		helpers.it("decodes escapes up to each surrogate boundary", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ "\\u0041\\u00E9\\u6f22", "Aé漢" }, { "\\uD7FF", "\237\159\191" }, { "\\uE000", "\238\128\128" },
					{ "\\uD800", "\\uD800" }, { "\\uDFFF", "\\uDFFF" }, { "\\udc00\\ud800", "\\udc00\\ud800" },
					{ "\\uD800\\uDC00", "\240\144\128\128" }, { "\\udbff\\udfff", "\244\143\191\191" },
					{ "\\uD83D\\uDE00", "😀" }, { "\\u12", "\\u12" }, { "\\uZZZZ", "\\uZZZZ" },
					{ "l\\'a \\\"b\\\" c\\nd\\te\\/f", "l'a \"b\" c\nd\te/f" }, { "plain", "plain" }, { "", "" },
				}) do
					helpers.assert_eq(text.unescape_text(row[1]), row[2], name .. ": " .. row[1])
				end
				helpers.assert_eq(text.unescape_text(42), "", name .. ": a number is no text")
				helpers.assert_eq(text.unescape_text(nil), "", name .. ": nil")
			end)
			helpers.assert_eq(load_under(host_library({ char = raises })).unescape_text("\\u0041"), "\\u0041",
				"an escape the host cannot encode stays as written")
		end)

		helpers.it("decodes each named and numeric entity, and keeps the others", function()
			local entities = {
				["&"] = { "&amp;" }, ["<"] = { "&lt;" }, [">"] = { "&gt;" }, ['"'] = { "&quot;" },
				["'"] = { "&apos;", "&#39;" }, [" "] = { "&nbsp;", "&#160;" },
				["é"] = { "&eacute;", "&#233;" }, ["è"] = { "&egrave;", "&#232;" }, ["à"] = { "&agrave;", "&#224;" },
				["ç"] = { "&ccedil;", "&#231;" }, ["ê"] = { "&ecirc;", "&#234;" }, ["œ"] = { "&oe;", "&#339;" },
				["\226\128\153"] = { "&rsquo;", "&#8217;" }, ["\226\128\152"] = { "&lsquo;", "&#8216;" },
				["«"] = { "&laquo;", "&#171;" }, ["»"] = { "&raquo;", "&#187;" }, ["…"] = { "&hellip;", "&#8230;" },
			}
			for character, spellings in pairs(entities) do
				for _, entity in ipairs(spellings) do
					helpers.assert_eq(Copies.host.unescape_text("x" .. entity .. "y"), "x" .. character .. "y", entity)
				end
			end
			helpers.assert_eq(Copies.host.unescape_text("&unknown; & &amp"), "&unknown; & &amp",
				"an unknown or unfinished entity stays as written")
		end)
	end)
end

--- The caller a refusal blames.
--- @param helpers table Driver test API.
local function register_refusals(helpers)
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
					helpers.assert_true(place ~= nil and place:find("escapes_contract.lua", 1, true) ~= nil,
						name .. " blames the file of its caller: " .. failure)
					helpers.assert_eq(tonumber(line), calling_line, name .. " blames the line of its caller")
					helpers.assert_eq(message, "text_utils." .. name .. " expects a string, got " .. type(value))
				end
			end
		end)
	end)
end

--- AppleScript and gsub escapes.
--- @param helpers table Driver test API.
local function register_escapes(helpers)
	local TextUtils = require("core.text.engine.utils_core")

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

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_unescape(helpers)
	register_refusals(helpers)
	register_escapes(helpers)
end

return M
