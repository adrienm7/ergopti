--- tests/unit/core/process/test_system_commands_refusals.lua

--- ==============================================================================
--- MODULE: Refusals of the Trusted Command Resolver
--- DESCRIPTION:
--- Each way a program file, one of its folders or its mount can fail to be
--- trusted, said in the reason a log carries, and the native calls that inspect
--- a file on either runtime.
--- ==============================================================================

local h = require("tests.helpers")

local MODULE, LOGGER = "core.process.engine.system_commands", "core.logger.engine.shim"
local GUARDED = " is not root-owned or is group/other-writable"

--- A program file, root's own and executable unless told otherwise.
local function program(changes)
	local stat = { type = "file", uid = 0, mode = 33261 } -- 0100755
	for name, value in pairs(changes or {}) do stat[name] = value end
	return stat
end
local function folder(changes) return program({ type = "directory", mode = 16877, uid = changes and changes.uid }) end -- 040755

--- Runs a case over a resolver whose file system is a table.
--- @param files table path -> stat, or a text: the path it resolves to.
--- @param body function Receives (commands, w); w.links, w.path and w.mounts are the case's.
--- @param prepare function|nil Receives (w) before init.
local function with_files(files, body, prepare)
	local restore = h.keep_loaded({ LOGGER })
	local w = { logs = {}, asked = {}, links = {}, files = files }
	local logger = h.make_logger_stub()
	for _, level in ipairs({ "error", "info", "debug" }) do
		logger[level] = function(source, text, ...)
			assert(source == MODULE, "the log names its module")
			w.logs[#w.logs + 1] = level .. ": " .. string.format(text, ...)
		end
	end
	package.loaded[LOGGER] = logger
	if prepare then prepare(w) end
	w.deps = {
		realpath = function(path)
			w.asked[#w.asked + 1] = path
			local at = files[path]
			return type(at) == "string" and at or at and path or nil
		end,
		readlink = function(path) return w.links[path] end,
		stat = function(path) local at = files[path]; return type(at) == "table" and at or nil end,
		getenv = function(name) return name == "PATH" and w.path or nil end,
		read_file = function(path) w.reads = (w.reads or 0) + 1; return path == "/proc/self/mountinfo" and w.mounts or nil end,
	}
	local ok, err = pcall(function()
		-- The harness answers require() with its own resolver.
		local commands = assert(loadfile(assert(h.driver_module_path(MODULE))))()
		commands.init(w.deps)
		body(commands, w)
	end)
	restore()
	if not ok then error(err, 0) end
end

--- One line of the mount table.
local function mount(point, options) return "36 35 98:0 / " .. point .. " " .. options .. " master:1 - ext4 /dev/root rw\n" end

h.describe("trusted commands: a file it refuses", function()
	h.it("(command-refusals) says why, in the folder it looked in", function()
		local cases = {
			{ { ["/usr/bin/tool"] = "/home/u/tool" }, "resolves outside the trusted folders (/home/u/tool)" },
			{ { ["/usr/bin/tool"] = "/usr/lib64x/tool" }, "resolves outside the trusted folders (/usr/lib64x/tool)" },
			{ { ["/usr/bin/tool"] = "/usr/lib/a b/tool" }, "has an unsafe resolved path (/usr/lib/a b/tool)" },
			{ { ["/usr/bin/tool"] = "/bin/tool" }, "is not a regular file" },
			{ { ["/usr/bin/tool"] = program({ type = "directory" }) }, "is not a regular file" },
			{ { ["/usr/bin/tool"] = program({ uid = 1000 }) }, GUARDED:sub(2) }, { { ["/usr/bin/tool"] = program({ mode = false }) }, GUARDED:sub(2) },
			{ { ["/usr/bin/tool"] = program(), ["/usr/bin"] = folder({ uid = 1000 }) }, "lies in a folder that" .. GUARDED .. " (/usr/bin)" },
			{ { ["/usr/bin/tool"] = program() }, "lies in a folder that" .. GUARDED .. " (/usr/bin)" },
		}
		for index, case in ipairs(cases) do
			with_files(case[1], function(commands, w)
				h.assert_eq({ commands.resolve("tool") }, { nil, "/usr/bin/tool " .. case[2] }, "case " .. index)
				h.assert_eq(commands.has("tool"), false)
				local line = debug.getinfo(1, "l").currentline + 1
				local ok, err = pcall(function() return (commands.path("tool")) end)
				h.assert_eq(ok, false)
				h.assert_contains(err, "test_system_commands_refusals.lua:" .. line .. ":")
				h.assert_contains(err, "system_commands: no trusted tool: /usr/bin/tool " .. case[2])
				h.assert_eq(w.logs, { "info: Programs resolve through the root-owned system folders rule.", "error: The program 'tool' has no trusted copy: /usr/bin/tool " .. case[2] .. "." })
			end)
		end
	end)

	h.it("(command-refusals) reads each permission bit", function()
		for bit, refused in pairs({ [16] = true, [2] = true, [128] = false, [4] = false, [32] = false, [256] = false, [2048] = false }) do
			with_files({ ["/usr/bin/tool"] = program({ mode = 64 + bit }), ["/usr/bin"] = folder() }, function(commands)
				h.assert_eq({ commands.resolve("tool") }, refused and { nil, "/usr/bin/tool" .. GUARDED } or { "/usr/bin/tool" }, "bit " .. bit)
			end)
		end
		for bit, runs in pairs({ [64] = true, [8] = true, [1] = true, [128] = false, [4] = false, [32] = false, [512] = false }) do
			with_files({ ["/usr/bin/tool"] = program({ mode = bit }), ["/usr/bin"] = folder() }, function(commands)
				h.assert_eq({ commands.resolve("tool") }, runs and { "/usr/bin/tool" } or { nil, "/usr/bin/tool is not executable" }, "bit " .. bit)
			end)
		end
	end)

	h.it("(command-refusals) gathers a reason per folder, and goes on to the next", function()
		with_files({ ["/usr/bin/tool"] = program({ uid = 5 }), ["/bin/tool"] = program({ mode = 256 }) }, function(commands, w)
			h.assert_eq({ commands.resolve("tool") }, { nil, "/usr/bin/tool" .. GUARDED .. "; /bin/tool is not executable" })
			h.assert_eq(w.asked, { "/usr/bin/tool", "/bin/tool", "/usr/sbin/tool", "/sbin/tool", "/run/current-system/sw/bin/tool", "/run/wrappers/bin/tool" })
			commands.resolve("tool")
			h.assert_eq(#w.asked, 6, "a refusal is looked up once too")
			h.assert_eq({ commands.resolve("absent") }, { nil, "not found in the trusted system folders" })
		end)
		with_files({ ["/usr/bin/tool"] = program({ uid = 5 }), ["/sbin/tool"] = program(), ["/sbin"] = folder() }, function(commands, w)
			h.assert_eq({ commands.resolve("tool") }, { "/sbin/tool" })
			h.assert_eq({ commands.path("tool"), commands.has("tool"), #w.asked, w.logs[2] }, { "/sbin/tool", true, 4, "debug: tool resolves to /sbin/tool (root-owned system folders rule)." })
		end)
	end)

	h.it("(command-refusals) checks a program tree up to the root, and a plain folder alone", function()
		local tree = { ["/usr/bin/tool"] = "/usr/lib/x/tool", ["/usr/lib/x/tool"] = program(), ["/usr/lib/x"] = folder(), ["/usr/lib"] = folder(), ["/usr"] = folder(), ["/"] = folder() }
		with_files(tree, function(commands) h.assert_eq(commands.resolve("tool"), "/usr/lib/x/tool") end)
		for _, path in ipairs({ "/usr/lib/x", "/usr/lib", "/usr", "/" }) do
			local kept = tree[path]
			tree[path] = folder({ uid = 9 })
			with_files(tree, function(commands) h.assert_eq({ commands.resolve("tool") }, { nil, "/usr/bin/tool lies in a folder that" .. GUARDED .. " (" .. path .. ")" }) end)
			tree[path] = kept
		end
		for _, root in ipairs({ "/usr/lib64", "/usr/libexec" }) do
			with_files({ ["/usr/bin/tool"] = root .. "/tool", [root .. "/tool"] = program(), [root] = folder(), ["/usr"] = folder(), ["/"] = folder() }, function(commands) h.assert_eq(commands.resolve("tool"), root .. "/tool") end)
		end
	end)

	h.it("(command-refusals) trusts the wrappers' own folder and the store's entries", function()
		for place, trusted in pairs({ ["/run/wrappers/wrappers.aB1"] = true, ["/run/wrappers/wrappers."] = false, ["/run/wrappers/wrappers.a/b"] = false, ["/x/run/wrappers/wrappers.a"] = false }) do
			with_files({ ["/run/wrappers/bin/tool"] = place .. "/tool", [place .. "/tool"] = program(), [place] = folder() }, function(commands)
				h.assert_eq(commands.resolve("tool"), trusted and place .. "/tool" or nil, place)
			end)
		end
		with_files({}, function(commands, w)
			commands.resolve("tool")
			h.assert_eq({ #w.asked, w.asked[7], w.asked[8] }, { 8, "/nix/store/a/bin/tool", "/nix/store/b/sbin/tool" })
		end, function(w) w.path = "/home/u/bin:/nix/store/a/bin:/nix/store/c/lib:/nix/store/c/d/bin:/nix/store//bin:/x/nix/store/e/bin:/nix/store/b/sbin" end)
	end)
end)

h.describe("trusted commands: a link that names its applet", function()
	--- A program whose trusted name is a link to a file of another name.
	local function linked(target, changes, body)
		local files = { ["/usr/bin/tool"] = "/bin/box", ["/bin/box"] = program(), ["/bin"] = folder(), ["/usr/bin"] = folder() }
		for path, stat in pairs(changes or {}) do files[path] = stat end
		with_files(files, body, function(w) w.links["/usr/bin/tool"] = target end)
	end

	h.it("(command-refusals) starts the link only when it points straight at the file", function()
		for target, path in pairs({ ["/bin/box"] = "/usr/bin/tool", ["../../bin/box"] = "/usr/bin/tool", ["./.././../bin/./box"] = "/usr/bin/tool", ["../../../../bin/box"] = "/usr/bin/tool", ["//bin//box"] = "/usr/bin/tool",
			["../bin/box"] = "/bin/box", ["/etc/alternatives/tool"] = "/bin/box", ["box"] = "/bin/box", [""] = "/bin/box" }) do
			linked(target, nil, function(commands) h.assert_eq({ commands.resolve("tool") }, { path }, target) end)
		end
		linked(nil, nil, function(commands) h.assert_eq(commands.resolve("tool"), "/bin/box") end)
		linked(7, nil, function(commands) h.assert_eq(commands.resolve("tool"), "/bin/box") end)
	end)

	h.it("(command-refusals) refuses a link a user could move", function()
		linked("/bin/box", { ["/usr/bin"] = folder({ uid = 7 }) }, function(commands)
			h.assert_eq({ commands.resolve("tool") }, { nil, "/usr/bin/tool names its applet through a link in a folder that" .. GUARDED .. " (/usr/bin)" })
		end)
	end)
end)

h.describe("trusted commands: inside a sandbox", function()
	--- A sandbox with one program.
	local function sandboxed(files, mounts, body)
		files["/.flatpak-info"] = { type = "file" }
		with_files(files, body, function(w) w.mounts, w.path = mounts, "/nix/store/a/bin" end)
	end
	local READ_ONLY = mount("/", "rw") .. mount("/usr", "ro,nosuid") .. mount("/app", "nosuid,ro")

	h.it("(command-refusals) is a file, not a folder, that marks it", function()
		with_files({ ["/.flatpak-info"] = folder() }, function(commands) h.assert_eq(commands.rule(), commands.RULE_ROOT_OWNED) end)
		sandboxed({ ["/usr/bin/tool"] = program({ uid = 65534 }) }, READ_ONLY, function(commands, w)
			h.assert_eq({ commands.rule(), commands.resolve("tool") }, { commands.RULE_FLATPAK, "/usr/bin/tool" })
			h.assert_eq({ w.asked, w.logs }, { { "/app/bin/tool", "/usr/bin/tool" }, { "info: Programs resolve through the Flatpak read-only mounts rule.", "debug: tool resolves to /usr/bin/tool (Flatpak read-only mounts rule)." } })
		end)
	end)

	h.it("(command-refusals) says why a file is refused there", function()
		for index, case in ipairs({ { "/var/tool", "resolves outside /app and /usr (/var/tool)" }, { "/usr/a b", "has an unsafe resolved path (/usr/a b)" }, { "/usr/gone", "is not a regular file" }, { folder(), "is not a regular file" },
			{ program({ mode = 16 + 64 }), "is group/other-writable" }, { program({ mode = 2 + 64 }), "is group/other-writable" }, { program({ mode = false }), "is group/other-writable" }, { program({ mode = 256 }), "is not executable" } }) do
			sandboxed({ ["/app/bin/tool"] = case[1] }, READ_ONLY, function(commands) h.assert_eq({ commands.resolve("tool") }, { nil, "/app/bin/tool " .. case[2] }, "case " .. index) end)
		end
	end)

	h.it("(command-refusals) needs the innermost mount to be read-only", function()
		local writable, unreadable = "lies on a writable mount", "lies on a mount the unreadable /proc/self/mountinfo cannot vouch for"
		for index, case in ipairs({ { mount("/", "ro") }, { mount("/", "rw"), writable }, { mount("/", "relatime"), writable }, { mount("/", "roxy,xro"), writable }, { mount("/", "rw") .. mount("/usr/bin/tool", "ro") }, { mount("/", "ro") .. mount("/usr/bin", "rw"), writable },
			{ mount("/", "ro") .. mount("/usr/b", "rw") }, { mount("/usr", "rw") .. mount("/usr", "ro") }, { mount("/usr", "ro") .. mount("/usr", "rw"), writable }, { mount("/app", "ro"), writable }, { "nothing of a table\n", writable }, { "", unreadable }, { nil, unreadable }, { 7, unreadable } }) do
			sandboxed({ ["/usr/bin/tool"] = program() }, case[1], function(commands, w)
				h.assert_eq({ commands.resolve("tool") }, case[2] and { nil, "/usr/bin/tool " .. case[2] } or { "/usr/bin/tool" }, "case " .. index)
				w.files["/usr/bin/other"] = program()
				commands.resolve("other")
				h.assert_eq(w.reads, 1, "the table is read once")
			end)
		end
	end)
end)

h.describe("trusted commands: its own use", function()
	h.it("(command-refusals) is given its ports once, whole", function()
		with_files({}, function(commands, w)
			-- The error is the caller's: it names the line below.
			local line = debug.getinfo(1, "l").currentline + 2
			local function raised(call, ...)
				local ok, err = pcall(function(...) call(...) end, ...)
				h.assert_eq(ok, false)
				h.assert_contains(err, "test_system_commands_refusals.lua:" .. line .. ":")
				return err
			end
			h.assert_contains(raised(commands.init, w.deps), "system_commands.init called twice")
			commands._reset()
			h.assert_nil(commands.rule())
			h.assert_contains(raised(commands.resolve, "tool"), "system_commands.resolve called before init()")
			h.assert_contains(raised(commands.init, 7), "system_commands.init: deps must be a table")
			for _, name in ipairs({ "realpath", "readlink", "stat", "getenv", "read_file" }) do
				local port = w.deps[name]
				w.deps[name] = nil
				h.assert_contains(raised(commands.init, w.deps), "system_commands.init: " .. name .. " must be a function")
				w.deps[name] = port
			end
			commands.init(w.deps)
			for _, name in ipairs({ "", "-x", ".x", "a/b", "a b", "a\n", 7 }) do h.assert_contains(raised(commands.resolve, name), "system_commands.resolve: invalid program name " .. tostring(name)) end
			for _, name in ipairs({ "a", "a.b", "a_b", "a+b", "a-b", "7z" }) do h.assert_eq(commands.has(name), false) end
		end)
	end)

	h.it("(command-refusals) names the programs of a text", function()
		with_files({ ["/usr/bin/tool"] = program(), ["/usr/bin"] = folder() }, function(commands)
			h.assert_eq(commands.fill("@{tool} -a || @{no-tool} | @{tool} @x {y}"), "/usr/bin/tool -a || /nonexistent/no-tool | /usr/bin/tool @x {y}")
			for _, text in ipairs({ "@{}", "@{a b}", "x @{tool", "@{-a}" }) do
				local line = debug.getinfo(1, "l").currentline + 1
				local ok, err = pcall(function() return (commands.fill(text)) end)
				h.assert_eq(ok, false, text)
				h.assert_contains(err, "test_system_commands_refusals.lua:" .. line .. ":")
				h.assert_contains(err, "system_commands.fill: malformed program marker in " .. text)
			end
		end)
	end)
end)
