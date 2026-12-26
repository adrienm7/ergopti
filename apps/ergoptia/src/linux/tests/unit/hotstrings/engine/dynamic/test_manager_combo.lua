--- tests/unit/hotstrings/engine/dynamic/test_manager_combo.lua

--- ==============================================================================
--- MODULE: Multi-Field @-Tags (Linux)
--- DESCRIPTION:
--- Which fields a tag names, what the magic key types for several of them and
--- every way it refuses, the tag read off the buffer, and the field a template
--- reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_manager_world")

local FAMILY = "hotstrings.dynamic.text_expansion_personal_information.enabled"

--- Types the magic key after `buffer`.
local function trigger(manager, world, buffer, publication)
	local fired, event
	local lines = Seams.logs(function()
		if publication == nil then publication = World.destination() end
		world.publication = publication
		fired, event = manager.on_trigger(buffer, "*", true, publication or nil, World.in_time(world))
	end)
	return fired, event, lines
end

local FILE = '[info]\nfirst_name = "Ada"\nlast_name = "Byron"\niban = "FR76 ab"\nempty = ""\nnum = 4\n'
	.. 'city = "Lyon"\n[letters]\np = "first_name"\nN = "last_name"\ni = "iban"\nv = "empty"\nx = "missing"\n'
	.. 'q = "num"\n"ς" = "city"\nr = "first_name"\nR = "first_name"\ns = "city"\nS = "iban"\nzz = "city"\n'
	.. '"İ" = "city"\n'

helpers.describe("multi-field @-tags", function()
	helpers.it("names one field per letter, in the typed order, whatever the case", function()
		World.ready({ personal = FILE }, function(manager)
			helpers.assert_eq(manager.resolve_combo("np"), { "last_name", "first_name" })
			helpers.assert_eq(manager.resolve_combo("PN"), { "first_name", "last_name" })
			helpers.assert_eq(manager.resolve_combo("σp"), { "city", "first_name" }, "an alias equal in capitals")
			helpers.assert_eq(manager.resolve_combo("rr"), { "first_name", "first_name" }, "twins naming one field")
			helpers.assert_eq(manager.resolve_combo("İp"), { "city", "first_name" })
		end)
	end)

	helpers.it("declines the whole tag for any letter it cannot fill", function()
		World.ready({ personal = FILE }, function(manager)
			for _, tag in ipairs({ "pz", "pv", "px", "pq", "ps", "s", "zz", "" }) do
				helpers.assert_eq(manager.resolve_combo(tag), {}, tag)
				helpers.assert_eq(manager.resolve_combo_values(tag), {}, tag)
			end
			helpers.assert_eq(manager.resolve_combo(nil), {})
			helpers.assert_eq(manager.resolve_combo(12), {})
			helpers.assert_eq(manager.resolve_combo("p\255"), {})
		end)
	end)

	helpers.it("types a named tag as its one field, as stored", function()
		World.ready({ personal = FILE }, function(manager)
			helpers.assert_eq(manager.resolve_combo("IBAN"), { "iban" })
			helpers.assert_eq(manager.resolve_combo_values("IBAN"), { "FR76 ab" })
			helpers.assert_eq(manager.resolve_combo("tel"), {}, "its field is not stored")
			helpers.assert_eq(manager.resolve_combo_values("Np"), { "BYRON", "Ada" })
		end)
		World.ready({ personal = '[info]\niban = ""\n[letters]\ni = "iban"\n' }, function(manager)
			helpers.assert_eq(manager.resolve_combo("iban"), {})
		end)
	end)

	helpers.it("reads the tag the buffer ends with", function()
		World.with({}, function(manager)
			helpers.assert_eq(manager.trailing_tag("see @np"), "np")
			helpers.assert_eq(manager.trailing_tag("@é"), "é")
			helpers.assert_eq(manager.trailing_tag("a@b@cd"), "cd")
			for _, buffer in ipairs({ "", "np", "@", "a@", "@a b", "@a.", "@a1", "bob@mail.com", 5 }) do
				helpers.assert_eq(manager.trailing_tag(buffer), "", tostring(buffer))
			end
			helpers.assert_eq(manager.trailing_tag(nil), "")
		end)
	end)
end)

