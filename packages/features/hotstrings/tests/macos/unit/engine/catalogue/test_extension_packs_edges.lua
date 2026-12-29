--- tests/unit/hotstrings/engine/catalogue/test_extension_packs_edges.lua

--- ==============================================================================
--- MODULE: Extension Pack Discovery, Edges
--- DESCRIPTION:
--- What a listing answers or refuses, how a generation routes bound files, which
--- copy of a category wins, what registration keeps and what the log says.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.extension_packs"

local function with_packs(world, callback)
	helpers.with_fresh_modules({ NAME, "core.logger.engine.logger", "core.fs.engine.dir",
		"core.fs.adapters.file_system", "core.text.engine.toml.reader", "core.fs.engine.paths" }, function()
		local log = { error = {}, warn = {}, success = {}, info = {}, start = {}, debug = {}, sources = {} }
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(source, message, ...)
				log.sources[source] = true
				if log[level] then log[level][#log[level] + 1] = string.format(message, ...) end
			end
		end })
		package.loaded["core.fs.engine.dir"] = { try_entries = function(path)
			if world.unlisted == path then return {}, false end
			return world.dirs[path] or {}, true
		end }
		package.loaded["core.fs.adapters.file_system"] = {
			classify_no_follow = function(path)
				local found = (world.lstat or {})[path]
				if found then return found[1], found[2] end
				return nil, "absent"
			end,
			read_with_status = function(path)
				local found = (world.files or {})[path]
				if found then return found[1], found[2] end
				return nil, "absent"
			end,
		}
		package.loaded["core.text.engine.toml.reader"] = { parse = function(path)
			local data = (world.toml or {})[path]
			if data == "throw" then error("unreadable") end
			if data == "uncommitted" then return { sections = { s = {} } }, false end
			return data, true
		end }
		local saved = hs.fs.attributes
		hs.fs.attributes = function(path)
			if (world.throws or {})[path] then error("stat failed") end
			return (world.attrs or {})[path]
		end
		local ok, detail = pcall(callback, require(NAME), log)
		hs.fs.attributes = saved
		if not ok then error(detail, 0) end
	end)
end

local DIR, FILE = { mode = "directory" }, { mode = "file" }

--- A disk with one pack "p" under /r, holding two hotstring files.
local function disk()
	return {
		dirs = { ["/r/"] = { "p", "stray.txt", ".", ".." }, ["/r/p/hotstrings"] = { "b.toml", "a.toml", "sub" } },
		attrs = { ["/r/"] = DIR, ["/r/p"] = DIR, ["/r/stray.txt"] = FILE, ["/r/p/hotstrings"] = DIR,
			["/r/p/hotstrings/a.toml"] = FILE, ["/r/p/hotstrings/b.toml"] = FILE, ["/r/p/hotstrings/sub"] = DIR,
			["/r/."] = DIR, ["/r/.."] = DIR },
		files = { ["/r/p/manifest.toml"] = { '[extension]\nname = "Pack"\n', "ok" } },
	}
end

