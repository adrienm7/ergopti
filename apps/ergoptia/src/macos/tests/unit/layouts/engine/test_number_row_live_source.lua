--- tests/unit/layouts/engine/test_number_row_live_source.lua

--- ==============================================================================
--- MODULE: Number Row Options, Live: the Source and the Answer (macOS)
--- DESCRIPTION:
--- Which input-source record names the build typing now, what an unreadable or
--- empty source list means, and what the caller is told once the build answered:
--- the menu greys its rows and words its failure from these values alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")

local MODULE = "layouts.engine.emulation.number_row_live"
local INSTALLED = { ergol = { id = "ergol", keyboard_name = "Ergo-L", keycode_convention = "iso" } }

--- Collaborators over one build named « Ergo-L 1 », typing for ergol.
--- @param sources any What the active source list answers; a function is called.
--- @param build table|nil Overrides of the build module.
local function deps_with(sources, build)
	build = build or {}
	return {
		registry = {
			snapshot = function() return { active = "", installed = INSTALLED } end,
			read_local_copy = function(id) return "text of " .. id, nil end,
		},
		build = {
			current = build.current or function() return { n = 1, name = "Ergo-L 1", source_id = "ergol" } end,
			replace = build.replace,
		},
		build_deps = {},
		active_sources = function()
			if type(sources) == "function" then return sources() end
			return sources
		end,
	}
end

local OTHER = { id = "com.apple.keylayout.ABC", name = "ABC", selected = true }

local RECORDS = {
	{ "its name", { { id = "x", name = "Ergo-L 1", selected = true } }, true },
	{ "its bare identifier", { { id = "Ergo-L 1", name = "x", selected = true } }, true },
	{ "the end of its identifier", { { id = "org.unknown.keylayout.Ergo-L 1", name = "x", selected = true } }, true },
	{ "a record after another selected one", { OTHER, { name = "Ergo-L 1", selected = true } }, true },
	{ "a build that is not selected", { { id = "Ergo-L 1", name = "Ergo-L 1", selected = false } }, false },
	{ "a selection macOS does not state as true", { { name = "Ergo-L 1", selected = 1 } }, false },
	{ "an identifier ending without the separator", { { id = "org.My Ergo-L 1", name = "x", selected = true } }, false },
	{ "an identifier holding the name inside", { { id = "org.Ergo-L 1.old", name = "x", selected = true } }, false },
	{ "a record without an identifier", { { name = "x", selected = true } }, false },
	{ "another layout", { OTHER }, false },
	{ "no list at all", nil, false },
	{ "an answer that is no list", 0, false },
	{ "a list that cannot be read", function() error("TIS refused") end, false },
}

local function source_cases()
	helpers.it("recognizes the build typing now by its name or identifier alone", function()
		Scope.run(MODULE, {}, function(Live)
			for _, case in ipairs(RECORDS) do
				local deps = deps_with(case[2])
				local source, reason = Live.source(deps)
				helpers.assert_eq(source ~= nil, case[3], case[1])
				helpers.assert_eq(reason, not case[3] and "no_source_layout" or nil, case[1])
			end
		end)
	end)

	helpers.it("hands the build the layout it types for, its text and its key-code convention", function()
		Scope.run(MODULE, {}, function(Live)
			local source = Live.source(deps_with({ { name = "Ergo-L 1", selected = true } }))
			helpers.assert_eq(source, { id = "ergol", keyboard_name = "Ergo-L", text = "text of ergol", convention = "iso" })
		end)
	end)

	helpers.it("has no source when no build types and the selected layout is not installed here", function()
		Scope.run(MODULE, {}, function(Live)
			local none = deps_with({ OTHER }, { current = function() return nil end })
			helpers.assert_eq({ Live.available(none) }, { false, "no_source_layout" })
			local elsewhere = deps_with({}, {})
			elsewhere.registry.snapshot = function() return { active = "bepo", installed = INSTALLED } end
			helpers.assert_eq({ Live.available(elsewhere) }, { false, "no_source_layout" })
			elsewhere.registry.snapshot = function() return { active = "ergol" } end
			helpers.assert_eq({ Live.available(elsewhere) }, { false, "no_source_layout" })
		end)
	end)

	helpers.it("asks the driver's own registry, build and source list when none is given", function()
		local asked = {}
		local stand_in = deps_with({ { name = "Ergo-L 1", selected = true } })
		local build_deps = {}
		Scope.run(MODULE, {
			["layouts.engine.registry.registry"] = stand_in.registry,
			["layouts.engine.registry.rows_build"] = {
				default_deps = function() return build_deps end,
				current = function(deps) asked.deps = deps; return stand_in.build.current() end,
			},
			["layouts.engine.input_sources"] = { list_active_keyboard_layouts = stand_in.active_sources },
		}, function(Live)
			helpers.assert_eq({ Live.available() }, { true })
			helpers.assert_true(asked.deps == build_deps, "the build reads its record through its own collaborators")
		end)
	end)
end

local function apply_cases()
	helpers.it("passes the build's outcome on, once, and logs it", function()
		local rows = { order = "digits", edges = true }
		for _, case in ipairs({
			{ { true, { build = "b" } }, { n = 4, true, nil, nil, { build = "b" } }, "info" },
			{ { false, "select_refused", "MISS" }, { n = 4, false, "select_refused", "MISS", nil }, nil },
		}) do
			Scope.run(MODULE, {}, function(Live, lines)
				local seen, answers = nil, {}
				local deps = deps_with({ { name = "Ergo-L 1", selected = true } }, { replace = function(source, chosen, done, deps)
					seen = { source.id, chosen, deps }
					done(table.unpack(case[1]))
					return "dispatched"
				end })
				local dispatched = Live.apply(rows, function(...) answers[#answers + 1] = table.pack(...) end, deps)
				helpers.assert_eq(dispatched, "dispatched", "the build's own dispatch answer")
				helpers.assert_eq(answers, { case[2] })
				helpers.assert_eq(seen[1], "ergol")
				helpers.assert_true(seen[2] == rows and seen[3] == deps.build_deps, "the choice and the build's collaborators")
				helpers.assert_eq(Scope.count(lines, "info"), case[3] and 1 or 0, "the field run counts one line per live apply")
				if case[3] then helpers.assert_eq({ lines[1][4], lines[1][5] }, { "digits", "true" }, "with the choice applied") end
			end)
		end
	end)

	helpers.it("warns once under its own tag when nothing takes the options", function()
		Scope.run(MODULE, {}, function(Live, lines)
			local answer
			local dispatched = Live.apply({ order = "digits" }, function(...) answer = table.pack(...) end, deps_with({ OTHER }))
			helpers.assert_eq(dispatched, false)
			helpers.assert_eq(answer, { n = 4, false, "no_source_layout", "no_source_layout", nil })
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq({ lines[1][1], lines[1][2] }, { "warn", "keymap.number_row_live" })
		end)
	end)
end

helpers.describe("number row live on macOS: which record is the build typing now", source_cases)
helpers.describe("number row live on macOS: what a live apply answers", apply_cases)
