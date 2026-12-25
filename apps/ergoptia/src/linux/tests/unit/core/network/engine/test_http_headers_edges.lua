--- tests/unit/core/network/engine/test_http_headers_edges.lua

--- ==============================================================================
--- MODULE: HTTP Header Snapshot Refusals
--- DESCRIPTION:
--- The refusal side of the shared header snapshots: malformed inputs, fields
--- that are not plain strings, and a copy that really carries the fields.
--- ==============================================================================

local helpers = require("tests.helpers")
local Headers = require("core.network.engine.http_headers")

local function admit() return true end

helpers.describe("HTTP header snapshots: malformed input", function()
	helpers.it("names a header set or a validator of the wrong type", function()
		for _, case in ipairs({ { nil, admit }, { "X-A: b", admit }, { {}, nil }, { {}, {} } }) do
			local err = helpers.assert_throws(function() Headers.capture(case[1], case[2]) end)
			helpers.assert_eq(tostring(err):match("HTTP headers are invalid.*$"), "HTTP headers are invalid")
		end
	end)

	helpers.it("copies every field into another table", function()
		local view = { ["X-A"] = "first", ["X-B"] = "second" }
		local copy = Headers.copy(view)
		helpers.assert_eq(copy, { ["X-A"] = "first", ["X-B"] = "second" })
		helpers.assert_true(copy ~= view)
	end)
end)

helpers.describe("HTTP header snapshots: only plain string fields match", function()
	helpers.it("matches nothing that is not a table", function()
		helpers.assert_eq(Headers.matches(nil, {}), false)
		helpers.assert_eq(Headers.matches(7, {}), false)
		helpers.assert_eq(Headers.matches({}, {}), true)
	end)

	helpers.it("refuses a numeric name or value even when the view holds the same one", function()
		helpers.assert_eq(Headers.matches({ [1] = "one" }, { [1] = "one" }), false)
		helpers.assert_eq(Headers.matches({ ["X-A"] = 1 }, { ["X-A"] = 1 }), false)
	end)

	helpers.it("filters nothing from a selection that is not a table of strings", function()
		helpers.assert_eq(Headers.subset({}, {}, nil), nil)
		helpers.assert_eq(Headers.subset({}, { [1] = "one" }, { [1] = "one" }), nil)
		helpers.assert_eq(Headers.subset({}, { ["X-A"] = 1 }, { ["X-A"] = 1 }), nil)
	end)
end)
