--- tests/unit/shortcuts/actions/test_every_action_picker.lua

--- ==============================================================================
--- MODULE: Every Action Of The Picker Tests
--- DESCRIPTION:
--- The picker a Lua driver shows lists the actions it cannot run too, grayed
--- with their reason, each where the shared order has it, and grays the actions
--- needing a value in a window that cannot ask for one. The refused actions are
--- a fixture so that every placement rule is stated here.
--- ==============================================================================

local helpers = require("tests.helpers")

local REFUSED = "shortcuts.engine.actions.refused_actions"

local function fixture()
	return {
		demo = {
			{ id = "first", reason_key = "why.first", before = "a" },
			{ id = "second", reason_key = "why.second", before = "a" },
			{ id = "third", reason_key = "why.third", after = "a" },
			{ id = "fourth", reason_key = "why.fourth", after = "third" },
			{ id = "fifth", reason_key = "why.fifth", after = "first" },
			{ id = "sixth", reason_key = "why.sixth", after = "third" },
			{ id = "seventh", reason_key = "why.seventh", after = "b" },
		},
	}
end

local function translate(key)
	return "<" .. key .. ">"
end

local function grayed(id)
	return { type = "action", id = id, label = "<sg_actions." .. id .. ">", disabled = true,
		hint = "<why." .. id .. ">" }
end

local function with_picker(body)
	local saved = package.loaded[REFUSED]
	package.loaded[REFUSED] = fixture()
	local ok, err = pcall(function()
		body(helpers.fresh_module("shortcuts.engine.actions.every_action"))
	end)
	package.loaded[REFUSED] = saved
	if not ok then error(err, 0) end
end

local function ids(items)
	local out = {}
	for index, item in ipairs(items) do out[index] = item.id end
	return out
end

local function offered()
	return {
		{ type = "action", id = "a", label = "A" },
		{ type = "action", id = "b", label = "B" },
	}
end

helpers.describe("every action of the picker", function()

	helpers.it("every-action: each refused action sits where the shared order has it", function()
		with_picker(function(EveryAction)
			local items = offered()
			local complete = EveryAction.complete(items, "demo", translate)
			helpers.assert_eq(ids(complete),
				{ "first", "fifth", "second", "a", "third", "fourth", "sixth", "b", "seventh" })
			helpers.assert_eq(complete[1], grayed("first"))
			helpers.assert_eq(complete[5], grayed("third"))
			helpers.assert_eq(complete[9], grayed("seventh"))
			helpers.assert_eq(complete[4], items[1], "an offered action is kept as it is")
			helpers.assert_eq(#items, 2, "the given items are left as they were")
		end)
	end)

	helpers.it("every-action: a replacement stands for its refused action, false drops it", function()
		with_picker(function(EveryAction)
			local renamed = { type = "action", id = "renamed", label = "R" }
			local asked = {}
			local complete = EveryAction.complete(offered(), "demo", translate, function(id)
				asked[#asked + 1] = id
				if id == "first" then return renamed end
				if id == "third" then return false end
				return nil
			end)
			helpers.assert_eq(ids(complete),
				{ "renamed", "fifth", "second", "a", "fourth", "sixth", "b", "seventh" },
				"the followers of a dropped or renamed action are still listed")
			helpers.assert_eq(complete[1], renamed)
			helpers.assert_eq(complete[2], grayed("fifth"))
			helpers.assert_eq(#asked, 7)
		end)
	end)

	helpers.it("every-action: a list without order gets the missing refused actions once", function()
		with_picker(function(EveryAction)
			local items = { { type = "action", id = "third", label = "T" } }
			EveryAction.append_refused(items, "demo", translate)
			helpers.assert_eq(ids(items),
				{ "third", "first", "second", "fourth", "fifth", "sixth", "seventh" })
			helpers.assert_eq(items[1].label, "T", "a listed action is not repeated")
			helpers.assert_eq(items[2], grayed("first"))
		end)
	end)

	helpers.it("every-action: an action needing a value is grayed with that reason", function()
		with_picker(function(EveryAction)
			local items = {
				{ type = "action", id = "plain" },
				{ type = "action", id = "valued", parameter = "url", parameterValue = "x" },
				{ type = "heading", id = "valued", parameter = "kept" },
			}
			local asked = {}
			EveryAction.grey_valued(items, function(id)
				asked[#asked + 1] = id
				if id == "valued" then return "url" end
				return nil
			end, translate)
			helpers.assert_eq(items[1], { type = "action", id = "plain" })
			local reason = "<shortcut_sequences.editor.needs_value>"
			helpers.assert_eq(items[2], { type = "action", id = "valued", disabled = true, hint = reason })
			helpers.assert_eq(items[3], { type = "heading", id = "valued", parameter = "kept" })
			helpers.assert_eq(asked, { "plain", "valued" }, "a heading takes no value")
		end)
	end)

end)
