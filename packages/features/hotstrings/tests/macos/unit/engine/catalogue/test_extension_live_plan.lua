--- tests/unit/hotstrings/engine/catalogue/test_extension_live_plan.lua

--- ==============================================================================
--- MODULE: Live Extension Generation, Plan and Application
--- DESCRIPTION:
--- What moves between two generations, what the registry is asked and in which
--- order, what a refusal leaves behind, the boot lists and the observer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Live = require("hotstrings.engine.catalogue.extension_live")

local METHODS = { "load_toml", "reroute_toml", "unregister_group", "registry_transaction", "list_groups",
	"get_sections", "is_section_enabled", "apply_hotstring_preferences" }

local function pack(id, ...)
	local files = {}
	for _, stem in ipairs({ ... }) do files[#files + 1] = { stem = stem, path = "/" .. id .. "/" .. stem } end
	return { id = id, toml_files = files }
end

local function generation(packs, routes) return { packs = packs or {}, routes = routes or {} } end

--- A packs module whose route_in reads the generation's routes.
local function packs_port(extra)
	local port = { route_in = function(gen, category, own)
		local route = gen.routes[category]
		if not route then return own, nil end
		return route.path or own, route.section_sources
	end }
	for key, value in pairs(extra or {}) do port[key] = value end
	return port
end

local function plan_of(old, new, registered, own)
	return Live.plan(old, new, registered or {}, { packs = packs_port(), bundled_source = function(category)
		return (own or {})[category], false
	end })
end

helpers.describe("live extensions: what moves", function()
	helpers.it("removes registered groups that left, loads new ones and moves changed files", function()
		local moved = pack("b", "x")
		moved.toml_files[1].path = "/elsewhere/x"
		local plan = plan_of(
			generation({ pack("a", "z", "y"), pack("b", "x"), pack("c", "k") }),
			generation({ pack("d", "m", "l"), moved, pack("c", "k") }),
			{ ["ext:a:y"] = true, ["ext:b:x"] = true, ["ext:c:k"] = false })
		helpers.assert_eq(plan.remove, { "ext:a:y" })
		helpers.assert_eq(plan.reroute, { { name = "ext:b:x", path = "/elsewhere/x" } })
		helpers.assert_eq({ plan.load[1].name, plan.load[2].name, plan.load[3] }, { "ext:d:l", "ext:d:m", nil })
		helpers.assert_eq(plan.load[1].path, "/d/l")
		helpers.assert_eq(plan.load[1].pack.id, "d")
		helpers.assert_eq(plan.load[1].file.stem, "l")
	end)

	helpers.it("moves a registered group the committed generation did not know", function()
		local plan = plan_of(generation(), generation({ pack("a", "y") }), { ["ext:a:y"] = true })
		helpers.assert_eq(plan.reroute, { { name = "ext:a:y", path = "/a/y" } })
		helpers.assert_eq(plan.load, {})
	end)

	helpers.it("moves a bound category only when its file or section sources change", function()
		local function sources(path, ...) return { section_sources = { { path = path, sections = { ... } } } } end
		local cases = {
			{ old = sources("/p", "a", "b"), new = sources("/p", "a", "b"), moves = false },
			{ old = sources("/p", "a", "b"), new = sources("/q", "a", "b"), moves = true },
			{ old = sources("/p", "a", "b"), new = sources("/p", "a", "c"), moves = true },
			{ old = sources("/p", "a", "b"), new = sources("/p", "a"), moves = true },
			{ old = sources("/p", "a"), new = sources("/p", "a", "b"), moves = true },
			{ old = sources("/p", "a"), new = { section_sources = { { path = "/p", sections = { "a" } },
				{ path = "/r", sections = { "b" } } } }, moves = true },
			{ old = nil, new = sources("/p", "a"), moves = true },
			{ old = sources("/p", "a"), new = nil, moves = true },
			{ old = { path = "/one" }, new = { path = "/two" }, moves = true },
			{ old = { path = "/one" }, new = { path = "/one" }, moves = false },
		}
		for index, case in ipairs(cases) do
			local plan = plan_of(generation({}, { cat = case.old }), generation({}, { cat = case.new }),
				{ cat = true }, { cat = "/own" })
			helpers.assert_eq(#plan.reroute, case.moves and 1 or 0, "case " .. index)
			helpers.assert_eq({ #plan.load, #plan.remove }, { 0, 0 })
			if case.moves then
				helpers.assert_eq(plan.reroute[1].name, "cat")
				helpers.assert_eq(plan.reroute[1].path, case.new and case.new.path or "/own")
				helpers.assert_eq(plan.reroute[1].section_sources, case.new and case.new.section_sources)
			end
		end
	end)

	helpers.it("loads a category that is not registered and drops one with no file left", function()
		local routes = { z = { path = "/z" }, a = { path = "/a" } }
		local plan = plan_of(generation({}, routes), generation({}, routes))
		helpers.assert_eq(plan.load, { { name = "a", path = "/a" }, { name = "z", path = "/z" } })
		local gone = plan_of(generation({}, routes), generation(), { z = true })
		helpers.assert_eq(gone.remove, { "z" })
		helpers.assert_eq(gone.load, {})
		helpers.assert_eq(gone.reroute, {})
	end)

	helpers.it("leaves alone sections bound into a category this driver does not carry", function()
		local routes = { z = { section_sources = { { path = "/z", sections = { "s" } } } } }
		local plan = plan_of(generation(), generation({}, routes))
		helpers.assert_eq(plan, { remove = {}, reroute = {}, load = {} })
	end)
end)

local function world()
	local w = { calls = {}, groups = {}, sections = {}, enabled = {}, refuse = {}, forgotten = {}, commits = {},
		hotfiles = {}, paths = {}, same = false, apply = true, transaction = true }
	local keymap = {
		load_toml = function(name, path, sources)
			w.calls[#w.calls + 1] = { "load", name, path, sources }
			if w.refuse[name] == "throw" then error("broken " .. name) end
			return not w.refuse[name]
		end,
		reroute_toml = function(name, path, sources)
			w.calls[#w.calls + 1] = { "reroute", name, path, sources }
			return not w.refuse[name]
		end,
		unregister_group = function(name)
			w.calls[#w.calls + 1] = { "unregister", name }
			return not w.refuse[name]
		end,
		registry_transaction = function(label, fn)
			w.label = label
			local result = fn()
			return result and w.transaction
		end,
		list_groups = function()
			local copy = {}
			for key, value in pairs(w.groups) do copy[key] = value end
			return copy
		end,
		get_sections = function(name) return w.sections[name] end,
		is_section_enabled = function(name, section) return w.enabled[name .. "." .. section] end,
		apply_hotstring_preferences = function(posture)
			w.posture = posture
			return w.apply
		end,
	}
	local packs = packs_port({
		committed = function() return w.old end,
		rescan = function() return w.new end,
		same = function() return w.same end,
		commit = function(gen)
			w.commits[#w.commits + 1] = gen
			return w.old
		end,
	})
	w.deps = {
		keymap = keymap, hotfiles = w.hotfiles, hotfile_paths = w.paths, packs = packs,
		bundled_source = function(category) return "/own/" .. category, false end,
		is_personal_group = function(name) return name == "personal" end,
		config = { forget_categories = function(list)
			local copy = {}
			for index, name in ipairs(list) do copy[index] = name end
			w.forgotten[#w.forgotten + 1] = copy
		end },
	}
	return w
end

local function booted()
	local w = world()
	w.old = generation({ pack("a", "old"), pack("b", "keep") }, { rolls = { path = "/a/rolls" } })
	local moved = pack("b", "keep")
	moved.toml_files[1].path = "/b2/keep"
	w.new = generation({ moved, pack("c", "bad", "new") }, {})
	w.groups = { personal = true, ["ext:a:old"] = true, ["ext:b:keep"] = false, rolls = true }
	w.sections = { ["ext:a:old"] = { { name = "s" } }, rolls = { { name = "on" }, { name = "off" }, "junk",
		{ name = 3 } } }
	w.enabled = { ["ext:a:old.s"] = true, ["rolls.on"] = true, ["rolls.off"] = 1 }
	for _, name in ipairs({ "personal", "ext:a:old", "ext:b:keep", "rolls" }) do w.hotfiles[#w.hotfiles + 1] = name end
	w.paths["ext:a:old"], w.paths["ext:b:keep"], w.paths.rolls = "/a/old", "/b/keep", "/a/rolls"
	Live._reset()
	helpers.assert_eq(Live.init(w.deps), true)
	return w
end

local function verbs(calls)
	local out = {}
	for index, call in ipairs(calls) do out[index] = call[1] .. " " .. call[2] end
	return out
end

helpers.describe("live extensions: applying a generation", function()
	helpers.it("unloads, moves then loads, keeps the posture and tells the menu", function()
		local w = booted()
		local seen
		helpers.assert_eq(Live.apply(function(change) seen = change end), true)
		helpers.assert_eq(verbs(w.calls), { "unregister ext:a:old", "reroute ext:b:keep", "reroute rolls",
			"load ext:c:bad", "load ext:c:new" })
		helpers.assert_eq(w.calls[3], { "reroute", "rolls", "/own/rolls" })
		helpers.assert_eq(w.label, "extension generation")
		helpers.assert_eq(w.posture.hotstrings, { personal = true, ["ext:b:keep"] = false, rolls = true })
		helpers.assert_eq(w.posture.section_states, { personal = {}, ["ext:b:keep"] = {},
			rolls = { on = true, off = false } })
		helpers.assert_true(w.commits[1] == w.new)
		helpers.assert_eq(#w.commits, 1)
		local touched = { "ext:a:old", "ext:b:keep", "rolls", "ext:c:bad", "ext:c:new" }
		helpers.assert_eq(w.forgotten, { touched })
		helpers.assert_eq(w.hotfiles, { "personal", "ext:b:keep", "ext:c:bad", "ext:c:new", "rolls" })
		helpers.assert_eq(w.paths, { ["ext:b:keep"] = "/b2/keep", rolls = "/own/rolls", ["ext:c:bad"] = "/c/bad",
			["ext:c:new"] = "/c/new" })
		helpers.assert_true(seen.packs == w.new.packs)
		helpers.assert_eq(seen.removed, { "ext:a:old" })
		helpers.assert_eq(seen.loaded, { "ext:c:bad", "ext:c:new" })
	end)

	helpers.it("leaves out a refused or throwing file, in the lists and the catalogue", function()
		for _, mode in ipairs({ true, "throw" }) do
			local w = booted()
			w.refuse["ext:c:bad"] = mode
			local seen
			helpers.assert_eq(Live.apply(function(change) seen = change end), true)
			helpers.assert_eq(seen.loaded, { "ext:c:new" })
			helpers.assert_eq(w.hotfiles, { "personal", "ext:b:keep", "ext:c:new", "rolls" })
			helpers.assert_nil(w.paths["ext:c:bad"])
			local files = w.new.packs[2].toml_files
			helpers.assert_eq({ files[1].stem, files[2] }, { "new", nil })
			helpers.assert_eq(#w.new.packs[1].toml_files, 1)
		end
	end)

	helpers.it("appends a newly bound category at the end and new packs after the last pack", function()
		local w = booted()
		w.old = generation()
		w.new = generation({ pack("z", "f") }, { sfb = { path = "/z/sfb" } })
		w.groups = { rolls = true }
		for index = #w.hotfiles, 1, -1 do w.hotfiles[index] = nil end
		w.hotfiles[1] = "rolls"
		helpers.assert_eq(Live.apply(), true)
		helpers.assert_eq(w.hotfiles, { "ext:z:f", "rolls", "sfb" })
		helpers.assert_eq(w.paths.sfb, "/z/sfb")
	end)

	helpers.it("restores the previous packs when any step is refused", function()
		local refusals = {
			function(w) w.refuse["ext:a:old"] = true end,
			function(w) w.refuse["ext:b:keep"] = true end,
			function(w) w.apply = false end,
			function(w) w.apply = "yes" end,
			function(w) w.transaction = false end,
			function(w) w.transaction = "yes" end,
		}
		for index, refuse in ipairs(refusals) do
			local w = booted()
			refuse(w)
			local observed = false
			helpers.assert_eq(Live.apply(function() observed = true end), false, "case " .. index)
			helpers.assert_eq(observed, false)
			helpers.assert_true(w.commits[2] == w.old)
			helpers.assert_eq(#w.forgotten, 2)
			helpers.assert_eq(w.forgotten[2], w.forgotten[1])
			helpers.assert_eq(w.hotfiles, { "personal", "ext:a:old", "ext:b:keep", "rolls" })
			helpers.assert_eq(w.paths.rolls, "/a/rolls")
		end
	end)
end)

helpers.describe("live extensions: applying a generation, part 2", function()
	helpers.it("stops at the first refused unload or move", function()
		local w = booted()
		w.refuse["ext:a:old"] = true
		Live.apply()
		helpers.assert_eq(verbs(w.calls), { "unregister ext:a:old" })
		w = booted()
		w.refuse["ext:b:keep"] = true
		Live.apply()
		helpers.assert_eq(verbs(w.calls), { "unregister ext:a:old", "reroute ext:b:keep" })
	end)

	helpers.it("touches nothing when the disk holds the committed packs", function()
		local w = booted()
		w.same = true
		helpers.assert_eq(Live.apply(), true)
		helpers.assert_eq({ #w.calls, #w.commits, #w.forgotten }, { 0, 0, 0 })
	end)

	helpers.it("refuses to run before its initialization", function()
		Live._reset()
		helpers.assert_eq(Live.apply(), false)
	end)
end)

helpers.describe("live extensions: initialization", function()
	local function refused(mutate, fragment)
		Live._reset()
		local w = world()
		mutate(w.deps)
		local ok, err = pcall(Live.init, w.deps)
		helpers.assert_eq(ok, false, fragment)
		helpers.assert_contains(tostring(err), fragment)
		helpers.assert_eq(Live.apply(), false, "a refused initialization binds nothing")
	end

	helpers.it("names what is missing", function()
		refused(function(d) d.keymap = nil end, "needs the keymap")
		for _, name in ipairs(METHODS) do
			refused(function(d) d.keymap[name] = nil end, "the keymap lacks " .. name)
		end
		refused(function(d) d.hotfiles = nil end, "hotstring lists")
		refused(function(d) d.hotfile_paths = "x" end, "hotstring lists")
		refused(function(d) d.bundled_source = nil end, "resolvers")
		refused(function(d) d.is_personal_group = {} end, "resolvers")
		refused(function(d) d.config = nil end, "metadata owner")
		refused(function(d) d.config = {} end, "metadata owner")
		refused(function(d) d.packs = nil end, "extension catalogue")
		Live._reset()
		helpers.assert_eq(pcall(Live.init, nil), false)
	end)
end)

helpers.describe("live extensions: a wrong initialization", function()
	helpers.it("blames the line that initialized without a keymap", function()
		package.loaded["hotstrings.engine.catalogue.extension_live"] = nil
		local fresh = require("hotstrings.engine.catalogue.extension_live")
		local line
		local ok, failure = pcall(function()
			line = debug.getinfo(1, "l").currentline + 1
			fresh.init({})
		end)
		package.loaded["hotstrings.engine.catalogue.extension_live"] = Live
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "test_extension_live_plan.lua:" .. line .. ": extension_live.init needs the keymap")
	end)
end)
