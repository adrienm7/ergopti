--- tests/unit/core/process/test_system_commands.lua

--- ==============================================================================
--- MODULE: Trusted System Command Resolver Tests
--- DESCRIPTION:
--- A user's PATH or remap must never change what the Linux daemon runs: every
--- program resolves in root-owned system folders or the Nix store, checked on
--- its resolved path, once, and a missing one is a logged error, never a bare
--- name (decision-absolute-command-paths).
--- ==============================================================================

local helpers = require("tests.helpers")

local FILE, DIR = "file", "directory"
-- The real logger and the harness's resolver, restored when the module ends.
local REAL_LOGGER = package.loaded["core.logger.engine.shim"]
local HARNESS_RESOLVER = package.loaded["core.process.engine.system_commands"]

--- Loads the resolver over an in-memory file system.
--- @param tree table path → { type, uid, mode, target }
--- @param path_env string|nil PATH value.
--- @param mountinfo string|nil What /proc/self/mountinfo holds; unreadable when nil.
--- @return table SystemCommands, table errors, function stats, table infos
local function load(tree, path_env, mountinfo)
	local errors, infos = {}, {}
	package.loaded["core.logger.engine.shim"] = setmetatable({
		error = function(_, message, ...) errors[#errors + 1] = string.format(message, ...) end,
		info = function(_, message, ...) infos[#infos + 1] = string.format(message, ...) end,
	}, { __index = function() return function() end end })
	-- The real module, by the file its name resolves to: the harness preloads a
	-- double under that name, so require would return the double.
	local SystemCommands = assert(loadfile(assert(helpers.driver_module_path("core.process.engine.system_commands"))))()
	SystemCommands._reset()
	local stats = 0
	SystemCommands.init({
		realpath = function(path)
			local seen = 0
			while tree[path] and tree[path].target do
				local target = tree[path].target
				if target:sub(1, 1) ~= "/" then
					-- A relative link reads from its own folder: fold "." and "..".
					local parts = {}
					for part in (path:match("^(.*)/[^/]*$") .. "/" .. target):gmatch("[^/]+") do
						if part == ".." then parts[#parts] = nil elseif part ~= "." then parts[#parts + 1] = part end
					end
					target = "/" .. table.concat(parts, "/")
				end
				path = target
				seen = seen + 1
				if seen > 8 then return nil end
			end
			return tree[path] and path or nil
		end,
		readlink = function(path) return tree[path] and tree[path].target end,
		stat = function(path)
			stats = stats + 1
			local node = tree[path]
			return node and { type = node.type, uid = node.uid, mode = node.mode } or nil
		end,
		getenv = function(name) if name == "PATH" then return path_env end end,
		read_file = function(path) if path == "/proc/self/mountinfo" then return mountinfo end end,
	})
	return SystemCommands, errors, function() return stats end, infos
end

--- A Flatpak sandbox: the application and runtime binaries, owned by the
--- overflow user the sandbox maps host root to, on read-only mounts.
local function flatpak_tree()
	return {
		["/.flatpak-info"] = { type = FILE, uid = 1000, mode = 420 },
		["/app/bin/ergopti-helper"] = { type = FILE, uid = 65534, mode = 493 },
		["/usr/bin/xdotool"] = { type = FILE, uid = 65534, mode = 493 },
		["/usr/bin/grep"] = { type = FILE, uid = 65534, mode = 511 },
		["/usr/bin/find"] = { type = FILE, target = "/var/data/find" },
		["/var/data/find"] = { type = FILE, uid = 1000, mode = 493 },
		["/home/u/.local/bin/ls"] = { type = FILE, uid = 1000, mode = 493 },
	}
end

-- The sandbox's mount table: the runtime and application read-only, the
-- user's data and one extension folder writable.
local FLATPAK_MOUNTS = table.concat({
	"1 0 0:1 / / rw,nosuid - tmpfs tmpfs rw",
	"2 1 0:2 / /usr ro,nosuid,nodev - overlay overlay ro",
	"3 1 0:3 / /app ro,nosuid,nodev - overlay overlay ro",
	"4 1 0:4 / /var rw,nosuid - ext4 /dev/sda1 rw",
	"5 1 0:5 / /app/extra rw - ext4 /dev/sda1 rw",
}, "\n") .. "\n"

--- A root-owned folder and executable at /usr/bin.
local function system_tree()
	return {
		["/usr/bin"] = { type = DIR, uid = 0, mode = 493 },
		["/usr/bin/xdotool"] = { type = FILE, uid = 0, mode = 493 },
		["/home/u/.local/bin"] = { type = DIR, uid = 1000, mode = 493 },
		["/home/u/.local/bin/ls"] = { type = FILE, uid = 1000, mode = 493 },
	}
end

helpers.describe("trusted system command resolver (linux-system-commands)", function()
	helpers.it("resolves a program in a root-owned system folder", function()
		local SystemCommands = load(system_tree(), "/home/u/.local/bin:/usr/bin")
		helpers.assert_eq(SystemCommands.path("xdotool"), "/usr/bin/xdotool")
	end)

	helpers.it("never reads a user PATH entry, even one that holds the program", function()
		local SystemCommands, errors = load(system_tree(), "/home/u/.local/bin:/usr/bin")
		helpers.assert_eq(SystemCommands.has("ls"), false)
		helpers.assert_contains(tostring(helpers.assert_throws(function() SystemCommands.path("ls") end)), "no trusted ls")
		helpers.assert_eq(#errors, 1)
		helpers.assert_contains(errors[1], "'ls' has no trusted copy")
	end)

	helpers.it("names the programs of a constant shell text when it runs (linux-command-fill)", function()
		local SystemCommands = load(system_tree(), "/home/u/.local/bin:/usr/bin")
		helpers.assert_eq(SystemCommands.fill('win=$(@{xdotool} getactivewindow) && echo "${win}"'),
			'win=$(/usr/bin/xdotool getactivewindow) && echo "${win}"', "shell variables are left alone")
		-- A cascade must go on past a missing tool, never to the copy on PATH.
		local cascade = SystemCommands.fill("@{ls} / || printf next")
		helpers.assert_eq(cascade, SystemCommands.ABSENT_DIR .. "/ls / || printf next")
		local pipe = assert(io.popen("( " .. cascade .. " ) 2>/dev/null"))
		helpers.assert_eq(pipe:read("*a"), "next")
		pipe:close()
		local refused = helpers.assert_throws(function() SystemCommands.fill("@{@{xdotool}} key a") end)
		helpers.assert_contains(tostring(refused), "malformed program marker")
	end)

	helpers.it("refuses a group- or other-writable program and a user-owned one", function()
		local tree = system_tree()
		tree["/usr/bin/grep"] = { type = FILE, uid = 0, mode = 511 }
		tree["/usr/bin/sed"] = { type = FILE, uid = 1000, mode = 493 }
		local SystemCommands = load(tree)
		local path, reason = SystemCommands.resolve("grep")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "group/other-writable")
		helpers.assert_eq((SystemCommands.resolve("sed")), nil)
	end)

	helpers.it("refuses a trusted name that links outside the trusted folders", function()
		local tree = system_tree()
		tree["/usr/bin/find"] = { type = FILE, target = "/home/u/.local/bin/ls" }
		local SystemCommands = load(tree)
		local path, reason = SystemCommands.resolve("find")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "outside the trusted folders")
	end)

	--- Ubuntu's Rust coreutils: /usr/bin/mkdir links into /usr/lib/cargo.
	local function cargo_tree()
		local tree = system_tree()
		for _, folder in ipairs({ "/", "/usr", "/usr/lib", "/usr/lib/cargo", "/usr/lib/cargo/bin",
			"/usr/lib/cargo/bin/coreutils" }) do
			tree[folder] = { type = DIR, uid = 0, mode = 493 }
		end
		tree["/usr/bin/mkdir"] = { type = FILE, target = "/usr/lib/cargo/bin/coreutils/mkdir" }
		tree["/usr/lib/cargo/bin/coreutils/mkdir"] = { type = FILE, uid = 0, mode = 493 }
		return tree
	end

	helpers.it("follows a system link into a root-owned distribution program tree", function()
		local SystemCommands = load(cargo_tree())
		helpers.assert_eq(SystemCommands.path("mkdir"), "/usr/lib/cargo/bin/coreutils/mkdir")
	end)

	helpers.it("refuses a program tree with any folder a user can write, up to the root", function()
		for _, folder in ipairs({ "/usr/lib/cargo/bin/coreutils", "/usr/lib/cargo", "/usr", "/" }) do
			local tree = cargo_tree()
			tree[folder].mode = 511
			local SystemCommands = load(tree)
			local path, reason = SystemCommands.resolve("mkdir")
			helpers.assert_eq(path, nil, folder .. " is writable by others")
			helpers.assert_contains(reason, "(" .. folder .. ")")
		end
		local tree = cargo_tree()
		tree["/usr/lib/cargo"].uid = 1000
		helpers.assert_eq((load(tree).resolve("mkdir")), nil, "a user-owned folder of the chain is refused")
	end)

	helpers.it("refuses a link into a tree outside the distribution program trees", function()
		local tree = cargo_tree()
		tree["/usr/local"] = { type = DIR, uid = 0, mode = 493 }
		tree["/usr/local/lib"] = { type = DIR, uid = 0, mode = 493 }
		tree["/usr/local/lib/mkdir"] = { type = FILE, uid = 0, mode = 493 }
		tree["/usr/bin/mkdir"].target = "/usr/local/lib/mkdir"
		local path, reason = load(tree).resolve("mkdir")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "outside the trusted folders")
	end)

	helpers.it("refuses a folder a user can write", function()
		local tree = system_tree()
		tree["/usr/bin"].mode = 511
		local SystemCommands = load(tree)
		helpers.assert_eq((SystemCommands.resolve("xdotool")), nil)
	end)

	helpers.it("follows NixOS links into the store and trusts the wrapper's store folders", function()
		local store = "/nix/store/abc-coreutils/bin"
		local tree = {
			["/run/current-system/sw/bin/ls"] = { type = FILE, target = store .. "/ls" },
			[store] = { type = DIR, uid = 0, mode = 365 },
			[store .. "/ls"] = { type = FILE, uid = 0, mode = 365 },
			["/nix/store/def-xclip/bin"] = { type = DIR, uid = 0, mode = 365 },
			["/nix/store/def-xclip/bin/xclip"] = { type = FILE, uid = 0, mode = 365 },
		}
		local SystemCommands = load(tree, "/home/u/bin:/nix/store/def-xclip/bin")
		helpers.assert_eq(SystemCommands.path("ls"), store .. "/ls")
		helpers.assert_eq(SystemCommands.path("xclip"), "/nix/store/def-xclip/bin/xclip")
	end)

	--- Alpine: busybox applets are links in /bin; Debian's alternatives rename too.
	local function busybox_tree()
		local tree = system_tree()
		tree["/"] = { type = DIR, uid = 0, mode = 493 }
		tree["/bin"] = { type = DIR, uid = 0, mode = 493 }
		tree["/bin/busybox"] = { type = FILE, uid = 0, mode = 493 }
		tree["/bin/mktemp"] = { type = FILE, target = "/bin/busybox" }
		tree["/bin/rm"] = { type = FILE, target = "../bin/./busybox" }
		tree["/etc/alternatives/awk"] = { type = FILE, target = "/usr/bin/mawk" }
		tree["/usr/bin/awk"] = { type = FILE, target = "/etc/alternatives/awk" }
		tree["/usr/bin/mawk"] = { type = FILE, uid = 0, mode = 493 }
		return tree
	end

	helpers.it("starts a multi-call applet by its trusted link, which names the applet", function()
		local SystemCommands = load(busybox_tree())
		-- /bin/busybox started under its own name runs no mktemp at all.
		helpers.assert_eq(SystemCommands.path("mktemp"), "/bin/mktemp")
		helpers.assert_eq(SystemCommands.path("rm"), "/bin/rm", "a relative link folds to the same file")
		helpers.assert_eq(SystemCommands.path("awk"), "/usr/bin/mawk",
			"a chain through another folder keeps the resolved file, which names its own program")
		-- The applet's link alone sits in a folder a user can write: refused,
		-- never the bare multi-call file, which would run no head.
		local tree = busybox_tree()
		tree["/usr/bin/head"] = { type = FILE, target = "/bin/busybox" }
		tree["/usr/bin"].mode = 511
		local path, reason = load(tree).resolve("head")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "names its applet through a link")
	end)

	helpers.it("looks each name up once", function()
		local SystemCommands, _, stats = load(system_tree())
		SystemCommands.path("xdotool")
		local after_first = stats()
		SystemCommands.path("xdotool")
		helpers.assert_eq(stats(), after_first)
	end)

	helpers.it("refuses an invalid name, a second init and a lookup before init", function()
		local SystemCommands = load(system_tree())
		helpers.assert_throws(function() SystemCommands.resolve("../ls") end)
		helpers.assert_contains(tostring(helpers.assert_throws(function() SystemCommands.init({}) end)), "called twice")
		SystemCommands._reset()
		helpers.assert_contains(tostring(helpers.assert_throws(function() SystemCommands.resolve("ls") end)), "before init()")
	end)
end)

