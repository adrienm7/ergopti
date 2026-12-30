--- tests/unit/core/fs/test_engine_file_selection_boundaries.lua

--- ==============================================================================
--- MODULE: File-Manager Selection Refusal Reasons and Boundaries
--- DESCRIPTION:
--- The shared corpus pins accepted paths and that a bad report is refused. This
--- pins which reason each refusal gives, each escape, and the edges of the two
--- scanners: whitespace, NUL terminators, carriage returns and percent escapes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Selection = require("core.fs.engine.file_selection")

--- Replays report -> expected paths or refusal reason.
local function replay(parse, rows)
	for _, row in ipairs(rows) do
		local paths, reason = parse(row[1])
		local label = "report " .. string.format("%q", tostring(row[1]))
		if type(row[2]) == "table" then
			helpers.assert_eq(reason, nil, label)
			helpers.assert_eq(paths, row[2], label)
		else
			helpers.assert_eq(paths, nil, label)
			helpers.assert_eq(reason, row[2], label)
		end
	end
end

helpers.describe("Finder report reasons (engine-file-selection)", function()
	helpers.it("names what is not a list", function()
		replay(Selection.parse_applescript_paths, {
			{ 5, "not_text" }, { "", "not_a_list" }, { "{", "not_a_list" }, { "}", "not_a_list" },
			{ "{\"/a\"", "not_a_list" }, { "\"/a\"}", "not_a_list" },
		})
		local paths, reason = Selection.parse_applescript_paths(nil)
		helpers.assert_nil(paths)
		helpers.assert_eq(reason, "not_text")
	end)

	helpers.it("admits whitespace around items and separators", function()
		replay(Selection.parse_applescript_paths, {
			{ "{ }", {} }, { "  { \"/a\" }  \n", { "/a" } }, { "{\"/a\" \t,\n \"/b\"  }", { "/a", "/b" } },
			{ "{\"/a\" , \"/b\"}", { "/a", "/b" } }, { "{\"/a\",\"/b\"}", { "/a", "/b" } },
		})
	end)

	helpers.it("decodes each AppleScript escape", function()
		replay(Selection.parse_applescript_paths, {
			{ [["/a"]], "not_a_list" },
			{ [[{"/a\nb"}]], { "/a\nb" } }, { [[{"/a\rb"}]], { "/a\rb" } }, { [[{"/a\tb"}]], { "/a\tb" } },
			{ [[{"/a\"b"}]], { "/a\"b" } }, { [[{"/a\\b"}]], { "/a\\b" } },
		})
	end)

	helpers.it("names each malformed item", function()
		replay(Selection.parse_applescript_paths, {
			{ "{x}", "not_a_string_item" }, { "{\"/a\", x}", "not_a_string_item" },
			{ "{\"}", "unterminated_string" }, { [[{"/a\"}]], "unterminated_string" },
			{ [[{"/a\}]], "unknown_escape" }, { [[{"/a\x"}]], "unknown_escape" },
			{ "{\"\"}", "relative_path" }, { "{\"a/b\"}", "relative_path" }, { "{\"/a\0b\"}", "relative_path" },
			{ "{\"/a\"x}", "missing_separator" },
			{ "{\"/a\",}", "trailing_separator" }, { "{\"/a\", \n }", "trailing_separator" },
		})
	end)
end)

helpers.describe("uri-list reasons (engine-file-selection)", function()
	helpers.it("names each refused line", function()
		replay(Selection.parse_uri_list, {
			{ 5, "not_text" },
			{ "/a", "not_a_local_file_uri" }, { "file://", "not_a_local_file_uri" },
			{ "xfile:///a", "not_a_local_file_uri" }, { " file:///a", "not_a_local_file_uri" },
			{ "file://host/a", "remote_host" },
			{ "file:///a?q", "query_or_fragment" }, { "file:///a#f", "query_or_fragment" },
			{ "file:///a%", "malformed_escape" }, { "file:///a%4", "malformed_escape" },
			{ "file:///a%g0", "malformed_escape" }, { "file:///a%0g", "malformed_escape" },
			{ "file:///a%%41", "malformed_escape" },
			{ "file:///a%00", "relative_path" }, { "file:///a\0b", "relative_path" },
		})
		local paths, reason = Selection.parse_uri_list(nil)
		helpers.assert_nil(paths)
		helpers.assert_eq(reason, "not_text")
	end)

	helpers.it("admits any scheme case, a localhost authority in any case and escaped separators", function()
		replay(Selection.parse_uri_list, {
			{ "FILE:///a", { "/a" } }, { "file://LocalHost/a", { "/a" } },
			{ "file:///a%23%3f", { "/a#?" } }, { "file:///%4A%4a%41", { "/JJA" } },
			{ "file:////a", { "//a" } }, { "file:///", { "/" } },
		})
	end)

	helpers.it("strips only line endings and final NUL terminators", function()
		replay(Selection.parse_uri_list, {
			{ "\0", {} }, { "file:///a\0", { "/a" } }, { "file:///a\0\0", { "/a" } }, { "file:///a\r\n\0", { "/a" } },
			{ "file:///a\rb\r\n", { "/a\rb" } },
			{ "#file:///x\nfile:///a#", "query_or_fragment" },
			{ "\n\n#c\nfile:///a\n\n", { "/a" } },
		})
	end)
end)
