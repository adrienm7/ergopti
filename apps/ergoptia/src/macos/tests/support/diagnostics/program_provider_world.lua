--- tests/support/diagnostics/program_provider_world.lua

--- ==============================================================================
--- MODULE: Native Program Provider Fixture World
--- DESCRIPTION:
--- Controlled ports for the two Hammerspoon program provider fixtures: a small
--- in-memory owned folder, the official file system wrapper shape, and doubles of
--- the adapter and directory reader. A test runs a whole fixture and breaks one
--- answer at a time. Nothing here is native evidence.
--- ==============================================================================

local helpers = require("tests.helpers")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text.engine.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local FOLDER = repo .. "/" .. ids.tools .. "/diagnostics/native_hs_program_providers/"

local M = {}

-- Digests of the official packaged Hammerspoon 1.1.1 files.
local OFFICIAL = {
	["wrapper bytes"] = "7006E6D4917D1CD9D2EEFDCDFE8DE99AB6EE8242D5DA3B2D656B0FDEDE959B45",
	["library bytes"] = "A1E0626A5CE6F013033FDC7FE0FF74DFC242D72E98B3620BF328C82AF46775F6",
}

-- The official file system wrapper, whose closure starts on line 140.
local WRAPPER_HEAD = "local module, host, hs_fs_symlinkAttributes = ...\n" .. string.rep("\n", 138)
local WRAPPER = [[return function(...)
    local args = table.pack(...)
    if args[2] == "target" then
        return module.pathToAbsolute(args[1])
    else
        local ans = table.pack(hs_fs_symlinkAttributes(...))
        if ans.n == 1 and type(ans[1]) == "table" then
            ans[1].target = module.pathToAbsolute(args[1])
        end
        return table.unpack(ans)
    end
end]]

--- Makes a function that the runtime reports as native code.
--- @param body function Behavior of the port; it must not raise.
local function native(body)
	return coroutine.wrap(function(...)
		local arguments = table.pack(...)
		while true do
			arguments = table.pack(coroutine.yield(body(table.unpack(arguments, 1, arguments.n))))
		end
	end)
end
M.native = native

--- Loads the official wrapper, or a variant of it, over the given owners.
local function wrapper(world, module, raw)
	local spec = { head = WRAPPER_HEAD, body = WRAPPER, source = "@/runtime/fs.lua",
		environment = { table = table, type = type }, module = module, raw = raw }
	world.fault("wrapper", spec)
	return assert(load(spec.head .. spec.body, spec.source, "t", spec.environment))(spec.module, false, spec.raw)
end

local function join(world) return world.input.config .. "/scripts" end

--- Applies one rename to the owned folder.
local function rename(world, from, to)
	local input, state = world.input, world.state
	local scripts = join(world)
	local function over(target) assert(to == target, "unexpected target " .. to) end
	if from == input.retarget_link then over(input.bin .. "/python3"); state.python = "moved"
	elseif from == input.restore_link then over(input.bin .. "/python3"); state.python = "expected"
	elseif from == input.replacement_script then
		over(scripts .. "/" .. input.shell_name); state.replaced = true
	elseif from == scripts and to == input.absent_root then state.scripts = "absent"
	elseif from == input.absent_root then state.scripts = "real"
	elseif from == scripts and to == input.hidden_root then state.scripts = "hidden"
	elseif from == input.root_link then state.scripts = "link"
	elseif from == input.hidden_root then state.scripts = "real"
	else
		assert(from:sub(-8) == ".partial", "unexpected rename of " .. from)
		world.files[to], world.files[from] = world.files[from], nil
	end
	return true
end

