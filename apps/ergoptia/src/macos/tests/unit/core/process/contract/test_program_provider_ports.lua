--- tests/unit/core/process/contract/test_program_provider_ports.lua

--- ==============================================================================
--- MODULE: Program Provider Ports
--- DESCRIPTION:
--- The native answers the shared provider policy decides from: the identity of a
--- path, the interpreter found for a command, the scripts folder and the catalogue,
--- each at its exact bound and at each point where the file changes meanwhile.
---
--- WHY:
--- A shortcut runs the program these answers admit. An identity that misses one
--- field runs a script somebody replaced after the user chose it.
--- ==============================================================================

local helpers = require("tests.helpers")

local ADAPTER = "core.process.adapters.program_providers"
local SHARED, CONFIG = "apps.engine.program_providers", "settings.engine.paths"
local PATHS, DIRECTORY = "core.fs.engine.paths", "core.fs.engine.dir"
local MODE = "rwxr-xr--"
local SAFE = 9007199254740991

local function boom() error("boom", 0) end

--- The attributes of a node, with the fields a case changes.
local function node(changes)
	local attributes = { mode = "file", permissions = MODE, dev = 1, ino = 2, uid = 3, gid = 4, size = 5,
		modification = 6.5, change = 7 }
	for name, value in pairs(changes or {}) do attributes[name] = value ~= "none" and value or nil end
	return attributes
end

--- Runs a body over the real adapter: f.nodes are the entries by path, f.real the
--- resolved paths, f.on_lstat runs before the nth lstat of a path.
local function with_ports(body)
	helpers.with_stub_scope({ ADAPTER, SHARED, CONFIG, PATHS, DIRECTORY }, function()
		local f = { nodes = { ["/cat"] = node() }, real = {}, listed = {}, seen = {}, path = "/bin", config = "/conf", raw = "{}",
			closes = 0 }
		package.loaded[SHARED] = { MAX_SAFE_INTEGER = SAFE, MAX_PATH_DIRECTORIES = 2, MAX_PATH_BYTES = 20, MAX_SCAN = 7,
			MAX_CATALOGUE_BYTES = 5, new = function(kind, raw, ports) f.kind, f.given, f.ports = kind, raw, ports; return "owner" end }
		package.loaded[CONFIG] = { get_config_dir = function() return f.config end }
		package.loaded[PATHS] = { shared = function(name) f.asked = name; return (f.shared or function() return "/cat" end)() end }
		package.loaded[DIRECTORY] = { collect_private = function(directory, limit)
			f.scanned = { directory, limit }
			return f.listed[directory]
		end }
		_G.hs = { fs = {
			attributes = function(path) return f.nodes[path] end,
			symlinkAttributes = function(path)
				f.seen[path] = (f.seen[path] or 0) + 1
				if f.on_lstat then f.on_lstat(path, f.seen[path]) end
				local found = f.nodes[path]
				if type(found) == "function" then return found() end
				return found
			end,
			pathToAbsolute = function(path)
				local real = f.real[path]
				if type(real) == "function" then return real() end
				return real or path
			end,
		} }
		local open, getenv = io.open, os.getenv
		io.open = function(path, mode)
			f.opened = { path, mode }
			if f.open then return f.open() end
			return { read = function(_, size) f.size = size; return f.read and f.read() or f.raw end,
				close = function() f.closes = f.closes + 1; if f.close then return f.close() end; return true end }
		end
		os.getenv = function(name) if name == "PATH" then return f.path end; return getenv(name) end
		local ok, err = xpcall(body, debug.traceback, require(ADAPTER), f)
		io.open, os.getenv = open, getenv
		if not ok then error(err, 0) end
	end)
end

