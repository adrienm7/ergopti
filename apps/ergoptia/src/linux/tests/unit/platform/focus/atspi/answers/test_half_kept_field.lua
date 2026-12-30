--- tests/unit/platform/focus/atspi/answers/test_half_kept_field.lua

--- ==============================================================================
--- MODULE: A Field The Library Would Not Keep
--- DESCRIPTION:
--- The focused field and its window are kept one after the other, and either may
--- be refused. The selection is then not read at all, and the answer is that
--- nothing is known.
--- ==============================================================================

local helpers = require("tests.helpers")

local IDENTITY = { name = "", attributes = {}, native_bus_name = ":1.2", native_object_path = "/field" }
local TREE = { root = { "app" }, app = { "window" }, window = { "field" }, field = {} }

helpers.describe("selection of a field that is kept only in part", function()
	helpers.it("is not read", function()
		for _, refused in ipairs({ "field", "window" }) do
			local Focus, reads = helpers.fresh_module("platform.focus.atspi_focus"), 0
			Focus._set_backend_for_test({
				root = function() return "root" end, children = function(node) return TREE[node] end,
				focused = function(node) return node == "field" end, active = function(node) return node == "window" end,
				role = function() return 61 end, identity = function() return IDENTITY end,
				release = function() end, clear = function() end,
				retain = function(node) if node ~= refused then return node end end,
				selection = function() reads = reads + 1; return { first = 0, last = 1, text = "x" } end,
			})
			local answer = { Focus._get_native_selection_snapshot({ bus = ":1.2", path = "/field", role = 61 }) }
			helpers.assert_eq({ answer[1] == nil, answer[2], reads }, { true, false, 0 }, refused)
		end
	end)
end)