--- Keeps one value behind an opaque text, as a native JSON codec would return it.
local function seal(world, value)
	world.sealed[#world.sealed + 1] = value
	return "packet-" .. #world.sealed
end

--- Lists the choices of the owned folder.
local function choices(world)
	local list = { { label = world.input.shell_name, provider = "shell" }, { label = "literal.bash", provider = "bash" },
		{ label = "literal.py", provider = "python" }, { label = "literal-tool", provider = "executable" } }
	for _, choice in ipairs(list) do choice.key = "key:" .. world.generation .. ":" .. choice.label end
	return list
end

--- Doubles the program provider adapter.
local function adapter(world)
	local owner = {}
	local function configured() return world.env.package.loaded["settings.engine.paths"].get_config_dir() end
	function owner.discover()
		local answer = world.fault("discover", configured())
		if answer ~= nil then return answer or nil end
		world.discovered = configured()
		if configured() == world.input.invalid_config then
			if world.input.invalid_native_name_rejected then return { choices = {}, truncated = false } end
			return nil
		end
		if world.state.scripts == "link" then return nil end
		if world.state.scripts == "absent" then return { choices = {}, truncated = false } end
		local list = choices(world)
		if world.scenario == "shim" then table.remove(list, 3) end
		return { choices = list, truncated = false,
			providers = { { id = "shell", available = true }, { id = "python", available = world.scenario ~= "shim" } } }
	end
	function owner.resolve(key, arguments)
		local answer = world.fault("resolve", key, arguments)
		if answer ~= nil then return answer or nil end
		local generation, label = key:match("^key:(%d+):(.*)$")
		-- Invalidation revokes every key handed out before it.
		if tonumber(generation) ~= world.generation then return nil end
		if configured() ~= world.discovered then return nil end
		if label == "literal.py" then
			if world.state.python ~= "expected" then return nil end
			return seal(world, { version = 1, executable = world.input.expected_python,
				arguments = { join(world) .. "/literal.py" } }), nil
		end
		if world.state.replaced then return nil end
		world.asked = arguments
		local all = { join(world) .. "/" .. world.input.shell_name }
		for _, argument in ipairs(arguments) do all[#all + 1] = argument end
		local value = { version = 1, executable = world.input.expected_sh, arguments = all }
		world.fault("scalar", value)
		return seal(world, value), nil
	end
	function owner.invalidate()
		local answer = world.fault("invalidate")
		if answer ~= nil then return answer end
		world.generation = world.generation + 1
		return true
	end
	return { create = function()
		world.fault("create", world.env.package.loaded["core.logger.engine.logger"])
		return owner
	end }
end

--- Doubles the bounded directory reader.
local function directories(world)
	return { collect_private = function(path, limit)
		local listing, reason
		if path == world.input.nonexistent then reason = "listing_refused"
		else
			local names = {}
			for index = 1, limit do names[index] = "entry-" .. index end
			listing = { names = names, truncated = true }
		end
		local answer = world.fault("listing", path, limit, listing)
		if answer then return table.unpack(answer, 1, 2) end
		return listing, reason
	end }
end

--- Builds the Hammerspoon namespace.
local function hammerspoon(world)
	local input = world.input
	local fs = {}
	fs.dir = native(function(path)
		local names = {}
		if path == "/dev/fd" then
			names = { ".", "..", "0", "1", "2" }
			world.fault("descriptors", names)
		end
		local index = 0
		return function() index = index + 1; return names[index] end
	end)
	fs.attributes = native(function(path)
		local answer = world.fault("attributes", path)
		if answer ~= nil then return answer or nil end
		if path == "/runtime/fs.lua" then return { mode = "file", dev = 1, ino = 2 } end
		if path == "/runtime/libfs.so" then return { mode = "file", dev = 1, ino = 3 } end
		if path == "/witness/link" then return { mode = "file", dev = 1, ino = 5 } end
		if path == "/usr/bin/python3" then return { mode = "file", permissions = "rwxr-xr-x" } end
	end)
	fs.pathToAbsolute = native(function() return "/witness/target" end)
	local raw = native(function(path)
		local answer = world.fault("raw", path)
		if answer then return table.unpack(answer) end
		if path == "/witness/link" then return { mode = "link", dev = 1, ino = 4 } end
		return nil
	end)
	fs.symlinkAttributes = wrapper(world, fs, raw)
	local hs = { fs = fs, processInfo = { processID = 77 } }
	hs.screen = { mainScreen = function() return not world.fault("screen") and {} or nil end }
	hs.json = {
		decode = function(text)
			if text == "input" then return input end
			return world.sealed[tonumber(text:match("^packet%-(%d+)$"))]
		end,
		encode = function(value) return seal(world, value) end,
	}
	hs.hash = {
		SHA256 = function(text) return "digest of " .. text end,
		new = function(kind)
			assert(kind == "SHA256", "unexpected digest kind")
			local context, taken = {}, nil
			function context.append(self, text) taken = text; return self end
			function context.finish(self) return self end
			-- Any bytes opening like an official file digest as that file.
			function context.value() return OFFICIAL[taken:sub(1, 13)] or "0" end
			return world.fault("context", context) or context
		end,
	}
	hs.timer = { doAfter = function(delay, callback) world.later = { delay = delay, callback = callback } end }
	return hs
end

--- Opens one file of the controlled world.
local function open(world, path, mode)
	assert(mode == "rb" or mode == "wb", "invalid native file mode")
	if world.fault("open", path, mode) then return nil end
	local handle = {}
	function handle.read(_, format)
		assert(format == "*a" or format == "a" or math.type(format) == "integer", "invalid native read format")
		if world.fault("read", path) then return nil end
		local content = world.fault("content", path) or (path == "/runtime/fs.lua" and "wrapper bytes")
			or (path == "/runtime/libfs.so" and "library bytes") or path
		if math.type(format) == "integer" then content = content:sub(1, format) end
		return content
	end
	function handle.write(_, text)
		if world.fault("write", path) then return nil end
		world.files[path] = text
		return handle
	end
	function handle.close()
		if world.fault("close", path) then return nil end
		return true
	end
	return handle
end

local function defaults()
	return { source_root = "/frozen", config = "/own/config", invalid_config = "/own/invalid",
		other_config = "/own/other", expected_sh = "/bin/sh", expected_python = "/own/bin/python3",
		expected_path = "/usr/bin:/bin", shell_name = "literal été.sh", bin = "/own/bin",
		retarget_link = "/own/retarget", restore_link = "/own/restore", replacement_script = "/own/replacement",
		absent_root = "/own/absent", hidden_root = "/own/hidden", root_link = "/own/rootlink",
		bounded = "/own/bounded", nonexistent = "/own/none", invalid_native_name_rejected = false,
		source_hashes = { ["one.lua"] = "digest of /frozen/one.lua" }, diagnostic_source_hashes = { one = "d" },
		diagnostic_facts = "/own/facts.json", receipt = "/own/receipt.json", source_sha = "sha-1",
		nonce = "nonce-1", scenario = "full",
		runtime_origin = { script = { path = "/runtime/fs.lua", dev = 1, ino = 2,
			sha256 = OFFICIAL["wrapper bytes"]:lower() },
			native = { path = "/runtime/libfs.so", dev = 1, ino = 3, sha256 = OFFICIAL["library bytes"]:lower() } },
		runtime_link_witness = { link = "/witness/link", target = "/witness/target",
			link_identity = { dev = 1, ino = 4 }, target_identity = { dev = 1, ino = 5 } } }
end

--- Runs one actual fixture file against a controlled world.
--- @param script string "fixture" or "fixture_shim".
--- @param faults table|nil Named hooks changing one answer.
--- @return table world Published files, decoded packets and the exit port.
function M.run(script, faults)
	local world = { faults = faults or {}, files = {}, sealed = {}, input = defaults(),
		scenario = script == "fixture_shim" and "shim" or "full",
		state = { python = "expected", replaced = false, scripts = "real" }, requires = {}, generation = 1 }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook then return hook(world, ...) end
	end
	world.fault("input", world.input)
	local env = setmetatable({ __INPUT_JSON__ = "input", _VERSION = "Lua 5.4" }, { __index = _G })
	world.env, env._G = env, env
	env.hs = hammerspoon(world)
	env.io = { open = native(function(path, mode) return open(world, path, mode) end) }
	env.os = setmetatable({
		rename = function(from, to)
			local answer = world.fault("rename", from, to)
			if answer ~= nil then return answer end
			return rename(world, from, to)
		end,
		remove = function(path)
			local answer = world.fault("remove", path)
			if answer ~= nil then return answer end
			assert(path == join(world) and world.state.scripts == "link", "unexpected removal of " .. path)
			return true
		end,
		getenv = function(name)
			assert(name == "PATH", "unexpected variable " .. name)
			return world.fault("path") or world.input.expected_path
		end,
		exit = function(code) world.exit = code end,
	}, { __index = os })
	env.package = { path = "kept", cpath = "kept-c", loaded = {},
		searchpath = function(name, cpath)
			assert(name == "hs.libfs" and cpath == "kept-c", "unexpected library search")
			return world.fault("search") or "/runtime/libfs.so"
		end }
	env.package.loaded["hs.fs"], env.package.loaded["hs.libfs"] = env.hs.fs, env.hs.fs
	world.fault("environment", env)
	env.require = function(name)
		world.requires[#world.requires + 1] = name
		if name == "core.timing.engine.timings" then
			return { count = function(section, key)
				world.bound = { section, key }
				env.package.loaded["core.logger.engine.logger"].info("bound")
			end }
		end
		if name == "core.process.adapters.program_providers" then return adapter(world) end
		assert(name == "core.fs.engine.dir", "unexpected module " .. name)
		return directories(world)
	end
	assert(loadfile(FOLDER .. script .. ".lua", "t", env))()
	return world
end

--- Decodes one published packet.
function M.published(world, path)
	local text = world.files[path]
	return text and world.env.hs.json.decode(text)
end

return M
