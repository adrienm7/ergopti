--- tests/unit/core/process/test_program_provider_ports.lua

--- ==============================================================================
--- MODULE: What the Program Picker Learns From the File System
--- DESCRIPTION:
--- Each port program_providers.lua gives the shared discovery, over a scripted
--- file system: what identifies a file, what a folder lists, which interpreter
--- PATH answers, and every reading that proves nothing.
--- test_program_providers.lua runs the whole discovery over real files.
--- ==============================================================================

local h = require("tests.helpers")
local Json = require("core.text.engine.json")

local ADAPTER, SHARED = "core.process.adapters.program_providers", "apps.engine.program_providers"
local PATHS, CONFIG = "core.fs.engine.paths", "settings.engine.paths"
local LARGEST = 9007199254740991
local REFUSED = { nil, "identity_refused" }

--- One entry of the scripted file system.
local function entry(changes)
	local one = { type = "file", dev = 1, ino = 2, mode = 33261, uid = 3, gid = 4, size = 5, mtime = { sec = 6, nsec = 7 }, ctime = { sec = -8, nsec = 9 } }
	for name, value in pairs(changes or {}) do one[name] = value ~= "none" and value or nil end
	return one
end

--- A file system: world.files = { [path] = entry }, world.links = { [path] = target }.
local function world_of()
	local world = { files = { ["/a"] = entry() }, links = {}, on = {}, denied = {}, closes = 0, calls = {} }
	local native = {}
	local function port(name, answer)
		native[name] = function(...)
			world.calls[#world.calls + 1] = name
			if world.on[name] then
				local results = { n = 0 }
				local function keep(...) results = { n = select("#", ...), ... } end
				keep(world.on[name](...))
				if results.n > 0 then return unpack(results, 1, 3) end
			end
			return answer(...)
		end
	end
	local function resolved(path) return world.links[path] or path end
	port("fs_lstat", function(path)
		if world.links[path] then return entry({ type = "link", ino = 99 }) end
		if not world.files[path] then return nil, "ENOENT: none", "ENOENT" end
		return world.files[path]
	end)
	port("fs_stat", function(path) return world.files[resolved(path)] end)
	port("fs_realpath", function(path) return world.files[resolved(path)] and resolved(path) or nil end)
	port("fs_access", function(path, permission)
		if world.denied[permission] then return unpack(world.denied[permission], 1, 3) end
		return true
	end)
	port("fs_opendir", function(path, callback, count)
		h.assert_eq({ callback, count }, { nil, 1 })
		return path == "/dir" and { left = { unpack(world.names or {}) } } or nil
	end)
	port("fs_readdir", function(directory)
		local name = table.remove(directory.left, 1)
		return name and { { name = name, type = "file" } } or nil
	end)
	port("fs_closedir", function() world.closes = world.closes + 1; return true end)
	port("fs_open", function(path, flags, mode) world.opened = { path, flags, mode }; return 40 end)
	port("fs_fstat", function() return { type = "file" } end)
	port("fs_read", function(fd, count, offset) world.read = { fd, count, offset }; return world.catalogue or "{}" end)
	port("fs_close", function(fd) h.assert_eq(fd, 40); world.closes = world.closes + 1; return true end)
	world.native = native
	return world
end

--- Runs a case over the ports the adapter gives the shared discovery.
--- @param body function Receives (create, world): create(options) answers the ports, or nil and the reason.
local function with_ports(body)
	local world = world_of()
	local restore = h.keep_loaded({ SHARED, PATHS, CONFIG })
	package.loaded[SHARED] = { MAX_SAFE_INTEGER = LARGEST, MAX_CATALOGUE_BYTES = 8, MAX_PATH_BYTES = 30, MAX_PATH_DIRECTORIES = 2,
		new = function(platform, raw, ports) world.platform, world.raw = platform, raw; return ports end }
	package.loaded[PATHS] = { shared = function(relative) if world.on.shared then return world.on.shared() end; return "/shared/" .. relative end }
	package.loaded[CONFIG] = { get_config_dir = function() return world.config end }
	local ok, err = pcall(function()
		local adapter = h.fresh_module(ADAPTER)
		body(function(options)
			local merged = { native = world.native, catalogue = "raw" }
			for name, value in pairs(options or {}) do merged[name] = value ~= "none" and value or nil end
			return adapter.new(merged)
		end, world, adapter)
	end)
	restore()
	if not ok then error(err, 0) end
end

h.describe("program provider identity", function()
	h.it("(provider-ports) names a file by what it is and where", function()
		with_ports(function(create)
			h.assert_eq(create().identity("/a"), { kind = "file", readable = true, executable = true,
				token = Json.encode(Json.array({ "file", "/a", 1, 2, 33261, 3, 4, 5, 6, 7, -8, 9 })) })
		end)
	end)

	h.it("(provider-ports) follows no link and asks nothing of a folder", function()
		with_ports(function(create, world)
			world.links["/l"] = "/a"
			world.files["/dir"] = entry({ type = "directory" })
			world.denied = { r = { nil, "EIO", "EIO" }, x = { nil, "EIO", "EIO" } }
			local ports = create()
			local link = ports.identity("/l")
			h.assert_eq(link.kind, "other")
			h.assert_contains(link.token, "link")
			h.assert_contains(link.token, Json.encode("/l"))
			local folder = ports.identity("/dir")
			h.assert_eq({ folder.kind, folder.readable, folder.executable }, { "directory" })
			world.on.fs_lstat = function() return entry({ type = "socket", ino = -1 }) end
			h.assert_eq({ ports.identity("/s") }, REFUSED)
		end)
	end)

	h.it("(provider-ports) tells what the user may do with it, or refuses to guess", function()
		for permission, field in pairs({ r = "readable", x = "executable" }) do
			for _, case in ipairs({ { { false }, false }, { { nil, "no", "EACCES" }, false }, { { nil, "no", "EPERM" }, false }, { { nil, "io", "EIO" } }, { { 1 } }, { { nil } } }) do
				with_ports(function(create, world)
					world.denied[permission] = case[1]
					local value, reason = create().identity("/a")
					if case[2] == nil then h.assert_eq({ value, reason }, REFUSED) else h.assert_eq(value[field], case[2]) end
				end)
			end
			with_ports(function(create, world)
				world.on.fs_access = function(_, asked) if asked == permission then error("gone") end end
				h.assert_eq({ create().identity("/a") }, REFUSED)
			end)
		end
	end)

	h.it("(provider-ports) says that a file is missing, and nothing of one it cannot read", function()
		with_ports(function(create, world)
			local ports = create()
			h.assert_eq({ ports.identity("/none") }, { nil, "missing" })
			world.on.fs_lstat = function() return nil, "denied", "EACCES" end
			h.assert_eq({ ports.identity("/a") }, REFUSED)
		end)
	end)
end)

h.describe("program provider identity it can trust", function()
	h.it("(provider-ports) refuses a file that changes while it looks", function()
		local other = entry({ ino = 3 })
		for name, hook in pairs({
			target = { "fs_stat", function() return other end }, lost = { "fs_stat", function() return nil end },
			moved = { "fs_realpath", function(count) if count == 2 then return "/b" end end }, unresolved = { "fs_realpath", function() return nil end },
			replaced = { "fs_lstat", function(count) if count == 2 then return other end end }, gone = { "fs_lstat", function(count) if count == 2 then return nil end end },
		}) do
			with_ports(function(create, world)
				local count = 0
				world.on[hook[1]] = function() count = count + 1; return hook[2](count) end
				h.assert_eq({ create().identity("/a") }, REFUSED, name)
			end)
		end
	end)

	h.it("(provider-ports) trusts only metadata it can hold exactly", function()
		local function identity(changes)
			local token
			with_ports(function(create, world)
				world.files["/a"] = entry(changes)
				token = create().identity("/a")
			end)
			return token ~= nil
		end
		for _, field in ipairs({ "dev", "ino", "mode", "uid", "gid", "size" }) do
			for index, case in ipairs({ { 0, true }, { LARGEST, true }, { LARGEST + 1, false }, { -1, false }, { 1.5, false }, { 0 / 0, false }, { math.huge, false }, { "1", false }, { "none", false } }) do
				h.assert_eq(identity({ [field] = case[1] }), case[2], field .. " " .. index)
			end
		end
		for _, field in ipairs({ "mtime", "ctime" }) do
			for index, case in ipairs({ { { sec = -LARGEST, nsec = 0 }, true }, { { sec = 0, nsec = 999999999 }, true }, { { sec = 0, nsec = 1000000000 }, false }, { { sec = 0, nsec = -1 }, false },
				{ { sec = 0.5, nsec = 0 }, false }, { { nsec = 0 }, false }, { { sec = 0 }, false }, { 7, false }, { "none", false } }) do
				h.assert_eq(identity({ [field] = case[1] }), case[2], field .. " " .. index)
			end
		end
		h.assert_eq(identity({ type = 7 }), false)
	end)
end)

h.describe("program provider folder", function()
	h.it("(provider-ports) lists its names up to the limit", function()
		with_ports(function(create, world)
			local ports = create()
			world.names = { "a", "b" }
			h.assert_eq(ports.list("/dir", 2), { names = { "a", "b" }, truncated = false })
			h.assert_eq(ports.list("/dir", 1), { names = { "a" }, truncated = true })
			h.assert_eq(world.closes, 2)
			world.names = nil
			h.assert_eq(ports.list("/dir", 1), { names = {}, truncated = false })
		end)
	end)

	h.it("(provider-ports) answers nothing of a folder it could not read whole", function()
		for name, case in pairs({
			absent = { "/none" }, error = { "/dir", function() return nil, "EIO" end }, both = { "/dir", function() return { { name = "a" } }, "EIO" end },
			raise = { "/dir", function() error("gone") end }, unnamed = { "/dir", function() return { {} } end }, malformed = { "/dir", function() return 7 end },
		}) do
			with_ports(function(create, world)
				world.names, world.on.fs_readdir = { "a" }, case[2]
				h.assert_eq({ create().list(case[1], 9) }, { nil, "discovery_refused" }, name)
				h.assert_eq(world.closes, name == "absent" and 0 or 1, name)
			end)
		end
	end)

	h.it("(provider-ports) keeps a folder that did not close, and opens no other before it", function()
		for _, refuse in ipairs({ function() return false end, function() error("busy") end, function() return nil end }) do
			with_ports(function(create, world)
				local ports = create()
				world.names, world.on.fs_closedir = { "a" }, refuse
				h.assert_eq({ ports.list("/dir", 9) }, { nil, "directory_close_refused" })
				world.calls = {}
				h.assert_eq({ ports.list("/dir", 9) }, { nil, "directory_close_refused" })
				h.assert_eq({ ports.retire(), world.calls }, { false, { "fs_closedir", "fs_closedir" } })
				world.on.fs_closedir = nil
				h.assert_eq({ ports.retire(), ports.retire(), world.closes }, { true, true, 1 })
				h.assert_eq(ports.list("/dir", 9).names, { "a" })
			end)
		end
	end)
end)

h.describe("program provider interpreter", function()
	--- Asks for an interpreter over one PATH.
	local function find(path, prepare, commands)
		local results
		with_ports(function(create, world)
			world.files = { ["/x/sh"] = entry(), ["/y/sh"] = entry({ ino = 8 }), ["/y/bash"] = entry({ ino = 9 }) }
			if prepare then prepare(world) end
			local ports = create({ path = function() return path end })
			results = { ports.interpreter(commands or { "sh", "bash" }) }
			if results[1] then results = { results[1].executable, results[1].token == ports.identity(results[1].executable).token } end
		end)
		return results
	end

	h.it("(provider-ports) is the first command of the first folder that has it", function()
		h.assert_eq(find("/x:/y"), { "/x/sh", true })
		h.assert_eq(find("/y//"), { "/y/sh", true })
		h.assert_eq(find("/y", nil, { "bash", "sh" }), { "/y/bash", true })
		h.assert_eq(find("rel:/y"), { "/y/sh", true }, "a relative folder is no place to search")
		h.assert_eq(find(":/y:"), { "/y/sh", true })
		h.assert_eq(find("/x:/y", function(world) world.files["/x/sh"], world.links["/x/sh"] = nil, "/y/bash" end), { "/y/bash", true }, "the file a link names")
		h.assert_eq(find("/z"), { nil, "unavailable" })
		h.assert_eq(find(""), { nil, "unavailable" })
	end)

	h.it("(provider-ports) is a program the user may run, unchanged while it looks", function()
		for name, prepare in pairs({
			denied = function(world) world.denied.x = { false } end, folder = function(world) world.files["/x/sh"] = entry({ type = "directory" }) end,
			unreadable = function(world) world.files["/x/sh"] = entry({ ino = -1 }) end,
			linked = function(world) world.links["/x/sh"] = "/y/sh"; world.on.fs_lstat = function(path) if path == "/x/sh" then return entry({ type = "link", ino = -1 }) end end end,
			moved = function(world)
				world.links["/x/sh"] = "/y/sh"
				local asked = 0
				world.on.fs_realpath = function(path) if path == "/x/sh" then asked = asked + 1; if asked == 2 then return "/y/bash" end end end
			end,
			replaced = function(world)
				world.links["/x/sh"] = "/y/sh"
				local asked = 0
				world.on.fs_lstat = function(path) if path == "/x/sh" then asked = asked + 1; if asked == 2 then return entry({ type = "link", ino = 98 }) end end end
			end,
		}) do h.assert_eq(find("/x", prepare, { "sh" }), { nil, "unavailable" }, name) end
	end)

	h.it("(provider-ports) needs a PATH it can walk", function()
		local longest = "/x:" .. ("r"):rep(27)
		h.assert_eq(find(longest), { "/x/sh", true })
		for name, path in pairs({ none = false, long = longest .. "r", cut = "/x:\0", many = "/x:/y:/z" }) do
			h.assert_eq(find(path), { nil, "interpreter_refused" }, name)
		end
		local getenv = os.getenv
		os.getenv = function(name) return name == "PATH" and "/y" or getenv(name) end
		local ok, err = pcall(with_ports, function(create, world)
			world.files = { ["/y/sh"] = entry() }
			h.assert_eq(create().interpreter({ "sh" }).executable, "/y/sh", "the session's own PATH")
		end)
		os.getenv = getenv
		if not ok then error(err, 0) end
	end)
end)

h.describe("program provider catalogue and folder of scripts", function()
	h.it("(provider-ports) reads the shared catalogue once, bounded and closed", function()
		with_ports(function(create, world)
			world.catalogue = "12345678"
			h.assert_not_nil(create({ catalogue = "none" }))
			h.assert_eq({ world.platform, world.raw, world.opened, world.read, world.closes }, { "linux", "12345678",
				{ "/shared/shortcuts/data/actions/program_providers.json", 2048, 0 }, { 40, 9, 0 }, 1 })
			h.assert_not_nil(create())
			h.assert_eq({ world.raw, world.closes }, { "raw", 1 })
		end)
	end)

	h.it("(provider-ports) refuses a catalogue it could not read", function()
		for name, hook in pairs({
			long = { "fs_read", function() return "123456789" end }, none = { "fs_read", function() return nil end }, read = { "fs_read", function() error("io") end },
			folder = { "fs_fstat", function() return { type = "directory" } end }, stat = { "fs_fstat", function() return nil end },
			open = { "fs_open", function() return nil end }, raise = { "fs_open", function() error("denied") end }, path = { "shared", function() return nil end },
			raised = { "shared", function() error("none") end }, relative = { "shared", function() return "x" end },
		}) do
			with_ports(function(create, world)
				world.on[hook[1]] = hook[2]
				h.assert_eq({ create({ catalogue = "none" }) }, { nil, "invalid_catalogue" }, name)
				world.on = {}
				h.assert_not_nil(create({ catalogue = "none" }), name .. ": nothing is left open")
			end)
		end
		for _, port in ipairs({ "fs_open", "fs_fstat", "fs_read", "fs_close" }) do
			with_ports(function(create, world)
				world.native[port] = nil
				h.assert_eq({ create({ catalogue = "none" }) }, { nil, "invalid_catalogue" }, port)
				h.assert_eq(world.calls, {}, port)
			end)
		end
	end)
end)

h.describe("program provider ports", function()
	h.it("(provider-ports) reads nothing more while a catalogue is being read or closed", function()
		for _, step in ipairs({ "fs_open", "fs_read", "fs_close" }) do
			with_ports(function(create, world)
				local inside
				world.on[step] = function()
					if inside then return end
					inside = "asked"
					inside = { create({ catalogue = "none" }) }
				end
				h.assert_not_nil(create({ catalogue = "none" }), step)
				h.assert_eq({ inside, world.closes }, { { nil, "reader_refused" }, 1 }, step)
			end)
		end
	end)

	h.it("(provider-ports) needs each native call and its own folder", function()
		for _, port in ipairs({ "fs_lstat", "fs_stat", "fs_realpath", "fs_access", "fs_opendir", "fs_readdir", "fs_closedir" }) do
			with_ports(function(create, world)
				world.native[port] = nil
				h.assert_eq({ create() }, { nil, "native_unavailable" }, port)
			end)
		end
		with_ports(function(create, world)
			h.assert_eq({ create({ native = "no luv" }) }, { nil, "native_unavailable" })
			local route = create().route
			for config, scripts in pairs({ ["/c/ergopti"] = "/c/ergopti/scripts", ["/c//"] = "/c/scripts", c = "none" }) do
				world.config = config
				h.assert_eq(route(), scripts ~= "none" and scripts or nil)
			end
			local own = function() end
			h.assert_true(create({ route = own }).route == own)
		end)
	end)

	h.it("(provider-ports) works over luv itself, and without it says so", function()
		with_ports(function(_, world, adapter)
			h.assert_not_nil(adapter.create({ catalogue = "raw" }))
			world.on.shared = function() return "/none" end
			h.assert_eq({ adapter.create() }, { nil, "invalid_catalogue" })
			local restore, preload = h.keep_loaded({ "luv" }), package.preload.luv
			package.loaded.luv, package.preload.luv = nil, function() error("no luv") end
			local ok, results = pcall(function() return { h.fresh_module(ADAPTER).create() } end)
			package.preload.luv = preload
			restore()
			h.assert_eq({ ok, results }, { true, { nil, "native_unavailable" } })
		end)
	end)
end)
