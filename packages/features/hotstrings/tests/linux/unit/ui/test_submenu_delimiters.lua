--- tests/unit/hotstrings/ui/test_submenu_delimiters.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Word Delimiter Test (Linux driver)
--- DESCRIPTION:
--- The word-delimiter rows over the real delimiter engine: which rows are drawn
--- and ticked, what each click changes, what is rolled back when it cannot be
--- saved, and what a typed delimiter is refused for.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")
local RowEntries = require("menu.engine.rows.row_entries")

local find, at = World.find, World.at

local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }
local ROLLED_BACK = "Word-delimiter change was rolled back because persistence failed."
local SUFFIX = " menu.hotstrings.consumed_suffix"

--- The delimiter submenu's rows.
local function rows_of(world) return at(world.rows(), "menu.hotstrings.params", "menu.hotstrings.word_expanders").menu end

--- A custom delimiter of the user's, consumed by the expansion.
local function with_custom(world)
	assert(world.terminators.add_custom_terminator("custom_§", "§", "Mine", true))
end

--- What the delimiter engine holds, as one comparable record.
local function state(world)
	local out = {}
	for _, def in ipairs(world.terminators.get_terminator_defs()) do
		if def.key then
			out[#out + 1] = string.format("%s=%s,%s,%s,%s", def.key,
				tostring(world.terminators.is_terminator_enabled(def.key)),
				tostring(world.terminators.is_terminator_consume(def.key)),
				tostring(def.custom and def.label), tostring(def.custom and def.chars[1]))
		end
	end
	return table.concat(out, ";")
end

--- The consumed-delimiter rows.
local function consumed_rows(world) return at(rows_of(world), "menu.hotstrings.consumed_delimiters").menu end