helpers.describe("extension listing", function()
	helpers.it("keeps directories as packs and files as hotstrings, sorted, joined with one slash", function()
		with_packs(disk(), function(Packs)
			local found = Packs.scan({ "/r/" })
			helpers.assert_eq(#found, 1)
			helpers.assert_eq({ found[1].id, found[1].name, found[1].dir }, { "p", "Pack", "/r/p" })
			helpers.assert_eq({ found[1].toml_files[1].path, found[1].toml_files[2].path, found[1].toml_files[3] },
				{ "/r/p/hotstrings/a.toml", "/r/p/hotstrings/b.toml" })
		end)
	end)

	helpers.it("takes a pack without a manifest under its folder name", function()
		local world = disk()
		world.files = {}
		with_packs(world, function(Packs)
			helpers.assert_eq(Packs.scan({ "/r/" })[1].name, "p")
		end)
	end)

	local refusals = {
		{ "the root cannot be inspected", function(w) w.throws = { ["/r/"] = true } end },
		{ "a child cannot be inspected", function(w) w.throws = { ["/r/p"] = true } end },
		{ "a child is unknown to both lookups", function(w)
			w.attrs["/r/p"], w.lstat = nil, { ["/r/p"] = { nil, "unavailable" } }
		end },
		{ "a child that is no link cannot be followed", function(w)
			w.attrs["/r/p"], w.lstat = nil, { ["/r/p"] = { { mode = "directory" }, "ok" } }
		end },
		{ "the manifest read fails", function(w) w.files["/r/p/manifest.toml"] = { nil, "error" } end },
		{ "the manifest answers no text", function(w) w.files["/r/p/manifest.toml"] = { 7, "ok" } end },
		{ "the listing does not commit", function(w) w.unlisted = "/r/p/hotstrings" end },
		{ "an absent folder cannot be proven so", function(w)
			w.attrs["/r/p/hotstrings"], w.lstat = nil, { ["/r/p/hotstrings"] = { nil, "unavailable" } }
		end },
	}
	for _, case in ipairs(refusals) do
		helpers.it("refuses the scan when " .. case[1], function()
			local world = disk()
			case[2](world)
			with_packs(world, function(Packs)
				helpers.assert_eq(pcall(Packs.scan, { "/r/" }), false)
			end)
		end)
	end

	helpers.it("skips a child that vanished between listing and inspection", function()
		local world = disk()
		world.attrs["/r/p/hotstrings/a.toml"] = nil
		with_packs(world, function(Packs, log)
			helpers.assert_eq(#Packs.scan({ "/r/" })[1].toml_files, 1)
			helpers.assert_eq(#log.error, 0)
		end)
	end)

	helpers.it("reports a dangling link and keeps the other packs", function()
		local world = disk()
		world.dirs["/r/"][#world.dirs["/r/"] + 1] = "gone"
		world.lstat = { ["/r/gone"] = { { mode = "link" }, "ok" } }
		with_packs(world, function(Packs, log)
			helpers.assert_eq(#Packs.scan({ "/r/" }), 1)
			helpers.assert_eq(#log.error, 1)
			helpers.assert_contains(log.error[1], "/r/gone")
		end)
	end)

	helpers.it("lists nothing under an absent root", function()
		with_packs(disk(), function(Packs)
			helpers.assert_eq(Packs.scan({ "/nowhere" }), {})
		end)
	end)
end)

--- Scanner collaborators over in-memory packs: id -> { manifest, stems }.
local function memory(packs)
	local io_fns = {}
	io_fns.list_dirs = function(root)
		local out = {}
		for _, p in ipairs(packs) do if p.root == root then out[#out + 1] = root .. "/" .. p.id end end
		return out
	end
	io_fns.list_files = function(dir)
		local out = {}
		for _, p in ipairs(packs) do
			if dir == p.root .. "/" .. p.id .. "/hotstrings" then
				for _, stem in ipairs(p.stems) do out[#out + 1] = dir .. "/" .. stem .. ".toml" end
			end
		end
		return out
	end
	io_fns.read_file = function(path)
		for _, p in ipairs(packs) do
			if path == p.root .. "/" .. p.id .. "/manifest.toml" then return p.manifest end
		end
	end
	return io_fns
end

local function binding(stem, category, sections)
	local text = string.format('[extension.hotstring_bindings.%s]\ncategory = "%s"\n'
		.. 'feature_section = "hotstrings.%s"\nsource = "common"\n', stem, category, category)
	if sections then text = text .. 'sections = ["' .. table.concat(sections, '", "') .. '"]\n' end
	return text
end

local BOUND = {
	{ root = "/r", id = "whole", stems = { "rolls", "extra" }, manifest = binding("rolls", "rolls") },
	{ root = "/r", id = "parts", stems = { "magic" }, manifest = binding("magic", "magickey", { "one", "two" }) },
	{ root = "/r", id = "other", stems = { "more" }, manifest = binding("more", "magickey", { "three" }) },
}

helpers.describe("extension generation", function()
	helpers.it("routes whole and section bindings, and counts what it found", function()
		with_packs({ dirs = {} }, function(Packs, log)
			Packs.discover({ "/r" }, memory(BOUND))
			local routes = Packs.routes()
			helpers.assert_eq(routes.rolls, { path = "/r/whole/hotstrings/rolls.toml" })
			helpers.assert_eq(routes.magickey, { section_sources = {
				{ path = "/r/parts/hotstrings/magic.toml", sections = { "one", "two" } },
				{ path = "/r/other/hotstrings/more.toml", sections = { "three" } },
			} })
			helpers.assert_eq(log.success, { "Discovered 3 extension(s): 1 hotstring pack(s), 3 bound geometry file(s)." })
			helpers.assert_eq(log.warn, {})
			helpers.assert_eq(Packs.source("magickey", "two"), "/r/parts/hotstrings/magic.toml")
			helpers.assert_eq(Packs.source("rolls"), "/r/whole/hotstrings/rolls.toml")
			helpers.assert_nil(Packs.source("sfb"))
			helpers.assert_eq(Packs.unbundled_routes({ rolls = true }),
				{ { category = "magickey", section_sources = routes.magickey.section_sources } })
			local all = Packs.unbundled_routes({})
			helpers.assert_eq({ all[1].category, all[2].category, all[2].path },
				{ "magickey", "rolls", "/r/whole/hotstrings/rolls.toml" })
		end)
	end)

	helpers.it("names each thing it left out and where from", function()
		local packs = {
			{ root = "/r", id = "bad", stems = { "x" }, manifest = "[extension" },
			{ root = "/r", id = "odd", stems = { "x.old", "fine" } },
		}
		with_packs({ dirs = {} }, function(Packs, log)
			local found = Packs.discover({ "/r", { pack = "" } }, memory(packs))
			helpers.assert_eq(#found, 1)
			helpers.assert_eq(#log.error, 3)
			helpers.assert_contains(log.error[1], "pack 'bad' (/r/bad) is left out of this boot")
			helpers.assert_contains(log.error[2], "file '/r/odd/hotstrings/x.old.toml' of pack 'odd'")
			helpers.assert_contains(log.error[3], "root '")
			helpers.assert_eq(log.success, {})
			helpers.assert_eq(log.warn,
				{ "Discovered 1 extension(s): 1 hotstring pack(s), 0 bound geometry file(s); 3 left out." })
		end)
	end)

	helpers.it("commits an empty catalogue, and says why, when no root can be resolved", function()
		with_packs({ dirs = {} }, function(Packs, log)
			package.loaded["core.fs.engine.paths"] = { shared_root = function() return nil end }
			helpers.assert_eq(Packs.discover(nil, memory(BOUND)), {})
			helpers.assert_eq(Packs.routes(), {})
			helpers.assert_eq(#log.error, 1)
			helpers.assert_contains(log.error[1], "Extension roots is left out of this boot")
		end)
	end)

	helpers.it("names a rescanned generation in what it leaves out", function()
		with_packs({ dirs = {} }, function(Packs, log)
			Packs.discover({ "/r" }, memory(BOUND))
			Packs.rescan({ "/r" }, memory({ { root = "/r", id = "bad", stems = {}, manifest = "[extension" } }))
			helpers.assert_contains(log.error[1], "is left out of this generation")
			helpers.assert_eq(#Packs.catalogue(), 3, "a rescan commits nothing")
		end)
	end)
end)

helpers.describe("extension generation, part 2", function()
	helpers.it("refuses every reader before discovery, and a generation without packs or routes", function()
		with_packs({ dirs = {} }, function(Packs)
			for _, read in ipairs({ Packs.rescan, Packs.committed, Packs.catalogue, Packs.routes }) do
				helpers.assert_eq(pcall(read), false)
			end
			helpers.assert_eq(pcall(Packs.commit, { packs = {}, routes = {} }), false)
			Packs.discover({ "/r" }, memory(BOUND))
			for _, bad in ipairs({ false, { packs = {} }, { routes = {} } }) do
				local ok, err = pcall(Packs.commit, bad)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "needs its packs and routes")
			end
			helpers.assert_eq(#Packs.catalogue(), 3)
			local previous = Packs.commit({ packs = {}, routes = { a = {} } })
			helpers.assert_eq(#previous.packs, 3)
			helpers.assert_eq(Packs.committed(), { packs = {}, routes = { a = {} } })
			Packs._reset()
			helpers.assert_eq(pcall(Packs.catalogue), false)
		end)
	end)

	helpers.it("tells generations apart by folder, hotstring file and bound file", function()
		with_packs({ dirs = {} }, function(Packs)
			local function gen(dir, toml, bound, id)
				return { packs = { { id = id or "p", dir = dir, toml_files = { { path = toml } },
					bound_files = { { path = bound } } } } }
			end
			local base = gen("/d", "/t", "/b")
			helpers.assert_eq(Packs.same(base, gen("/d", "/t", "/b")), true)
			helpers.assert_eq(Packs.same(base, gen("/e", "/t", "/b")), false)
			helpers.assert_eq(Packs.same(base, gen("/d", "/u", "/b")), false)
			helpers.assert_eq(Packs.same(base, gen("/d", "/t", "/c")), false)
			helpers.assert_eq(Packs.same(base, gen("/d", "/t", "/b", "q")), false)
			helpers.assert_eq(Packs.same({ packs = { { id = "p", dir = "/d", toml_files = { { path = "/x" } } } } },
				{ packs = { { id = "p", dir = "/d", bound_files = { { path = "/x" } } } } }), false)
		end)
	end)
end)

helpers.describe("extension routes over the user's copy", function()
	local routes = { whole = { path = "/ext/whole" }, parts = { section_sources = {
		{ path = "/ext/a", sections = { "s", "t" } }, { path = "/ext/b", sections = { "u" } } } } }

	helpers.it("uses the bound file over the bundled one, never over the user's copy", function()
		with_packs({ dirs = {} }, function(Packs, log)
			local gen = { routes = routes }
			local function route(category, path, user) return { Packs.route_in(gen, category, path, user) } end
			helpers.assert_eq(route("none", "/own", false), { "/own" })
			helpers.assert_eq(route("whole", "/own", false), { "/ext/whole" })
			helpers.assert_eq(route("whole", "/own", nil), { "/ext/whole" })
			helpers.assert_eq(route("whole", nil, true), { "/ext/whole" })
			helpers.assert_eq(route("parts", "/own", false), { "/own", routes.parts.section_sources })
			helpers.assert_eq(#log.info, 0)
			helpers.assert_eq(route("whole", "/own", true), { "/own" })
			helpers.assert_eq(#log.info, 1)
			helpers.assert_contains(log.info[1], "whole")
		end)
	end)

	helpers.it("leaves to the extensions only the sections the user's copy does not declare", function()
		local world = { dirs = {}, toml = { ["/u1"] = { sections = { s = {} } }, ["/u2"] = { sections = { s = {},
			t = {}, u = {} } }, ["/u3"] = "throw", ["/u4"] = "uncommitted", ["/u5"] = {} } }
		with_packs(world, function(Packs, log)
			local function left(path) return select(2, Packs.route_in({ routes = routes }, "parts", path, true)) end
			helpers.assert_eq(left("/u1"), { { path = "/ext/a", sections = { "t" } },
				{ path = "/ext/b", sections = { "u" } } })
			helpers.assert_nil(left("/u2"))
			for _, path in ipairs({ "/u3", "/u4", "/u5", "/missing" }) do
				helpers.assert_eq(left(path), routes.parts.section_sources, path)
			end
			helpers.assert_eq(#log.info, 0)
		end)
	end)

	helpers.it("answers the committed routes by the same rule", function()
		with_packs({ dirs = {} }, function(Packs)
			Packs.discover({ "/r" }, memory(BOUND))
			helpers.assert_eq(Packs.route("rolls", "/own", false), "/r/whole/hotstrings/rolls.toml")
			helpers.assert_eq(Packs.route("rolls", "/own", true), "/own")
		end)
	end)
end)

helpers.describe("extension registration", function()
	helpers.it("registers every file under its namespaced key and drops the refused ones", function()
		with_packs({ dirs = {} }, function(Packs, log)
			local pack = { id = "p", toml_files = { { stem = "a", path = "/a" }, { stem = "b", path = "/b" },
				{ stem = "c", path = "/c" }, { stem = "d", path = "/d" } } }
			local asked = {}
			local loaded = Packs.load({ pack }, { load_toml = function(name, path)
				asked[#asked + 1] = name .. " " .. path
				if name == "ext:p:b" then return false end
				if name == "ext:p:c" then error("syntax") end
				return true
			end })
			helpers.assert_eq(#asked, 4)
			helpers.assert_eq(loaded, { { name = "ext:p:a", path = "/a", extension = "p" },
				{ name = "ext:p:d", path = "/d", extension = "p" } })
			helpers.assert_eq({ pack.toml_files[1].stem, pack.toml_files[2].stem, pack.toml_files[3] }, { "a", "d" })
			helpers.assert_eq(#log.error, 2)
			helpers.assert_contains(log.error[1], "/b")
			helpers.assert_contains(log.error[2], "syntax")
		end)
	end)
end)

helpers.describe("extension discovery, what it says", function()
	local function refusal(call, ...)
		local ok, failure = pcall(call, ...)
		helpers.assert_eq(ok, false)
		return failure
	end

	helpers.it("names an inspection that did not commit, for a root and for a child", function()
		local root = disk()
		root.throws = { ["/r/"] = true }
		with_packs(root, function(Packs)
			helpers.assert_eq(refusal(Packs.scan, { "/r/" }), "Extension directory inspection did not commit")
		end)
		local child = disk()
		child.attrs["/r/p"] = nil
		child.lstat = { ["/r/p"] = { nil, "error" } }
		with_packs(child, function(Packs)
			helpers.assert_eq(refusal(Packs.scan, { "/r/" }), "Extension child inspection did not commit")
		end)
	end)

	helpers.it("announces each discovery and refuses an early reader with its reason", function()
		with_packs({ dirs = {} }, function(Packs, log)
			helpers.assert_eq(refusal(Packs.catalogue), "Extension packs were read before discovery")
			Packs.discover({ "/r" }, memory(BOUND))
			helpers.assert_eq(log.start, { "Discovering extension packs…" })
		end)
	end)
end)

helpers.describe("extension discovery, each refusal by its reason", function()
	local function refusal(call, ...)
		local ok, failure = pcall(call, ...)
		helpers.assert_eq(ok, false)
		return failure
	end

	local cases = {
		{ "a root no lookup can prove absent", "Extension directory inspection did not commit", function(w)
			w.attrs["/r/"], w.lstat = nil, { ["/r/"] = { nil, "unavailable" } }
		end },
		{ "a root that is a file", "An extension root is not a directory", function(w) w.attrs["/r/"] = FILE end },
		{ "a root whose listing does not commit", "Extension directory enumeration did not commit", function(w)
			w.unlisted = "/r/"
		end },
		{ "a child whose inspection raises", "Extension child inspection did not commit", function(w)
			w.throws = { ["/r/p"] = true }
		end },
		{ "a manifest read that fails", "Extension manifest read did not commit", function(w)
			w.files["/r/p/manifest.toml"] = { nil, "error" }
		end },
		{ "a manifest read that answers no text", "Extension manifest read did not commit", function(w)
			w.files["/r/p/manifest.toml"] = { 7, "ok" }
		end },
	}
	for _, case in ipairs(cases) do
		helpers.it("raises the exact reason for " .. case[1], function()
			local world = disk()
			case[3](world)
			with_packs(world, function(Packs)
				helpers.assert_eq(refusal(Packs.scan, { "/r/" }), case[2])
			end)
		end)
	end

	helpers.it("orders the packs of one root by folder, whatever the listing order", function()
		local world = disk()
		world.dirs["/r/"] = { "q", "p" }
		world.attrs["/r/q"] = DIR
		with_packs(world, function(Packs)
			local found = Packs.scan({ "/r/" })
			helpers.assert_eq({ found[1].id, found[2].id, found[3] }, { "p", "q" })
		end)
	end)

	helpers.it("names an unresolvable shared directory without a position", function()
		with_packs({ dirs = {} }, function(Packs)
			package.loaded["core.fs.engine.paths"] = { shared_root = function() return nil end }
			helpers.assert_eq(refusal(Packs.roots), "The shared extension directory cannot be resolved")
		end)
	end)

	helpers.it("refuses every early or repeated step with its own reason", function()
		with_packs({ dirs = {} }, function(Packs)
			helpers.assert_eq(refusal(Packs.rescan), "Extension packs were rescanned before discovery")
			helpers.assert_eq(refusal(Packs.committed), "Extension packs were read before discovery")
			helpers.assert_eq(refusal(Packs.commit, { packs = {}, routes = {} }),
				"Extension packs were committed before discovery")
			helpers.assert_eq(refusal(Packs.routes), "Extension routes were read before discovery")
			Packs.discover({ "/r" }, memory(BOUND))
			helpers.assert_eq(refusal(Packs.discover, { "/r" }, memory(BOUND)),
				"Extension packs were already discovered for this boot")
			-- Level 2 blames the caller of commit, here pcall itself, which has no position.
			helpers.assert_eq(refusal(Packs.commit, false), "An extension generation needs its packs and routes")
		end)
	end)

	helpers.it("warns, and does not report success, when exactly one pack is left out", function()
		local packs = { { root = "/r", id = "bad", stems = {}, manifest = "[extension" },
			{ root = "/r", id = "good", stems = { "x" } } }
		with_packs({ dirs = {} }, function(Packs, log)
			helpers.assert_eq(#Packs.discover({ "/r" }, memory(packs)), 1)
			helpers.assert_eq(log.success, {})
			helpers.assert_eq(log.warn,
				{ "Discovered 1 extension(s): 1 hotstring pack(s), 0 bound geometry file(s); 1 left out." })
		end)
	end)

	helpers.it("logs every line under its own module and counts what it registered", function()
		with_packs({ dirs = {} }, function(Packs, log)
			Packs.discover({ "/r" }, memory(BOUND))
			Packs.load({ { id = "p", toml_files = { { stem = "a", path = "/a" }, { stem = "b", path = "/b" } } } },
				{ load_toml = function() return true end })
			helpers.assert_eq(log.debug, { "Registered 2 extension hotstring pack(s)." })
			helpers.assert_eq(log.sources, { extension_packs = true })
		end)
	end)
end)

helpers.describe("extension generation signature", function()
	local function pack(id, dir, toml, bound)
		local record = { id = id, dir = dir, toml_files = {}, bound_files = {} }
		for _, path in ipairs(toml or {}) do record.toml_files[#record.toml_files + 1] = { path = path } end
		for _, path in ipairs(bound or {}) do record.bound_files[#record.bound_files + 1] = { path = path } end
		return record
	end
	local function same(left, right, Packs) return Packs.same({ packs = left }, { packs = right }) end

	helpers.it("keeps the id apart from the folder", function()
		with_packs({ dirs = {} }, function(Packs)
			helpers.assert_eq(same({ pack("ab", "c") }, { pack("a", "bc") }, Packs), false)
		end)
	end)

	helpers.it("tells two packs apart when only their single hotstring file differs", function()
		with_packs({ dirs = {} }, function(Packs)
			helpers.assert_eq(same({ pack("p", "/d", { "/x" }) }, { pack("p", "/d", { "/y" }) }, Packs), false)
			helpers.assert_eq(same({ pack("p", "/d", { "/x" }) }, { pack("p", "/d", { "/x" }) }, Packs), true)
		end)
	end)

	helpers.it("tells two files apart from one file whose name holds a line break", function()
		with_packs({ dirs = {} }, function(Packs)
			helpers.assert_eq(same({ pack("p", "/d", { "/u", "/v" }) }, { pack("p", "/d", { "/u\n/v" }) }, Packs), false)
			helpers.assert_eq(same({ pack("p", "/d", nil, { "/u", "/v" }) }, { pack("p", "/d", nil, { "/u\n/v" }) },
				Packs), false)
		end)
	end)

	helpers.it("keeps one pack's entry apart from the next pack's", function()
		with_packs({ dirs = {} }, function(Packs)
			helpers.assert_eq(same({ pack("p", "/a"), pack("tq", "/b") }, { pack("p", "/at"), pack("q", "/b") }, Packs),
				false)
		end)
	end)
end)
