--- _shared/tests/lua/settings_scope/scope_transaction/second_files.lua

--- ==============================================================================
--- MODULE: Scoped Transaction Second File Vectors
--- DESCRIPTION:
--- Presets and companions: which rows each owns, the order their files are
--- published and undone in, and each unusable or overtaken one.
--- ==============================================================================

local World = require("tests.lua.settings_scope.scope_transaction.world")

local SOURCE, ROW, build = World.SOURCE, World.ROW, World.build

--- One planned row.
local function row(section, key) return { section = section, key = key, value = 2 } end

--- Row routing and publication order.
local function second_files_routing(helpers)
	local eq = helpers.assert_eq
	helpers.it("routes rows by whole path segments and publishes presets, companions, then the configuration", function()
		local world = build()
		world.plan.operations = { row("p", "one"), row("p.deep", "two"), row("pp", "three"), row("c1.x", "four"), row("c1", "x"), row("c2", "five"),
			row("free", "six") }
		world.with_preset("preset", { "p" }, "[p]\nlist = []\n")
		world.with_companion("side2", { "c2" }, "[c2]\nkey = 2\n")
		world.with_companion("side1", { "other", "c1.x" }, "[c1]\nkey = 2\n")
		world.disk.preset, world.disk.side1 = "[p]\nkey = 1\nempty = []\n", "[c1]\nkey = 1\n"
		eq(world.open().apply("whole", "clear"), true)
		eq(world.take(), { "plan whole clear 2", "plan whole clear 4", "prepare config 2 true", "render preset clear 2", "companion side1 2 true",
			"companion side2 1 true", "capture", "write preset.bak absent", "write side1.bak absent", "write config.bak absent", "apply",
			"write preset ok", "write side1 ok", "write side2 absent", "write config ok" })
		eq(world.updates, { row("pp", "three"), row("free", "six") })
		eq({ world.seen.preset[2], world.seen.side1, world.seen.side2 },
			{ { row("p", "one"), row("p.deep", "two") }, { row("c1.x", "four"), row("c1", "x") }, { row("c2", "five") } })
		eq({ world.disk["preset.bak"], world.disk["side1.bak"], world.disk["side2.bak"] }, { "[p]\nkey = 1\nempty = []\n", "[c1]\nkey = 1\n" })
		local document, shapes = world.seen.preset[1], world.seen.preset[3]
		eq({ document, shapes.arrays[document.p.empty] }, { { p = { key = 1, empty = {} } }, true })
		for _, port in ipairs({ "capture", "apply" }) do
			local rendered = world.seen[port][port == "capture" and 4 or 5]
			eq({ rendered.preset.decoded, rendered.preset.candidate, rendered.preset.source },
				{ { p = { list = {} } }, "[p]\nlist = []\n", { status = "ok", content = "[p]\nkey = 1\nempty = []\n" } })
			eq(rendered.preset.shapes.arrays[rendered.preset.decoded.p.list], true)
			eq({ rendered.side1.decoded, rendered.side1.candidate, rendered.side1.source, rendered.side1.published },
				{ { c1 = { key = 2 } }, "[c1]\nkey = 2\n", { status = "ok", content = "[c1]\nkey = 1\n" }, true })
			eq(type(rendered.side1.shapes.arrays), "table")
			eq({ rendered.side2.source, rendered.side2.published }, { { status = "absent" }, true })
		end
		eq(world.owner.revert(), true)
		eq(world.take(), { "restore original", "write config ok", "delete side2", "write side1 ok", "write preset ok" })
		eq({ world.disk.preset, world.disk.side1, world.disk.side2, world.disk.config }, { "[p]\nkey = 1\nempty = []\n", "[c1]\nkey = 1\n", nil, SOURCE })
	end)

	helpers.it("undoes the files already published when a later one refuses", function()
		local world = build()
		world.with_preset("preset", { "p" }, "[p]\nkey = 2\n")
		world.with_companion("side", { "c" }, "[c]\nkey = 2\n")
		world.disk.preset = "[p]\nkey = 1\n"
		world.script.config = { false, false, "disk full" }
		local committed, detail = world.open().apply("whole", "clear")
		eq({ committed, detail }, { false, "disk full" })
		local calls = world.take()
		eq({ calls[#calls - 3], calls[#calls - 2], calls[#calls - 1], calls[#calls] },
			{ "write config ok", "restore original", "delete side", "write preset ok" })
		eq({ world.disk.preset, world.disk.side, world.disk.config }, { "[p]\nkey = 1\n", nil, SOURCE })
	end)

	helpers.it("leaves the configuration alone when a preset owns every row", function()
		local world = build()
		world.disk = {}
		world.plan.operations = {}
		world.with_preset("preset", nil, "[p]\nkey = 2\n")
		eq({ world.open().apply("whole", "recommended") }, { true })
		eq(world.take(), { "plan whole recommended 2", "plan whole recommended 4", "render preset recommended 0", "capture", "apply", "write preset absent" })
		eq({ world.disk, world.seen.preset[1] }, { { preset = "[p]\nkey = 2\n" }, {} })
		eq(world.seen.capture[4].preset.source, { status = "absent" })
		eq({ world.seen.apply[1] == nil, world.seen.apply[2] }, { true, {} })
		world = build()
		world.plan.operations = {}
		eq(world.open().apply("whole", "clear"), true)
		eq(world.take()[3], "prepare config 0 true", "without a preset the configuration is prepared even without rows")
		eq({ rawget(_G, "plan"), rawget(_G, "prepared"), rawget(_G, "why") }, {}, "a request leaks no global")
		world = build()
		world.with_preset("preset", nil, "[p]\nkey = 2\n")
		eq(world.open().apply("whole", "clear"), true)
		eq({ world.updates, world.seen.preset[2] }, { { ROW }, {} }, "a preset without prefixes absorbs no row")
	end)
end

--- Companion order and unusable owners.
local function second_files_inventory(helpers)
	local eq = helpers.assert_eq
	local _, refused = World.asserters(helpers)
	helpers.it("asks its companions in the order of their names", function()
		local world, expected = build(), {}
		for _, id in ipairs({ "u", "q", "t", "p", "s", "r" }) do world.with_companion(id, { id }, "") end
		for _, id in ipairs({ "p", "q", "r", "s", "t", "u" }) do expected[#expected + 1] = "companion " .. id .. " 0 true" end
		world.open().apply("whole", "clear")
		local asked = {}
		for _, call in ipairs(world.take()) do if call:match("^companion") then asked[#asked + 1] = call end end
		eq(asked, expected)
	end)

	helpers.it("names each unusable preset", function()
		for _, case in ipairs({
			{ "preset preset source is unreadable: device lost", function(world) world.unreadable.preset = true end, 0 },
			{ "preset preset source is not valid TOML", function(world) world.disk.preset = "[p\n" end, 0 },
			{ "preset preset rendered no candidate", function(world) world.options.presets.preset.render = function() end end, 0 },
			{ "preset preset candidate is not valid TOML", function(world) world.options.presets.preset.render = function() return "[p\n" end end, 0 },
		}) do
			local world = build()
			world.with_preset("preset", { "p" }, "[p]\nkey = 2\n")
			case[2](world)
			world.open()
			refused(world, case[1], { "plan whole clear 2", "plan whole clear 4", "prepare config 1 true" }, case[1])
		end
	end)

	helpers.it("names each unusable companion", function()
		local inexact = "companion side did not return an exact source and candidate"
		local absent = { status = "absent" }
		for _, case in ipairs({
			{ "not writable", { false, "not writable" } }, { "truthy", { 1, "truthy", "", absent } },
			{ inexact, { true, nil, nil, absent } }, { inexact, { true, nil, "" } }, { inexact, { true, nil, "", { status = "error" } } },
			{ inexact, { true, nil, "", { status = "ok" } } }, { "companion side candidate is not valid TOML", { true, nil, "[c\n", absent } },
		}) do
			local world = build()
			world.with_companion("side", { "c" }, "")
			world.companion.side = case[2]
			world.open()
			refused(world, case[1], { "plan whole clear 2", "plan whole clear 4", "prepare config 1 true", "companion side 0 true" }, case[1])
		end
	end)
end

--- Unchanged and overtaken companions, selected rows.
local function second_files_overtaken(helpers)
	local eq = helpers.assert_eq
	local _, refused = World.asserters(helpers)
	helpers.it("shows an unchanged companion to the runtime and never writes it", function()
		for _, content in ipairs({ "[c]\nkey = 1\n", false }) do
			local world = build()
			world.disk.side = content or nil
			world.with_companion("side", { "c" }, content or "")
			eq(world.open().apply("whole", "clear"), true)
			eq(world.seen.apply[5].side.published, false)
			eq(world.seen.apply[5].side.source, content and { status = "ok", content = content } or { status = "absent" })
			eq({ world.disk.side, world.disk["side.bak"] }, { content or nil })
		end
		local world = build()
		world.disk.side = ""
		world.with_companion("side", { "c" }, "[c]\nkey = 2\n")
		world.open().apply("whole", "clear")
		eq({ world.seen.apply[5].side.published, world.disk["side.bak"], world.disk.side }, { true, "", "[c]\nkey = 2\n" })
	end)

	helpers.it("refuses a companion another writer changed at any moment before the publication", function()
		local cases = {
			{ "scope preparation changed before capture", "companion", {} }, { "scope preparation changed during capture", "capture", { "capture" } },
			{ "scope preparation changed before runtime", "write", { "capture", "write config.bak absent" } },
			{ "scope preparation changed during runtime", "apply", { "capture", "write config.bak absent", "apply", "restore original" } },
		}
		for _, case in ipairs(cases) do
			for _, content in ipairs({ "[c]\nkey = 1\n", false }) do
				local world = build()
				world.disk.side = content or nil
				world.with_companion("side", { "c" }, content or "")
				-- The companion's own answer is fixed first: only the disk moves.
				world.companion.side = { true, nil, content or "", world.source("side") }
				world.at = { [case[2]] = function() world.disk.side = "[c]\nkey = 9\n" end }
				world.open()
				local calls = { "plan whole clear 2", "plan whole clear 4", "prepare config 1 true", "companion side 0 true" }
				for _, call in ipairs(case[3]) do calls[#calls + 1] = call end
				refused(world, case[1], calls, case[1])
				eq(world.disk.side, "[c]\nkey = 9\n")
			end
		end
		local world = build()
		world.disk.preset = "[p]\nkey = 1\n"
		world.with_preset("preset", { "p" }, "[p]\nkey = 2\n")
		world.with_companion("side", { "c" }, "")
		world.at = { write = function() world.disk.side = "[c]\nkey = 9\n" end }
		eq({ world.open().apply("whole", "clear") }, { false, "scope preparation changed before backup" })
		eq(world.disk["config.bak"], nil)
	end)

	helpers.it("plans only the rows its host selects", function()
		local world = build()
		world.plan.operations = { row("a", "kept"), row("a", "left"), row("a", "truthy") }
		world.options.select = function(path)
			if path == "a.truthy" then return 1 end
			return path == "a.kept"
		end
		world.open().apply("whole", "clear")
		eq(world.updates, { row("a", "kept") })
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("scope transaction second files (boundaries)", function()
		second_files_routing(helpers)
		second_files_inventory(helpers)
		second_files_overtaken(helpers)
	end)
end