--- Answers the add prompt with a typed delimiter.
local function type_delimiter(world, text)
	at(rows_of(world), "menu.hotstrings.add_delimiter").fn()
	return world.prompts[#world.prompts].answer(text)
end





-- ===========================
-- ===========================
-- ======= 1/ The rows =======
-- ===========================
-- ===========================

helpers.describe("word delimiter rows (linux)", function()
	helpers.it("draws bulk rows, each delimiter with its tick, and the user's own with a delete row", function()
		World.run(with_custom, function(world)
			local rows = rows_of(world)
			local titles = World.titles(rows)
			helpers.assert_eq({ titles[1], titles[2], titles[3], titles[4], titles[5] }, { "menu.hotstrings.check_all",
				"menu.hotstrings.uncheck_all", "common.restore_recommended", "-", "terminators.label_space" })
			for index = 1, 3 do helpers.assert_nil(rows[index].disabled) end
			helpers.assert_eq(at(rows, "terminators.label_space").checked, true)
			helpers.assert_nil(at(world.rows(), "menu.hotstrings.params", "menu.hotstrings.word_expanders").disabled)
			helpers.assert_eq(at(rows, "terminators.label_nbsp").checked, false)
			helpers.assert_eq(at(rows, "terminators.label_star").title, "terminators.label_star" .. SUFFIX)
			helpers.assert_eq(at(rows, "terminators.label_space").title, "terminators.label_space")
			local _, mine = find(rows, "Mine" .. SUFFIX)
			helpers.assert_eq(rows[mine + 1].title, "menu.hotstrings.delete_delimiter")
			helpers.assert_eq(rows[mine].checked, true)
			helpers.assert_eq(titles[#titles - 1], "-")
			helpers.assert_eq(titles[#titles], "menu.hotstrings.add_delimiter")
			helpers.assert_true(RowEntries.is_switch(rows[mine]))
			helpers.assert_eq(RowEntries.of(rows[mine + 1]), RowEntries.of(rows[mine]))
			helpers.assert_true(RowEntries.of(at(rows, "terminators.label_tab")) == "tab")
		end)
	end)

	helpers.it("parts the catalogue with the declared rules", function()
		World.run(nil, function(world)
			local rows = rows_of(world)
			local _, underscore = find(rows, "terminators.label_underscore")
			helpers.assert_eq(rows[underscore + 1].title, "-")
			helpers.assert_eq(rows[underscore + 2].title, "terminators.label_tab")
		end)
	end)

	helpers.it("names no suffix for a delimiter without a character or a consumption reader", function()
		for _, strip in ipairs({
			function(world) world.terminators.terminator_is_consumed = nil end,
			function(world)
				local defs = world.terminators.get_terminator_defs
				world.terminators.get_terminator_defs = function()
					local out = {}
					for index, def in ipairs(defs()) do
						out[index] = def.key == "star" and { key = def.key, label_key = def.label_key } or def
					end
					return out
				end
			end,
		}) do
			World.run(strip, function(world)
				helpers.assert_eq(at(rows_of(world), "terminators.label_star").title, "terminators.label_star")
			end)
		end
	end)

	helpers.it("offers only the shipped delimiters' consumption, ticked when consumed", function()
		World.run(with_custom, function(world)
			local rows = consumed_rows(world)
			helpers.assert_eq(at(rows, "terminators.label_star").checked, true)
			helpers.assert_eq(at(rows, "terminators.label_comma").checked, false)
			helpers.assert_nil(find(rows, "Mine"))
			for _, row in ipairs(rows) do helpers.assert_true(row.title ~= "-") end
			helpers.assert_eq(World.logged(world, "warn"), {}, "no row without a label is offered")
		end)
	end)
end)

helpers.describe("word delimiter declarations (linux)", function()
	helpers.it("draws no delimiter menu without the engine, the boundary or a declared frame", function()
		for _, case in ipairs({
			{ function(world) world.modules["layouts.engine.layers.terminators"] = false end,
				"layouts.engine.layers.terminators unavailable — the word-delimiter submenu is skipped." },
			{ function(world) world.manifest = function(root) root.hotstrings_parameter_boundary = nil end end },
			{ function(world) world.manifest = function(root) root.hotstrings_word_expander_frame = {} end end },
			{ function(world) world.renderer.native_child_rows = function() return nil end end, quiet = true },
			{ function(world) world.manifest = function(root) root.hotstrings_word_expander_parent = {} end end },
		}) do
			World.run(case[1], function(world)
				local params = at(world.rows(), "menu.hotstrings.params").menu
				helpers.assert_nil(find(params, "menu.hotstrings.word_expanders"), World.text(params))
				helpers.assert_true(find(params, "menu.hotstrings.repeat_key_toggle") ~= nil)
				helpers.assert_nil(table.concat(World.logged(world, "error"), "\n"):find("raised", 1, true))
				if case.quiet then helpers.assert_eq(World.logged(world, "error"), {}) end
				if case[2] then
					helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"), case[2])
				end
			end)
		end
	end)

	helpers.it("draws the delimiters without their custom rows when those are not declared", function()
		World.run(function(world)
			with_custom(world)
			world.manifest = function(root) root.word_expander_custom_menu = {} end
		end, function(world)
			local rows = rows_of(world)
			helpers.assert_true(find(rows, "Mine") ~= nil)
			helpers.assert_nil(find(rows, "menu.hotstrings.delete_delimiter"))
			helpers.assert_nil(find(rows, "menu.hotstrings.add_delimiter"))
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Saved changes =======
-- ================================
-- ================================

--- Each delimiter click, by the row it is made on.
local CLICKS = {
	["check all"] = function(world) return at(rows_of(world), "menu.hotstrings.check_all") end,
	["uncheck all"] = function(world) return at(rows_of(world), "menu.hotstrings.uncheck_all") end,
	["restore"] = function(world) return at(rows_of(world), "common.restore_recommended") end,
	["consumption"] = function(world) return at(consumed_rows(world), "terminators.label_comma") end,
	["one tick"] = function(world) return at(rows_of(world), "terminators.label_space") end,
	["delete"] = function(world) return at(rows_of(world), "menu.hotstrings.delete_delimiter") end,
	["adding"] = function(world)
		return { fn = function() return type_delimiter(world, "¤") end }
	end,
}

--- Ticks one shipped delimiter off and consumes another, then adds the user's own.
local function altered(world)
	world.terminators.set_terminator_enabled("comma", false)
	world.terminators.set_terminators_consume({ period = true })
	with_custom(world)
end

helpers.describe("word delimiter saving (linux)", function()
	helpers.it("changes every shipped delimiter at once and keeps the user's own", function()
		World.run(altered, function(world)
			helpers.assert_eq(CLICKS["uncheck all"](world).fn(), true)
			helpers.assert_eq(world.terminators.is_terminator_enabled("space"), false)
			helpers.assert_eq(world.terminators.is_terminator_enabled("comma"), false)
			helpers.assert_eq(world.terminators.is_terminator_enabled("custom_§"), true)
			helpers.assert_eq(CLICKS["check all"](world).fn(), true)
			helpers.assert_eq(world.terminators.is_terminator_enabled("nbsp"), true)
			helpers.assert_eq(world.changes, 2)
			helpers.assert_eq(#Owners.calls(world, "persist_terminators"), 2)
		end)
	end)

	helpers.it("restores the shipped ticks and consumption, keeping the user's own", function()
		World.run(altered, function(world)
			world.terminators.set_terminator_enabled("nbsp", true)
			world.terminators.set_terminator_enabled("custom_§", false)
			helpers.assert_eq(CLICKS.restore(world).fn(), true)
			helpers.assert_eq(world.terminators.is_terminator_enabled("comma"), true)
			helpers.assert_eq(world.terminators.is_terminator_enabled("nbsp"), false)
			helpers.assert_eq(world.terminators.is_terminator_consume("period"), false)
			helpers.assert_eq(world.terminators.is_terminator_consume("star"), true)
			helpers.assert_eq(world.terminators.is_terminator_enabled("custom_§"), false)
			helpers.assert_eq(world.terminators.is_terminator_consume("custom_§"), true)
		end)
	end)

	helpers.it("flips one delimiter's consumption and says so", function()
		World.run(nil, function(world)
			helpers.assert_eq(CLICKS.consumption(world).fn(), true)
			helpers.assert_eq(world.terminators.is_terminator_consume("comma"), true)
			helpers.assert_eq(world.features, { { "delimiter terminators.label_comma" .. SUFFIX, true } })
			helpers.assert_eq(CLICKS.consumption(world).fn(), true)
			helpers.assert_eq(world.terminators.is_terminator_consume("comma"), false)
			helpers.assert_eq(world.changes, 2)
		end)
	end)

	helpers.it("flips one delimiter's tick and says so", function()
		World.run(nil, function(world)
			CLICKS["one tick"](world).fn()
			helpers.assert_eq(world.terminators.is_terminator_enabled("space"), false)
			helpers.assert_eq(world.features, { { "delimiter terminators.label_space", false } })
			helpers.assert_eq(world.changes, 1)
		end)
	end)

	helpers.it("deletes the user's own delimiter once", function()
		World.run(with_custom, function(world)
			local row = CLICKS.delete(world)
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(world.terminators.is_terminator_enabled("custom_§"), false)
			helpers.assert_nil(find(rows_of(world), "Mine"))
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(#Owners.calls(world, "persist_terminators"), 1)
		end)
	end)
end)

helpers.describe("refused word delimiter saving (linux)", function()
	for name, click in pairs(CLICKS) do
		helpers.it("rolls the delimiters back when " .. name .. " cannot be saved", function()
			for _, refusal in ipairs({ false, "raise", "yes", "missing" }) do
				World.run(function(world)
					altered(world)
					if refusal == "missing" then world.ctx.on_persist_terminators = nil
					else world.answers.persist_terminators = refusal end
				end, function(world)
					local before = state(world)
					click(world).fn()
					helpers.assert_eq(state(world), before)
					helpers.assert_eq(world.changes, 0)
					helpers.assert_eq(world.features, {})
					helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"), ROLLED_BACK)
				end)
			end
		end)
	end

	helpers.it("saves without a repaint listener", function()
		World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
			helpers.assert_eq(CLICKS["check all"](world).fn(), true)
		end)
	end)

	helpers.it("puts back only the user's own delimiters after a failed save", function()
		World.run(function(world)
			with_custom(world)
			world.answers.persist_terminators = false
			world.touched = {}
			for _, name in ipairs({ "add_custom_terminator", "remove_custom_terminator" }) do
				local real = world.terminators[name]
				world.terminators[name] = function(key, ...)
					world.touched[#world.touched + 1] = name .. ":" .. key
					return real(key, ...)
				end
			end
		end, function(world)
			CLICKS["check all"](world).fn()
			helpers.assert_eq(world.touched,
				{ "remove_custom_terminator:custom_§", "add_custom_terminator:custom_§" })
		end)
	end)

	helpers.it("writes nothing when the engine refuses the change", function()
		for click, setter in pairs({ ["check all"] = "set_terminators_enabled", restore = "set_terminators_enabled",
			consumption = "set_terminators_consume", ["one tick"] = "set_terminator_enabled" }) do
			World.run(function(world) world.terminators[setter] = function() return false end end, function(world)
				local answered = CLICKS[click](world).fn()
				if click ~= "one tick" then helpers.assert_eq(answered, false, click) end
				helpers.assert_eq(Owners.calls(world, "persist_terminators"), {}, click)
				helpers.assert_eq(world.features, {})
			end)
		end
		World.run(function(world) world.terminators.set_terminators_consume = function() return false end end, function(world)
			helpers.assert_eq(CLICKS.restore(world).fn(), false)
			helpers.assert_eq(Owners.calls(world, "persist_terminators"), {})
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ A new delimiter =======
-- ==================================
-- ==================================

helpers.describe("adding a word delimiter (linux)", function()
	helpers.it("asks for it without blocking and reports whether the prompt opened", function()
		for opens, opened in pairs({ [true] = true, [false] = false, yes = false }) do
			World.run(function(world) world.opens = opens end, function(world)
				helpers.assert_eq(at(rows_of(world), "menu.hotstrings.add_delimiter").fn(), opened)
				local prompt = world.prompts[1]
				helpers.assert_eq({ prompt.title, prompt.text, prompt.initial },
					{ "dialog.hotstrings.new_delimiter_title", "dialog.hotstrings.new_delimiter_prompt", "" })
			end)
		end
	end)

	helpers.it("stores one character, of any width, with the answered consumption", function()
		for _, consume in ipairs({ true, false }) do
			World.run(function(world) world.consume = consume end, function(world)
				helpers.assert_eq(type_delimiter(world, "¤"), true)
				helpers.assert_eq(world.terminators.is_terminator_enabled("custom_¤"), true)
				helpers.assert_eq(world.terminators.is_terminator_consume("custom_¤"), consume)
				helpers.assert_eq(world.asks, { { "dialog.hotstrings.consume_title", "dialog.hotstrings.consume_body",
					"dialog.hotstrings.consume_yes", "dialog.hotstrings.consume_no" } })
				helpers.assert_eq(world.changes, 1)
				helpers.assert_eq(world.errors, {})
			end)
		end
	end)

	helpers.it("stores nothing for a cancel or an unanswerable question", function()
		World.run(nil, function(world)
			helpers.assert_eq(type_delimiter(world, nil), false)
			helpers.assert_eq(world.asks, {})
			helpers.assert_eq(world.errors, {})
		end)
		World.run(function(world) world.consume = nil end, function(world)
			helpers.assert_eq(type_delimiter(world, "¤"), false)
			helpers.assert_eq(world.terminators.is_terminator_enabled("custom_¤"), false)
			helpers.assert_eq(world.errors, {})
			helpers.assert_eq(Owners.calls(world, "persist_terminators"), {})
		end)
	end)

	helpers.it("refuses no character or two", function()
		for _, text in ipairs({ "", "ab", "\128" }) do
			World.run(nil, function(world)
				helpers.assert_eq(type_delimiter(world, text), false)
				helpers.assert_eq(world.errors, { { "dialog.magic_key.error_length" } })
				helpers.assert_eq(world.asks, {})
			end)
		end
	end)

	helpers.it("counts the control characters and the high planes as one character", function()
		for _, text in ipairs({ "\0", "\1", "\127", "\244\128\128\128", "\194\128" }) do
			World.run(nil, function(world)
				type_delimiter(world, text)
				helpers.assert_eq(#world.asks, 1, "asked about the consumption")
			end)
		end
	end)

	helpers.it("says why the engine refused it", function()
		local invalid = "dialog.hotstrings.invalid_title"
		for reason, shown in pairs({ character_collision = { "plain , exists", invalid },
			key_collision = { "plain , exists", invalid },
			invalid_character = { "dialog.hotstrings.invalid_body", invalid }, other = FAILURE }) do
			World.run(function(world)
				world.terminators.add_custom_terminator = function() return false end
				world.terminators.validate_custom_terminator = function(...)
					world.validated = { ... }
					return false, reason
				end
			end, function(world)
				helpers.assert_eq(type_delimiter(world, ","), false)
				helpers.assert_eq(world.errors, { shown })
				helpers.assert_eq(world.validated, { "custom_,", ",", ",", true })
				helpers.assert_eq(Owners.calls(world, "persist_terminators"), {})
			end)
		end
	end)
end)
