--- tests/unit/shortcuts/manager/test_wrap_catalogue.lua

--- ==============================================================================
--- MODULE: Wrap Symbol Catalogue And Choices (Linux shortcuts)
--- DESCRIPTION:
--- The pairs offered and wrapped come from the shared catalogue filtered by the
--- user's choices; an unreadable catalogue or choice wraps nothing and says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")
local Writers = require("tests.unit.shortcuts.manager.writer_double")
local Catalogue = require("tests.unit.shortcuts.manager.catalogue_double")

--- Loads the manager over a modified catalogue source.
local function loaded(change, body)
	Fixture.with({ init = false, prepare = function(world)
		Catalogue.prepare(world)
		if change then change(world) end
	end }, body)
end

local function pair(left, right, default, codepoint)
	return { left = left, right = right, enabled_by_default = default, show_codepoint = codepoint }
end

helpers.describe("shortcuts manager: the wrap catalogue", function()
	local function check(world, manager)
		helpers.assert_eq(manager.get_wrap_groups(), {
			{ i18n = "group.one", pairs = { pair("A", "B", true, true), pair("(", ")", true, false) } },
			{ pairs = { pair("[", "]", false, false) } },
			{ pairs = {} },
		})
		helpers.assert_eq(manager.get_wrap_pair_list(),
			{ pair("A", "B", true, true), pair("(", ")", true, false), pair("[", "]", false, false) })
		local lookup = manager.get_wrap_pairs()
		local keys = {}
		for key in pairs(lookup) do keys[#keys + 1] = key end
		table.sort(keys)
		helpers.assert_eq(keys, { "(", ")", "A", "B", "[", "]" })
		helpers.assert_true(world.logged("info", "(6 lookup key(s))"))
		helpers.assert_eq(manager.get_wrap_pair("B"), { left = "A", right = "B" })
		helpers.assert_nil(manager.get_wrap_pair("["), "a pair shipped switched off does not wrap")
		local left, right = manager.resolve_wrap_pair("[")
		helpers.assert_eq({ left, right }, { "[", "]" })
	end

	helpers.it("keeps the well formed pairs, grouped and in order", function()
		loaded(nil, check)
	end)

	helpers.it("reads a catalogue saved with a byte-order mark", function()
		loaded(function(world) world.catalogue = "\239\187\191" .. Catalogue.PAIRS end, check)
	end)

	helpers.it("answers copies the caller cannot change", function()
		loaded(nil, function(_, manager)
			local groups, list = manager.get_wrap_groups(), manager.get_wrap_pair_list()
			groups[1].pairs[1].left = "changed"
			list[1].left = "changed"
			helpers.assert_eq(manager.get_wrap_groups()[1].pairs[1].left, "A")
			helpers.assert_eq(manager.get_wrap_pair_list()[1].left, "A")
		end)
	end)
end)

helpers.describe("shortcuts manager: an unusable wrap catalogue", function()
	local failures = {
		["a JSON module without a decoder"] = { error = "JSON decoder unavailable", change = function()
			package.loaded["core.text.engine.json"] = {}
		end },
		["a JSON module that is no table"] = { error = "JSON decoder unavailable", change = function()
			package.loaded["core.text.engine.json"] = "json"
		end },
		["no JSON module"] = { error = "JSON decoder unavailable", change = function()
			package.loaded["core.text.engine.json"] = nil
			package.preload["core.text.engine.json"] = function() error("missing") end
		end },
		["no resolvable path"] = { error = "Could not resolve the shared wrap-symbols path",
			change = function(world) world.catalogue_path = nil end },
		["no reader"] = { error = "reader unavailable", change = Writers.absent },
		["an unreadable file"] = { error = "unreadable at '/fixture/wrap_symbols.json'",
			change = function(world) world.catalogue_status = "error" end },
		["a read that answers no text"] = { error = "unreadable at",
			change = function(world) world.catalogue = false end },
		["a file that is not JSON"] = { error = "failed to parse",
			change = function(world) world.catalogue = "{" end },
		["a file that is no object"] = { error = "failed to parse",
			change = function(world) world.catalogue = "3" end },
		["a file without groups"] = { error = "failed to parse",
			change = function(world) world.catalogue = "{\"groups\":1}" end },
	}
	for name, case in pairs(failures) do
		helpers.it("offers no pair with " .. name .. ", and says why", function()
			loaded(case.change, function(world, manager)
				helpers.assert_eq(manager.get_wrap_pairs(), {})
				helpers.assert_eq(manager.get_wrap_pair_list(), {})
				helpers.assert_eq(manager.get_wrap_groups(), {})
				helpers.assert_true(world.logged("error", case.error), case.error)
			end)
		end)
	end

	helpers.it("takes one character only, though a spaced guillemet is a lookup key", function()
		Fixture.with(nil, function(_, manager)
			helpers.assert_true(manager.get_wrap_pairs()["« "] ~= nil)
			helpers.assert_nil(manager.get_wrap_pair("« "))
		end)
	end)

	for _, key in ipairs({ "shortcuts.enabled", "shortcuts.wrap_text_if_selected" }) do
		helpers.it("refuses to load when the manifest default of " .. key .. " is no boolean", function()
			local ok, message = pcall(Fixture.with, { init = false, prepare = function()
				local real = require("menu.engine.manifest_reader")
				package.loaded["menu.engine.manifest_reader"] = setmetatable({ default_for = function(path)
					if path == key then return "yes" end
					return real.default_for(path)
				end }, { __index = real })
			end }, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find(key .. " must be a boolean", 1, true) ~= nil, tostring(message))
		end)
	end
end)

--- A manager over a persisted configuration.
local function persisted(content, body)
	Fixture.with_config(content, function(path)
		Fixture.with({ init = { persist = true, config_path = path } }, function(world, manager)
			body(world, manager, path)
		end)
	end)
end

local PAREN_OFF = "[shortcuts.wrap_symbols.states]\n\"(\" = false\n"

helpers.describe("shortcuts manager: the user's wrap choices", function()
	helpers.it("wraps with the defaults when nothing is persisted", function()
		Fixture.with_config(PAREN_OFF, function(path)
			Fixture.with({ init = { config_path = path } }, function(_, manager)
				helpers.assert_eq(manager.get_wrap_pair("("), { left = "(", right = ")" })
				helpers.assert_nil(manager.get_wrap_choices())
				local committed, reason = manager.commit_wrap_choices(function() return true end)
				helpers.assert_eq({ committed, reason }, { false, "configuration_busy" })
				helpers.assert_eq(Fixture.read(path), PAREN_OFF)
			end)
		end)
	end)

	helpers.it("goes back to the defaults when persistence is dropped", function()
		persisted(PAREN_OFF, function(_, manager)
			helpers.assert_nil(manager.get_wrap_pair("("))
			manager.init({ persist = false })
			helpers.assert_eq(manager.get_wrap_pair("("), { left = "(", right = ")" })
		end)
	end)

	helpers.it("applies the saved choices and answers them", function()
		persisted(PAREN_OFF, function(_, manager)
			helpers.assert_nil(manager.get_wrap_pair("("))
			helpers.assert_eq(manager.get_wrap_choices().states["("], false)
		end)
	end)

	helpers.it("saves a change, applies it and advances the revision", function()
		persisted(nil, function(_, manager)
			local epoch = manager.wrap_selection_epoch()
			local committed = manager.commit_wrap_choices(function(candidate)
				candidate.wrap_symbol_states["("] = false
				return true
			end)
			helpers.assert_eq(committed, true)
			helpers.assert_nil(manager.get_wrap_pair("("))
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch + 1)
		end)
	end)

	helpers.it("leaves the revision alone when nothing is saved", function()
		persisted(nil, function(_, manager)
			local epoch = manager.wrap_selection_epoch()
			local committed, reason = manager.commit_wrap_choices(function() return false end)
			helpers.assert_eq(committed, false)
			helpers.assert_true(reason ~= nil)
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch)
		end)
	end)

	helpers.it("wraps with no pair when the choices cannot be read", function()
		persisted("[shortcuts\n", function(world, manager)
			helpers.assert_nil(manager.get_wrap_pair("("))
			helpers.assert_nil(manager.get_wrap_choices())
			helpers.assert_true(world.logged("error", "Wrap-symbol choices unreadable"))
		end)
	end)
end)