helpers.describe("multi-field @-tags: typing", function()
	helpers.it("types several fields over the tag and the key, privately", function()
		World.ready({ personal = FILE }, function(manager, world)
			local fired, event, lines = trigger(manager, world, "a @Np*")
			helpers.assert_eq(fired, true)
			helpers.assert_eq(event, { trigger = "@Np*", replacement = "BYRONAda", h_type = "dynamic",
				backspace_count = 4, is_private = true })
			helpers.assert_eq({ world.injected[1][1], world.injected[1][2], world.injected[1][3], world.injected[1][4] },
				{ "fields", 4, { "BYRON", "Ada" }, true })
			helpers.assert_true(world.injected[1][5] == world.publication)
			helpers.assert_eq(world.delays, { { "dynamichotstrings", "personal_info", 4 } })
			helpers.assert_eq(Seams.level(lines, "info"),
				{ "@-combo expansion: '@Np' → 2 field(s), 8 byte(s) (content withheld)." })
		end)
	end)

	helpers.it("counts the letters of a multibyte tag as characters", function()
		World.ready({ personal = FILE }, function(manager, world)
			local _, event = trigger(manager, world, "@σp*")
			helpers.assert_eq(event.backspace_count, 4)
		end)
	end)

	helpers.it("types a named tag's single field, and no single letter", function()
		World.ready({ personal = FILE }, function(manager, world)
			local fired, event = trigger(manager, world, "@iban*")
			helpers.assert_eq({ fired, event.replacement, event.backspace_count }, { true, "FR76 ab", 6 })
		end)
		World.ready({ personal = FILE }, function(manager, world)
			require("hotstrings.engine.dynamic.core").reset_rules()
			helpers.assert_eq((trigger(manager, world, "@p*")), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_eq(World.user_calls(world, "request"), { { "@p" } })
		end)
	end)

	helpers.it("types nothing once the personal family is off", function()
		World.ready({ personal = FILE, prefs = { [FAMILY] = false } }, function(manager, world)
			helpers.assert_eq((trigger(manager, world, "@np*")), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_eq(World.user_calls(world, "request"), { { "@np" } })
		end)
	end)

	helpers.it("types nothing without a destination it can check", function()
		local yes = function() return true end
		World.ready({ personal = FILE }, function(manager, world)
			for index, destination in ipairs({ false, "x", setmetatable({ current = yes, cached = yes }, {}),
				{ current = yes }, { cached = yes }, { current = 1, cached = yes }, { current = yes, cached = 1 } }) do
				local fired, _, lines = trigger(manager, world, "@np*", destination)
				helpers.assert_eq(fired, false, "case " .. index)
				helpers.assert_eq(Seams.level(lines, "warn"),
					{ "Dynamic @-combo expansion refused: no retained text destination (content withheld)." })
			end
			helpers.assert_eq(world.injected, {})
		end)
	end)
end)

helpers.describe("multi-field @-tags: refusals and templates", function()
	helpers.it("says nothing about a destination when the text holds no tag", function()
		World.ready({ personal = FILE }, function(manager, world)
			local fired, _, lines = trigger(manager, world, "plain*", false)
			helpers.assert_eq(fired, false)
			helpers.assert_eq(Seams.level(lines, "warn"), {})
		end)
	end)

	helpers.it("owns a late magic key without handing it to the user's rules", function()
		World.ready({ personal = FILE, user_accepts = true }, function(manager, world)
			world.late = true
			local fired, event, lines = trigger(manager, world, "@np*")
			helpers.assert_eq({ fired, event }, { false })
			local debug_lines = Seams.level(lines, "debug")
			helpers.assert_eq(debug_lines[#debug_lines],
				"@-combo '@np' expired before the magic key (2 field(s), content withheld).")
			helpers.assert_eq(World.user_calls(world, "request"), {})
		end)
	end)

	helpers.it("reports fields that did not commit", function()
		World.ready({ personal = FILE }, function(manager, world)
			for _, delivery in ipairs({ { ok = false }, { ok = 1 }, false, "done" }) do
				world.delivery = delivery
				local fired, event, lines = trigger(manager, world, "@np*")
				helpers.assert_eq({ fired, event }, { false })
				helpers.assert_eq(Seams.level(lines, "error"),
					{ "@-combo output did not commit for '@np' (2 field(s), 8-byte content withheld)." })
			end
		end)
	end)

	helpers.it("says it dropped fields with no injector to type them", function()
		for _, double in ipairs({ false, { inject = function() end } }) do
			World.ready({ personal = FILE, modules = { ["hotstrings.engine.injector"] = double } },
				function(manager, world)
					local fired, _, lines = trigger(manager, world, "@np*")
					helpers.assert_eq(fired, false)
					helpers.assert_eq(Seams.level(lines, "warn"),
						{ "Injector not available — @-combo '@np' dropped (2 field(s), 8-byte content withheld)." })
				end)
		end
	end)

	helpers.it("gives a template the stored field, or why it cannot", function()
		World.ready({ personal = FILE }, function(manager, world)
			helpers.assert_eq({ manager.template_field("first_name") }, { "Ada" })
			helpers.assert_eq({ manager.template_field("empty") }, { "" })
			helpers.assert_eq({ manager.template_field("num") }, { nil, "not_found" })
			helpers.assert_eq({ manager.template_field("nothing") }, { nil, "not_found" })
			world.prefs[FAMILY] = false
			helpers.assert_eq({ manager.template_field("first_name") }, { nil, "unavailable" })
		end)
	end)
end)
