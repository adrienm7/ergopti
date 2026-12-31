--- tests/unit/layouts/engine/test_probe_leftovers_contract.lua

--- ==============================================================================
--- MODULE: Probe Leftovers Contract Tests
--- DESCRIPTION:
--- Pins the edges of the start-up cleanup: the exact names it owns, every way a
--- file port can refuse and what the caller is then told, that the answer comes
--- once, and the production ports it runs over.
---
--- FEATURES & RATIONALE:
--- 1. Each refusal is checked with what was already removed: the caller must
---    know what is gone when the cleanup stops half way.
--- 2. The ports answer from one table of paths, so a case states only what is
---    unusual about its folder.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "layouts.engine.probe_leftovers"
local FOLDER, MARKER = "/u/Keyboard Layouts", "/u/cache/keep.plist"

--- Builds the ports over a world the case fills.
--- world.kinds: path → kind; world.errors: path → kind error; world.lists: path →
--- names; world.list_errors: path → error; world.stuck: path → removal error.
--- @param world table
--- @return table deps
local function ports(world)
	return {
		layouts_dir = FOLDER,
		marker_path = MARKER,
		list_dir = function(path)
			if world.lists[path] then return world.lists[path], true, nil end
			return {}, false, world.list_errors[path]
		end,
		kind = function(path)
			if world.errors[path] then return nil, world.errors[path] end
			return world.kinds[path], nil
		end,
		remove = function(path)
			if world.stuck[path] then return false, world.stuck[path] end
			world.removed[#world.removed + 1] = path
			return true, nil
		end,
		disable_prefix = function(prefix, label, on_done)
			world.edits[#world.edits + 1] = { prefix, label }
			return world.edit(on_done)
		end,
	}
end

--- Builds a world holding one leftover file, whose list edit succeeds.
--- @return table world
local function new_world()
	return {
		kinds = { [FOLDER] = "directory", [FOLDER .. "/EPProbe1.keylayout"] = "file" },
		errors = {}, lists = { [FOLDER] = { "EPProbe1.keylayout" } }, list_errors = {}, stuck = {},
		removed = {}, edits = {}, levels = {}, callbacks = {},
		edit = function(on_done)
			on_done(true, "OK", nil)
			return true
		end,
	}
end

--- Loads the module with a logger that keeps the level of each line.
--- @param world table
--- @return table Leftovers
local function load(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "start", "info", "success", "error" }) do
		logger[level] = function(component, message, ...)
			helpers.assert_eq(component, "keymap.probe_leftovers", "the line names its component")
			world.levels[#world.levels + 1] = level
			world.last_line = string.format(message, ...)
			if level == "info" then world.announced = world.last_line end
		end
	end
	logger.callback = function(_, label, call, ...)
		world.callbacks[#world.callbacks + 1] = label
		return xpcall(call, debug.traceback, ...)
	end
	package.loaded["core.logger.engine.logger"] = logger
	return helpers.load_with_stubs(MODULE)
end

--- Runs the cleanup over a world.
--- @param world table
--- @return table answers Every { ok, removed names, err } the caller received.
local function clean(world)
	local Leftovers, answers = load(world), {}
	Leftovers.init(ports(world))
	Leftovers.run(function(ok, removed, err)
		answers[#answers + 1] = { ok = ok, removed = table.concat(removed, ","), err = err }
	end)
	return answers
end

--- Registers a case that restores every module and global it loaded.
--- @param name string
--- @param body function fn(world)
local function case(name, body)
	helpers.it(name, function()
		helpers.with_stub_scope({ MODULE, "core.logger.engine.logger" }, function() body(new_world()) end)
	end)
end

--- Expects one refusal, and an error as the run's last line.
--- @param world table
--- @param removed string Names the caller is told are gone.
--- @param err string|nil
local function stops(world, removed, err)
	helpers.assert_eq(clean(world), { { ok = false, removed = removed, err = err } })
	helpers.assert_eq(world.levels[1], "start")
	helpers.assert_eq(world.levels[#world.levels], "error", "a stopped run closes with an error")
end

local function register_names()
	case("owns only the layouts and bundles whose name starts with the probe's", function(world)
		local Leftovers = load(world)
		for name, owned in pairs({
			["EPProbe1.keylayout"] = true, ["EPProbe50466a.bundle"] = true, ["EPProbe.keylayout"] = true,
			["EPProbe1.txt"] = false, ["EPProbe1.keylayout.bak"] = false, ["EPProbe1.bundle2"] = false,
			["EPProbekeylayout"] = false, ["EPProbe1bundle"] = false,
			["My EPProbe1.keylayout"] = false, ["epprobe1.bundle"] = false, ["Bépo.keylayout"] = false,
		}) do
			helpers.assert_eq(Leftovers.is_leftover(name), owned, name)
		end
		helpers.assert_eq(Leftovers.is_leftover(nil), false)
		helpers.assert_eq(Leftovers.is_leftover(5), false)
	end)
end

local function register_ownership()
	--- Expects a refusal naming its cause at the line that made the call.
	local function refuses(fragment, call)
		local message = tostring(helpers.assert_throws(call))
		helpers.assert_contains(message, "probe_leftovers" .. fragment)
		helpers.assert_contains(message, "test_probe_leftovers_contract.lua")
	end

	case("refuses each incomplete port and stays uninitialized", function(world)
		local Leftovers = load(world)
		for field, kind in pairs({ layouts_dir = "a non-empty string", marker_path = "a non-empty string",
			list_dir = "a function", kind = "a function", remove = "a function", disable_prefix = "a function" }) do
			for _, bad in ipairs({ "", 5 }) do
				local deps = ports(world)
				deps[field] = bad
				refuses(".init: " .. field .. " must be " .. kind, function() Leftovers.init(deps) end)
			end
			refuses(".run called before init()", function() Leftovers.run() end)
		end
	end)

	case("takes its ports once, until the test seam releases them", function(world)
		local Leftovers = load(world)
		Leftovers.init(ports(world))
		refuses(".init called twice", function() Leftovers.init(ports(world)) end)
		Leftovers._reset()
		refuses(".run called before init()", function() Leftovers.run() end)
	end)

	case("cleans without a callback to answer", function(world)
		local Leftovers = load(world)
		Leftovers.init(ports(world))
		Leftovers.run()
		helpers.assert_eq(world.removed, { FOLDER .. "/EPProbe1.keylayout" })
		helpers.assert_eq(world.levels, { "start", "info", "success" })
		helpers.assert_eq(#world.callbacks, 0, "no callback is reported as failed")
	end)
end

local function register_reading()
	case("tells an unreadable folder from an absent one", function(world)
		world.lists[FOLDER], world.list_errors[FOLDER] = nil, "Permission denied"
		stops(world, "", "Permission denied")
		world.kinds[FOLDER], world.errors[FOLDER], world.levels = nil, "Input/output error", {}
		stops(world, "", "Permission denied")
		world.errors[FOLDER], world.levels = nil, {}
		helpers.assert_eq(clean(world), { { ok = true, removed = "" } })
		helpers.assert_eq(world.levels, { "start", "success" })
		helpers.assert_contains(world.last_line, "no keyboard layouts folder")
		helpers.assert_eq({ #world.removed, #world.edits }, { 0, 0 })
	end)

	case("clears the marker of a probe whose folder is gone", function(world)
		world.lists[FOLDER], world.kinds[FOLDER], world.kinds[MARKER] = nil, nil, "file"
		helpers.assert_eq(clean(world), { { ok = true, removed = "" } })
		helpers.assert_eq(world.removed, { MARKER })
		helpers.assert_contains(world.announced, "no layout")
		helpers.assert_eq(#world.edits, 1)
	end)

	case("removes nothing while the marker cannot be read", function(world)
		world.errors[MARKER] = "Input/output error"
		stops(world, "", "Input/output error")
		helpers.assert_eq({ #world.removed, #world.edits }, { 0, 0 })
	end)

	case("counts the entries it listed when none is a leftover", function(world)
		world.lists[FOLDER] = { "Bépo.keylayout", "Ergopti.bundle" }
		helpers.assert_eq(clean(world), { { ok = true, removed = "" } })
		helpers.assert_eq(world.levels, { "start", "success" })
		helpers.assert_contains(world.last_line, "2")
	end)
end

local function register_removal()
	local BUNDLE = FOLDER .. "/EPProbe2.bundle"

	--- Adds a leftover bundle after the leftover file.
	local function add_bundle(world, names)
		world.lists[FOLDER] = { "EPProbe1.keylayout", "EPProbe2.bundle" }
		world.kinds[BUNDLE], world.lists[BUNDLE] = "directory", names
		for _, name in ipairs(names or {}) do world.kinds[BUNDLE .. "/" .. name] = "file" end
	end

	case("empties a bundle before removing it, without its dot entries", function(world)
		add_bundle(world, { ".", "..", "a", ".hidden" })
		helpers.assert_eq(clean(world), { { ok = true, removed = "EPProbe1.keylayout,EPProbe2.bundle" } })
		helpers.assert_eq(world.removed,
			{ FOLDER .. "/EPProbe1.keylayout", BUNDLE .. "/a", BUNDLE .. "/.hidden", BUNDLE })
		helpers.assert_eq(world.edits, { { "EPProbe", "EPProbe*" } })
	end)

	case("never lists the target of a link", function(world)
		add_bundle(world, { "outside" })
		world.kinds[BUNDLE] = "link"
		clean(world)
		helpers.assert_eq(world.removed, { FOLDER .. "/EPProbe1.keylayout", BUNDLE })
	end)

	case("stops at the first path it cannot remove and tells what is gone", function(world)
		for _, refusal in ipairs({
			{ function() world.stuck[BUNDLE .. "/a"] = "Operation not permitted" end, "Operation not permitted" },
			{ function() world.errors[BUNDLE .. "/a"] = "Input/output error" end, "Input/output error" },
			{ function() world.kinds[BUNDLE .. "/a"] = nil end, "vanished" },
			{ function() world.lists[BUNDLE] = nil end, "unlistable" },
			{ function() world.lists[BUNDLE], world.list_errors[BUNDLE] = nil, "Permission denied" end, "Permission denied" },
		}) do
			world = new_world()
			add_bundle(world, { "a", "b" })
			refusal[1]()
			stops(world, "EPProbe1.keylayout", refusal[2])
			helpers.assert_eq(world.removed, { FOLDER .. "/EPProbe1.keylayout" }, "nothing after " .. refusal[2])
			helpers.assert_eq(#world.edits, 0)
		end
	end)

	case("leaves the enabled list alone while the marker stays", function(world)
		world.kinds[MARKER], world.stuck[MARKER] = "file", "Operation not permitted"
		stops(world, "EPProbe1.keylayout", "Operation not permitted")
		helpers.assert_eq(#world.edits, 0)
	end)
end

local function register_list_edit()
	case("answers once when the edit fails, and when it does not start", function(world)
		world.edit = function(on_done)
			on_done(false, nil, "process_failed")
			return true
		end
		stops(world, "EPProbe1.keylayout", "process_failed")
		helpers.assert_contains(world.announced, "EPProbe1.keylayout")
		world = new_world()
		world.edit = function() return false end
		stops(world, "EPProbe1.keylayout", "not_started")
		world = new_world()
		world.edit = function(on_done)
			on_done(false, nil, "busy")
			return false
		end
		stops(world, "EPProbe1.keylayout", "busy")
	end)

	case("waits for the edit before it answers", function(world)
		local settle
		world.edit = function(on_done)
			settle = on_done
			return true
		end
		local answers = clean(world)
		helpers.assert_eq(#answers, 0)
		settle(true, "OK", nil)
		helpers.assert_eq(answers, { { ok = true, removed = "EPProbe1.keylayout" } })
		helpers.assert_eq(world.levels, { "start", "info", "success" })
	end)
end

--- Loads the production ports over stand-ins of the adapters they name.
--- @param answers table path → { attributes, status, detail }.
--- @param calls table Receives each forwarded edit.
--- @return table deps
local function production(answers, calls)
	package.loaded["core.fs.engine.dir"] = { try_entries_quiet = "list" }
	package.loaded["core.fs.adapters.file_system"] = {
		remove_exact = "remove",
		classify_no_follow = function(path) return answers[path][1], answers[path][2], answers[path][3] end,
	}
	package.loaded["layouts.engine.input_sources"] = { disable_keylayout_prefix_async = function(...)
		calls[#calls + 1] = { ... }
		return "accepted"
	end }
	-- No tail call: a refusal must name this line.
	local deps = require(MODULE).production_deps()
	return deps
end

local function register_production()
	local OWNED = { MODULE, "core.fs.engine.dir", "core.fs.adapters.file_system", "layouts.engine.input_sources" }

	helpers.it("works in the user's own layouts and cache folders, over the driver's adapters", function()
		helpers.with_stub_scope(OWNED, function()
			local home, calls = os.getenv("HOME"), {}
			local deps = production({
				gone = { nil, "absent", "No such file" }, denied = { nil, "error", "Permission denied" },
				link = { { mode = "link" }, "ok" }, folder = { { mode = "directory" }, "ok" }, file = { { mode = "file" }, "ok" },
			}, calls)
			helpers.assert_eq(deps.layouts_dir, home .. "/Library/Keyboard Layouts")
			helpers.assert_eq(deps.marker_path,
				home .. "/" .. require("core.fs._generated.app_dirs").macos.cache_relative .. "/tis-probe/keep.plist")
			helpers.assert_eq({ deps.list_dir, deps.remove }, { "list", "remove" })
			helpers.assert_eq({ deps.kind("gone") }, {}, "an absent path is no error")
			helpers.assert_eq({ deps.kind("denied") }, { nil, "Permission denied" })
			helpers.assert_eq({ deps.kind("link"), deps.kind("folder"), deps.kind("file") }, { "link", "directory", "file" })
			helpers.assert_eq(deps.disable_prefix("EPProbe", "EPProbe*", "done"), "accepted")
			helpers.assert_eq(calls, { { "EPProbe", "EPProbe*", "done" } })
		end)
	end)

	helpers.it("refuses to guess a home folder", function()
		helpers.with_stub_scope(OWNED, function()
			local real = os.getenv
			local message
			for _, home in ipairs({ "", false }) do
				-- luacheck: ignore 122
				os.getenv = function(name)
					if name == "HOME" then return home or nil end
					return real(name)
				end
				local ok, err = pcall(production, {}, {})
				os.getenv = real
				helpers.assert_eq(ok, false)
				message = tostring(err)
				helpers.assert_contains(message, "HOME is not set")
				helpers.assert_contains(message, "test_probe_leftovers_contract.lua")
			end
		end)
	end)
end

helpers.describe("probe leftovers: names", register_names)
helpers.describe("probe leftovers: ownership", register_ownership)
helpers.describe("probe leftovers: reading the folder", register_reading)
helpers.describe("probe leftovers: removal", register_removal)
helpers.describe("probe leftovers: enabled-list edit", register_list_edit)
helpers.describe("probe leftovers: production ports", register_production)