helpers.describe("trusted system command resolver inside a Flatpak sandbox (linux-system-commands-flatpak)", function()
	helpers.it("logs the root-owned rule outside a sandbox", function()
		local SystemCommands, _, _, infos = load(system_tree())
		helpers.assert_eq(SystemCommands.rule(), SystemCommands.RULE_ROOT_OWNED)
		helpers.assert_contains(infos[1], "root-owned system folders")
	end)

	helpers.it("admits /app/bin and /usr/bin programs on read-only mounts whatever their owner", function()
		local SystemCommands, _, _, infos = load(flatpak_tree(), "/home/u/.local/bin", FLATPAK_MOUNTS)
		helpers.assert_eq(SystemCommands.rule(), SystemCommands.RULE_FLATPAK)
		helpers.assert_contains(infos[1], "Flatpak read-only mounts")
		helpers.assert_eq(SystemCommands.path("ergopti-helper"), "/app/bin/ergopti-helper")
		helpers.assert_eq(SystemCommands.path("xdotool"), "/usr/bin/xdotool")
		helpers.assert_eq(SystemCommands.has("ls"), false, "a user PATH entry is never read")
	end)

	helpers.it("refuses a group- or other-writable program and a link out of /app and /usr", function()
		local SystemCommands = load(flatpak_tree(), nil, FLATPAK_MOUNTS)
		local path, reason = SystemCommands.resolve("grep")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "group/other-writable")
		path, reason = SystemCommands.resolve("find")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "outside /app and /usr")
	end)

	helpers.it("refuses a program on a writable mount, the innermost mount deciding", function()
		local tree = flatpak_tree()
		tree["/app/bin/tool"] = { type = FILE, target = "/app/extra/tool" }
		tree["/app/extra/tool"] = { type = FILE, uid = 65534, mode = 493 }
		local SystemCommands = load(tree, nil, FLATPAK_MOUNTS)
		local path, reason = SystemCommands.resolve("tool")
		helpers.assert_eq(path, nil, "the writable /app/extra mount sits on the read-only /app")
		helpers.assert_contains(reason, "writable mount")
		local SystemCommandsRw = load(flatpak_tree(), nil, (FLATPAK_MOUNTS:gsub("/usr ro,", "/usr rw,")))
		path, reason = SystemCommandsRw.resolve("xdotool")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "writable mount")
	end)

	helpers.it("refuses every program when the mount table cannot be read", function()
		local SystemCommands = load(flatpak_tree())
		local path, reason = SystemCommands.resolve("xdotool")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "cannot vouch")
	end)
