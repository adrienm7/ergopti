--- tests/unit/hotstrings/engine/expander/expansion/test_collision_report.lua

--- ==============================================================================
--- MODULE: Hotstring collision report (macOS)
--- DESCRIPTION:
--- Replays the shared collision_report_vectors.json corpus through the shared
--- collision module, then builds a live registry and checks the line the boot
--- logs after its final sort (Registry.collision_report). The same corpus runs on
--- Linux (test_collision_report.lua) and Windows (test_collision_report.ahk).
--- ==============================================================================

local helpers = require("tests.helpers")

local _     = helpers.load_with_stubs("core.logger.engine.logger")
local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
local Collisions = require("hotstrings.engine.matcher.collisions")

--- Reads the shared corpus.
--- @return table corpus
local function load_corpus()
	local path = helpers.driver_root() .. "/../_shared/tests/corpus/hotstrings/collision_report_vectors.json"
	local file = assert(io.open(path, "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw), "collision_report_vectors.json must be valid JSON")
end

--- Builds a live registry holding one entry per rule, each in its own group.
--- @param rules table Array of { group, section, trigger, replacement, opts }.
--- @return table Registry
local function fresh_registry(rules)
	for name in pairs(package.loaded) do
		if type(name) == "string" and helpers.in_module_family(name, "hotstrings.engine.expander", true)
			and name ~= "hotstrings.engine.expander.state" then
			package.loaded[name] = nil
		end
	end
	local Registry = require("hotstrings.engine.expander.registry")
	local state = State.new({ trigger_char = "\xe2\x98\x85", expansion_delay = 0.4 }, {})
	Registry.init(state)
	for _, rule in ipairs(rules) do
		state.current_group = rule.group
		local opts = rule.opts or {}
		opts.section = rule.section
		Registry.add(rule.trigger, rule.replacement, opts)
	end
	Registry.sort_mappings()
	return Registry
end

local CORPUS = load_corpus()

helpers.describe("macOS: the shared collision_report_vectors.json corpus", function()
	helpers.it("the corpus holds vectors (hotstring-collision-report)", function()
		helpers.assert_true(#CORPUS.vectors >= 10, "collision_report_vectors.json must hold its vectors")
	end)

	for _, vector in ipairs(CORPUS.vectors) do
		helpers.it(vector.id .. " (hotstring-collision-report)", function()
			local line, report = Collisions.report(vector.records)
			helpers.assert_eq(line or "", vector.expected.line, vector.description)
			helpers.assert_eq(#report.overrides, #(vector.expected.overrides or {}), "override count")
			helpers.assert_eq(#report.masks, #(vector.expected.masks or {}), "mask count")
		end)
	end
end)

helpers.describe("macOS registry: the collision line of the loaded mappings", function()
	helpers.it("names the overridden emoji and leaves private entries out (hotstring-collision-report)", function()
		local Registry = fresh_registry({
			{ group = "french_magickey", section = "abbreviations_everyday", trigger = "ordi★",
				replacement = "ordinateur", opts = { auto_expand = true, is_word = true } },
			{ group = "french_magickey_emojis", section = "text_expansion_emojis", trigger = "ordi★",
				replacement = "💻", opts = { auto_expand = true, is_word = true, is_case_sensitive = true } },
			{ group = "dynamichotstrings", section = "phoneprefixes", trigger = "0612",
				replacement = "0612345678", opts = { auto_expand = true, is_private = true } },
			{ group = "dynamichotstrings_bis", section = "phoneprefixes", trigger = "0612",
				replacement = "0699999999", opts = { auto_expand = true, is_private = true } },
		})
		local line = Registry.collision_report()
		helpers.assert_type(line, "string", "the shadowed emoji must be reported")
		helpers.assert_true(line:find("'ordi★' french_magickey.abbreviations_everyday wins over "
			.. "french_magickey_emojis.text_expansion_emojis (order)", 1, true) ~= nil, line)
		helpers.assert_true(line:find("0612", 1, true) == nil, "a private trigger is never logged")
	end)

	helpers.it("reports nothing when no two sources meet (hotstring-collision-report)", function()
		local Registry = fresh_registry({
			{ group = "a", section = "one", trigger = "cad", replacement = "c’est-à-dire",
				opts = { auto_expand = false, is_word = true } },
		})
		helpers.assert_nil(Registry.collision_report())
	end)
end)
