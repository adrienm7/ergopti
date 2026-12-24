--- _shared/tests/lua/settings_scope/scope_transaction/edits.lua

--- ==============================================================================
--- MODULE: Scoped Transaction Edit Vectors
--- DESCRIPTION:
--- Edit rows: their refusals before any plan, the value policy and the single file
--- an edit may touch.
--- ==============================================================================

local Codec = require("core.text.engine.toml_codec")
local World = require("tests.lua.settings_scope.scope_transaction.world")

local CANDIDATE, build = World.CANDIDATE, World.build

--- Opens an owner that records each edit row it validates.
--- @param change function|nil Adjusts the world before it opens.
--- @return table world
	local function editor(change)
		local world = build()
		world.validated = {}
		world.options.validate_update = function(scope, row)
			world.validated[#world.validated + 1] = { scope, row }
			if world.answers.validate ~= nil then return world.answers.validate end
			return true
		end
		if change then change(world) end
		world.open()
		return world
	end

--- Detached edits and owners without edits.
local function edits_publication(helpers)
	local eq = helpers.assert_eq
	helpers.it("publishes detached edits through the same steps", function()
		local world = editor()
		local rows = { { section = "a", key = "key", value = "x" }, { section = "a", key = "gone", delete = true } }
		eq({ world.owner.apply_updates("whole", rows) }, { true, nil, CANDIDATE })
		eq(world.take(), { "plan whole clear 2", "prepare config 2 true", "capture", "write config.bak absent", "apply", "write config ok" })
		eq({ world.updates, world.validated }, { rows, { { "whole", rows[1] }, { "whole", rows[2] } } })
		eq({ rawequal(world.updates[1], rows[1]), rawequal(world.updates, rows) }, { false, false })
		local intentional = { section = "shortcuts.keyboard", key = "ctrl_a", value = "none", intent = require("shortcuts.engine.assignment").INTENT }
		world = editor()
		eq(world.owner.apply_updates("whole", { intentional }), true)
		eq(world.updates, { intentional })
	end)

	helpers.it("refuses an owner without edits and a list that is none", function()
		local message = "scope does not own edit rows"
		local row = { section = "a", key = "key", value = "x" }
		for label, world in pairs({
			unvalidated = editor(function(world) world.options.validate_update = nil end),
			narrowed = editor(function(world) world.options.select = function() return true end end),
		}) do eq({ world.owner.apply_updates("whole", { row }) }, { false, message }, label) end
		local world = editor()
		for label, rows in pairs({ scalar = "rows", number = 3, empty = {}, inherited = setmetatable({ row }, {}), named = { a = row } }) do
			eq({ world.owner.apply_updates("whole", rows) }, { false, message }, label)
		end
		eq(world.calls, {})
	end)
end

--- Malformed rows and the boolean policy.
local function edits_rows(helpers)
	local eq = helpers.assert_eq
	helpers.it("names what is wrong in an edit row before any plan", function()
		local good = { section = "a", key = "key", value = "x" }
		local other, third = { section = "a", key = "other", value = "x" }, { section = "a", key = "third", value = "x" }
		local world = editor()
		for _, case in ipairs({
			{ "invalid edit rows", { good, named = good } }, { "invalid edit rows", { good, [0] = good } }, { "invalid edit rows", { good, other, [1.5] = third } },
			{ "sparse edit rows", { good, nil, third } }, { "invalid edit rows", { "row" } }, { "invalid edit rows", { 5 } }, { "invalid edit rows", { setmetatable({ section = "a", key = "b", value = "x" }, {}) } },
			{ "invalid edit row field", { { section = "a", key = "b", value = "x", extra = true } } },
			{ "invalid edit row value", { { key = "b", value = "x" } } }, { "invalid edit row value", { { section = "", key = "b", value = "x" } } },
			{ "invalid edit row value", { { section = "a", value = "x" } } }, { "invalid edit row value", { { section = "a", key = "", value = "x" } } },
			{ "invalid edit row value", { { section = "a", key = "b" } } }, { "invalid edit row value", { { section = "a", key = "b", value = 3 } } },
			{ "invalid edit row value", { { section = "a", key = "b", value = true } } },
			{ "invalid edit row value", { { section = "a", key = "b", delete = false, value = "x" } } },
			{ "invalid edit row value", { { section = "a", key = "b", delete = true, value = "x" } } },
			{ "invalid assignment intent", { { section = "a", key = "b", value = "x", intent = "keep" } } },
			{ "duplicate edit row", { { section = "a", key = "b.c", value = "x" }, { section = "a.b", key = "c", value = "x" } } },
			{ "duplicate edit row", { good, { section = "a", key = "key", value = "y" } } },
		}) do eq({ world.owner.apply_updates("whole", case[2]) }, { false, case[1] }, case[1]) end
		eq({ world.calls, world.validated, world.owner.pending() }, { {}, {}, false })
	end)

	helpers.it("accepts a boolean value only under its policy", function()
		local rows = { { section = "a", key = "key", value = false } }
		local world = editor(function(world) world.options.allow_boolean = true end)
		eq(world.owner.apply_updates("whole", rows), true)
		eq(world.updates, rows)
		eq({ world.owner.apply_updates("whole", { { section = "a", key = "key", value = 3 } }) }, { false, "invalid edit row value" })
		world = editor(function(world) world.options.allow_boolean = false end)
		eq({ world.owner.apply_updates("whole", rows) }, { false, "invalid edit row value" })
	end)
end

--- Unowned rows and the candidate handed to the runtime.
local function edits_ownership(helpers)
	local eq = helpers.assert_eq
	helpers.it("refuses an unowned row and a scope that also restores a preset file", function()
		local rows = { { section = "a", key = "key", value = "x" } }
		for _, answer in ipairs({ false, 1 }) do
			local world = editor()
			world.answers.validate = answer
			eq({ world.owner.apply_updates("whole", rows) }, { false, "edit row is not owned or valid" })
			eq(world.take(), { "plan whole clear 2" })
		end
		local world = editor(function(world) world.with_preset("preset", { "p" }, "") end)
		eq({ world.owner.apply_updates("whole", rows) }, { false, "edit requires a single-file scope" })
		eq({ world.take(), #world.validated }, { { "plan whole clear 2" }, 0 })
	end)

	helpers.it("decodes the candidate of an edit for the runtime", function()
		local world = editor()
		world.candidate = '[a]\nkey = "x"\n'
		world.owner.apply_updates("whole", { { section = "a", key = "key", value = "x" } })
		eq(world.seen.apply[1], Codec.decode('[a]\nkey = "x"\n'))
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("scope transaction edits (boundaries)", function()
		edits_publication(helpers)
		edits_rows(helpers)
		edits_ownership(helpers)
	end)
end