--- The token of the default node under a path.
local function token_of(path, fields)
	return table.concat({ tostring(#path), path, "file", MODE, table.unpack(fields or { "1", "2", "3", "4", "5", "6.5", "7" }) }, "\n")
end

helpers.describe("program providers: the catalogue", function()
	helpers.it("is handed over whole with the native ports", function()
		with_ports(function(adapter, f)
			helpers.assert_eq(adapter.create(), "owner")
			helpers.assert_eq({ f.kind, f.given, f.asked, f.opened, f.size, f.closes },
				{ "hs", "{}", "shortcuts/data/actions/program_providers.json", { "/cat", "rb" }, 6, 1 })
			helpers.assert_true(rawequal(f.ports.list, package.loaded[DIRECTORY].collect_private))
			f.raw = "12345"
			helpers.assert_eq(adapter.create(), "owner")
		end)
	end)

	helpers.it("is refused when it is not a small regular file that can be read", function()
		for _, change in ipairs({
			function(f) f.shared = boom end, function(f) f.shared, f.nodes.cat = function() return "cat" end, node() end,
			function(f) f.shared = function() end end, function(f) f.nodes["/cat"] = nil end,
			function(f) f.nodes["/cat"] = node({ mode = "directory" }) end, function(f) f.raw = "123456" end,
			function(f) f.read = function() return false end; f.raw = nil end, function(f) f.read = boom end,
			function(f) f.open = boom end, function(f) f.open = function() end end,
		}) do
			with_ports(function(adapter, f)
				change(f)
				helpers.assert_eq({ adapter.create() }, { nil, "invalid_catalogue" })
				f.shared, f.read, f.open, f.raw, f.nodes["/cat"] = nil, nil, nil, "{}", node()
				helpers.assert_eq(adapter.create(), "owner")
			end)
		end
	end)

	helpers.it("needs each native port", function()
		for _, name in ipairs({ "symlinkAttributes", "attributes", "pathToAbsolute" }) do
			with_ports(function(adapter)
				_G.hs.fs[name] = nil
				helpers.assert_eq({ adapter.create() }, { nil, "ports_unavailable" })
			end)
		end
		with_ports(function(adapter)
			package.loaded[DIRECTORY].collect_private = nil
			helpers.assert_eq({ adapter.create() }, { nil, "ports_unavailable" })
			_G.hs.fs = nil
			helpers.assert_eq({ adapter.create() }, { nil, "ports_unavailable" })
		end)
		with_ports(function()
			_G.hs, package.loaded[ADAPTER] = nil, nil
			helpers.assert_eq({ require(ADAPTER).create() }, { nil, "ports_unavailable" })
		end)
	end)

	helpers.it("owes a handle that refused to close, and answers nothing until it closed", function()
		with_ports(function(adapter, f)
			adapter.create()
			local ports = f.ports
			f.close = function() return false end
			helpers.assert_eq({ adapter.create() }, { nil, "invalid_catalogue" })
			for _, close in ipairs({ f.close, boom }) do
				f.close = close
				helpers.assert_eq({ adapter.create() }, { nil, "reader_refused" })
				helpers.assert_eq({ ports.identity("/cat") }, { nil, "identity_refused" })
				helpers.assert_eq({ ports.interpreter({}) }, { nil, "interpreter_refused" })
				helpers.assert_eq(ports.retire(), false)
			end
			local nested
			f.close = function() nested = ports.retire(); return true end
			helpers.assert_eq({ ports.retire(), nested, f.closes }, { true, false, 1 + 1 + 8 + 1 })
			helpers.assert_eq({ ports.retire(), f.closes }, { true, 11 })
		end)
	end)

	helpers.it("refuses to retire a handle while it is read", function()
		with_ports(function(adapter, f)
			adapter.create()
			local nested
			f.read = function() nested = f.ports.retire(); return "{}" end
			helpers.assert_eq({ adapter.create(), nested }, { "owner", false })
		end)
	end)
end)

helpers.describe("program providers: the identity of a path", function()
	helpers.it("holds every field, whole numbers without a fraction", function()
		with_ports(function(adapter, f)
			adapter.create()
			f.nodes["/a"] = node()
			helpers.assert_eq(f.ports.identity("/a"), { kind = "file", token = token_of("/a"), readable = true, executable = true })
			f.nodes["/a"] = node({ dev = 0, ino = 2.0, size = SAFE + 0.0, modification = 0.1, change = 0.0, permissions = MODE })
			helpers.assert_eq(f.ports.identity("/a").token,
				token_of("/a", { "0", "2", "3", "4", "9007199254740991", "0.10000000000000001", "0" }))
			f.nodes["/a"] = node({ permissions = "-w-------" })
			local bare = f.ports.identity("/a")
			helpers.assert_eq({ bare.readable, bare.executable }, { false, false })
			f.nodes["/a"] = node({ mode = "directory" })
			local folder = f.ports.identity("/a")
			helpers.assert_eq({ folder.kind, folder.readable, folder.executable }, { "directory", false, false })
			f.nodes["/a"] = node({ mode = "link" })
			helpers.assert_eq(f.ports.identity("/a"), { kind = "other", token = "other", readable = false, executable = false })
		end)
	end)

	helpers.it("is refused for a path or a field out of bounds", function()
		with_ports(function(adapter, f)
			adapter.create()
			local longest = "/" .. string.rep("p", 19)
			f.nodes[longest] = node()
			helpers.assert_eq(f.ports.identity(longest).kind, "file")
			for _, path in ipairs({ false, 5, "a", "", longest .. "p", "/a\0", "\0/a" }) do
				f.nodes[path] = node()
				helpers.assert_eq({ f.ports.identity(path) }, { nil, "identity_refused" }, tostring(path))
			end
			for _, change in ipairs({
				{ permissions = "none" }, { permissions = 5 }, { permissions = "rwxr-xr-xx" }, { permissions = "rwx" }, { dev = "none" },
				{ ino = "2" }, { uid = -1 }, { gid = 1.5 }, { size = SAFE * 4.0 }, { size = 0 / 0 }, { modification = "none" },
				{ change = -0.5 }, { modification = math.huge },
			}) do
				f.nodes["/a"] = node(change)
				helpers.assert_eq({ f.ports.identity("/a") }, { nil, "identity_refused" })
			end
		end)
	end)
end)

helpers.describe("program providers: an entry that moves or is missing", function()
	helpers.it("is refused when the file changes under any of its reads", function()
		local function other() return node({ ino = 9 }) end
		for label, change in pairs({
			["another target"] = function(f) _G.hs.fs.attributes = other end,
			["a target without a type"] = function() _G.hs.fs.attributes = function() return node({ mode = "none" }) end end,
			["no target"] = function() _G.hs.fs.attributes = function() end end,
			["another file after the reads"] = function(f) f.on_lstat = function(path, nth) if path == "/a" and nth == 2 then f.nodes[path] = other() end end end,
			["another route after the reads"] = function(f)
				f.nodes["/b"] = f.nodes["/a"]
				f.on_lstat = function(path, nth) if path == "/a" and nth == 2 then f.real[path] = "/b" end end
			end,
			["no route"] = function(f) f.real["/a"] = function() end end, ["a raised route"] = function(f) f.real["/a"] = boom end,
			["a relative route"] = function(f) f.real["/a"] = "a" end,
		}) do
			with_ports(function(adapter, f)
				f.nodes["/a"] = node()
				adapter.create()
				change(f)
				helpers.assert_eq({ f.ports.identity("/a") }, { nil, "identity_refused" }, label)
			end)
		end
	end)

	helpers.it("is missing only when its whole folder was listed without it", function()
		with_ports(function(adapter, f)
			adapter.create()
			for _, case in ipairs({
				{ "/d/a", { names = { "b" } }, "missing", "/d" }, { "/a", { names = {} }, "missing", "/" },
				{ "/d/a", { names = { "b", "a" } }, "identity_refused", "/d" }, { "/d/a", { names = { "b" }, truncated = true }, "identity_refused", "/d" },
				{ "/d/a", nil, "identity_refused", "/d" },
			}) do
				f.listed = { [case[4]] = case[2] }
				helpers.assert_eq({ f.ports.identity(case[1]) }, { nil, case[3] })
				helpers.assert_eq(f.scanned, { case[4], 7 })
			end
			f.scanned = nil
			helpers.assert_eq({ f.ports.identity("/d/") }, { nil, "identity_refused" })
			helpers.assert_eq(f.scanned, nil)
		end)
	end)

	helpers.it("takes a raised or failed read for no entry", function()
		with_ports(function(adapter, f)
			adapter.create()
			f.listed["/"] = { names = {} }
			for _, read in ipairs({ boom, function() error(node(), 0) end, function() return node(), "failed" end, function() return "text" end }) do
				f.nodes["/a"] = read
				helpers.assert_eq({ f.ports.identity("/a") }, { nil, "missing" })
			end
		end)
	end)
end)

helpers.describe("program providers: an interpreter", function()
	helpers.it("is the first eligible file of the search path, by command then by folder", function()
		with_ports(function(adapter, f)
			adapter.create()
			f.path = "rel:/x//:/y"
			f.nodes["/x/two"], f.nodes["/y/one"], f.nodes["/x/one"] = node(), node(), node({ permissions = "rw-------" })
			helpers.assert_eq(f.ports.interpreter({ "one", "two" }), { executable = "/y/one", token = token_of("/y/one") })
			f.nodes["/x/one"] = node()
			helpers.assert_eq(f.ports.interpreter({ "one" }).executable, "/x/one")
			helpers.assert_eq({ f.ports.interpreter({ "none" }) }, { nil, "unavailable" })
		end)
	end)

	helpers.it("is never the system stand-in for Python, nor a file that changed meanwhile", function()
		with_ports(function(adapter, f)
			adapter.create()
			f.path = "/usr/bin"
			f.nodes["/usr/bin/python3"], f.nodes["/usr/bin/perl"] = node(), node()
			helpers.assert_eq({ f.ports.interpreter({ "python3" }) }, { nil, "unavailable" })
			helpers.assert_eq(f.ports.interpreter({ "perl" }).executable, "/usr/bin/perl")
			f.real["/usr/bin/perl"] = "/opt/perl"
			f.nodes["/opt/perl"] = node()
			local found = f.ports.interpreter({ "perl" })
			helpers.assert_eq(found, { executable = "/opt/perl", token = token_of("/opt/perl") })
			f.seen = {}
			f.on_lstat = function(path, nth) if path == "/usr/bin/perl" and nth == 2 then f.nodes[path] = node({ ino = 9 }) end end
			helpers.assert_eq({ f.ports.interpreter({ "perl" }) }, { nil, "unavailable" })
			f.nodes["/usr/bin/perl"], f.seen = node(), {}
			f.on_lstat = function(path, nth) if path == "/usr/bin/perl" and nth == 2 then f.real[path] = "/opt/other" end end
			helpers.assert_eq({ f.ports.interpreter({ "perl" }) }, { nil, "unavailable" })
		end)
	end)

	helpers.it("is not one whose entry or target cannot be read", function()
		with_ports(function(adapter, f)
			adapter.create()
			f.real["/bin/perl"] = "/opt/perl"
			f.nodes["/opt/perl"] = node()
			helpers.assert_eq({ f.ports.interpreter({ "perl" }) }, { nil, "unavailable" })
			f.nodes["/bin/perl"], f.nodes["/opt/perl"] = node(), node({ ino = "none" })
			helpers.assert_eq({ f.ports.interpreter({ "perl" }) }, { nil, "unavailable" })
			f.real["/bin/perl"] = function() end
			helpers.assert_eq({ f.ports.interpreter({ "perl" }) }, { nil, "unavailable" })
		end)
	end)

	helpers.it("is not searched in a path out of bounds", function()
		with_ports(function(adapter, f)
			adapter.create()
			for _, case in ipairs({ { nil, "interpreter_refused" }, { "/a:/b:/c", "interpreter_refused" }, { "/a:/b\0", "interpreter_refused" },
				{ "\0/a", "interpreter_refused" }, { string.rep("a", 21), "interpreter_refused" }, { string.rep("a", 20), "unavailable" }, { "/a:/b", "unavailable" } }) do
				f.path = case[1]
				helpers.assert_eq({ f.ports.interpreter({ "x" }) }, { nil, case[2] })
			end
		end)
	end)
end)

helpers.describe("program providers: the scripts folder", function()
	helpers.it("lies in the configuration folder, when that one is known", function()
		with_ports(function(adapter, f)
			adapter.create()
			helpers.assert_eq(f.ports.route(), "/conf/scripts")
			f.config = "/conf//"
			helpers.assert_eq({ f.ports.route() }, { "/conf/scripts" })
			f.config = nil
			helpers.assert_eq(f.ports.route(), nil)
			f.config = "conf"
			helpers.assert_eq(f.ports.route(), nil)
		end)
	end)
end)

return true
