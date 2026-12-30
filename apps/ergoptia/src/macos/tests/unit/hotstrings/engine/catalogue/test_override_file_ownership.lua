--- tests/unit/hotstrings/engine/catalogue/test_override_file_ownership.lua

--- ==============================================================================
--- MODULE: Override File Ownership
--- DESCRIPTION:
--- A save patches only what the configuration owns in the user's override file.
--- A table or a value written in a shape it cannot patch refuses the save, says
--- why, and leaves every byte as the user wrote it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.override_config_world")

local eq = helpers.assert_eq

--- Asks for one change over `content` and proves it was refused for `reason`.
local function refused(content, reason, category, section, field, value)
	World.with(content, function(w)
		eq(w.init(), true)
		local answer = w.config.set_override(category or "rolls", section, field or "color", value or "#123456")
		eq(answer, false, content)
		eq(w.writes, 0, content)
		eq(w.bytes(), content)
		eq(w.logged("error Override source preparation refused: " .. reason .. "."), 1, reason)
	end)
end

helpers.describe("override file: shapes a save refuses", function()
	helpers.it("an array of tables over the changed rung", function()
		refused("[[rolls]]\n", "array element has no override owner")
	end)

	helpers.it("a table where the changed value goes", function()
		refused("[rolls.color]\nx = 1\n", "override scalar is already a table")
	end)

	helpers.it("a header spelled another way than the file writes it", function()
		refused("[ rolls ]\ndelay_offset = 1\n", "override header is not reader-owned")
	end)

	helpers.it("the changed value written in another representation", function()
		for _, content in ipairs({ "rolls.color = \"#000000\"\n", "[rolls]\n\"color\" = \"#000000\"\n",
			"rolls = { color = \"#000000\" }\n" }) do
			refused(content, "override leaf conflicts with an unowned representation")
		end
	end)

	helpers.it("an unreadable document", function()
		World.with("[rolls]\ncolor = \"#000000\"\n", function(w)
			eq(w.init(), true)
			w.write = function() return false end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Failed to commit override file against its loaded source snapshot."), 1)
		end)
	end)
end)

helpers.describe("override file: what a save leaves alone", function()
	helpers.it("keeps unrelated tables and patches the owned leaf", function()
		local content = "[__global__]\nkeep = 1\n\n[rolls]\ncolor = \"#000000\"\nother = 2\n\n[[list]]\na = 1\n"
		World.with(content, function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
			eq(w.bytes(), (content:gsub("#000000", "#111111")))
			eq(w.logged("debug Override file written: '" .. w.path .. "'."), 1)
			eq(w.logged("debug Override set: rolls.color = #111111."), 1)
		end)
	end)

	helpers.it("writes a priority as a whole number and an offset with its decimals", function()
		World.with(nil, function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", "a", "priority", 7), true)
			eq(w.config.set_override("rolls", "a", "delay", 2), true)
			helpers.assert_contains(w.bytes(), "[rolls.a]")
			helpers.assert_contains(w.bytes(), "priority = 7")
			helpers.assert_true(w.bytes():find("delay_offset = %d+%.%d%d%d\n") ~= nil, w.bytes())
			eq(w.logged("debug Override set: rolls.a.delay = 2."), 1)
		end)
	end)

	helpers.it("removes what is cleared and says which rung", function()
		World.with("[rolls]\ncolor = \"#000000\"\npriority = 3\n", function(w)
			eq(w.init(), true)
			eq(w.config.clear_override("rolls", nil, "color"), true)
			eq(w.logged("debug Override cleared: rolls.color."), 1)
			helpers.assert_contains(w.bytes(), "priority = 3")
			eq(w.config.clear_override("rolls"), true)
			eq(w.logged("debug Override cleared: rolls."), 2)
			eq(w.config.get_user_override("rolls"), nil)
		end)
	end)
end)