end)

helpers.describe("system_commands: production ports without luv", function()
	-- luv is optional on Linux and the daemon names programs before it parses
	-- --help: without luv the ports read the host through LuaJIT's FFI, and
	-- must answer what luv answers.
	helpers.it("reads the host through the FFI exactly as through luv", function()
		local module_file = assert(helpers.driver_module_path("core.process.engine.system_commands"))
		local with_luv = assert(loadfile(module_file))().production_deps()
		local loaded, preload = package.loaded["luv"], package.preload["luv"]
		package.loaded["luv"] = nil
		package.preload["luv"] = function() error("this case runs without luv") end
		local ok, without_luv = pcall(function() return assert(loadfile(module_file))().production_deps() end)
		package.loaded["luv"], package.preload["luv"] = loaded, preload
		helpers.assert_true(ok, tostring(without_luv))
		helpers.assert_true(with_luv.stat ~= without_luv.stat, "the luv-less ports are the FFI's own")
		for _, path in ipairs({ "/", "/usr/bin", "/bin/sh", "/proc/self/exe", "/no/such/ergopti-path" }) do
			helpers.assert_eq(without_luv.realpath(path), with_luv.realpath(path), "realpath of " .. path)
			helpers.assert_eq(without_luv.stat(path), with_luv.stat(path), "stat of " .. path)
		end
	end)
end)

package.loaded["core.logger.engine.shim"] = REAL_LOGGER
package.loaded["core.process.engine.system_commands"] = HARNESS_RESOLVER
