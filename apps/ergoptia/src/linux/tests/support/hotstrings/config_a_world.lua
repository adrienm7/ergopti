--- tests/support/hotstrings/config_a_world.lua

--- ==============================================================================
--- MODULE: Hotstring Configuration World
--- DESCRIPTION:
--- Loads the Linux hotstring configuration owner over a private folder that holds
--- its config.toml, override file and personal sources, a catalogue the test
--- describes, an engine whose acknowledgements the test controls and a logger
--- that keeps every line, so each refusal can be read back with what it left.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("tests.support.hotstrings.files")
local ScratchPath = require("tests.lua.core.scratch_path")

local M = {}
M.read, M.write = Files.read, Files.write

local CONFIG = "hotstrings.engine.catalogue.config"
local LOADER = "hotstrings.engine.loader"
local WRITER = "core.text.engine.toml_codec.writer"
local SHELL = "core.process.adapters.shell_runner"
local LEVELS = { "trace", "debug", "info", "warn", "error", "start", "success", "done" }

--- Modules that must be loaded again inside a world and put back afterwards.
local RELOADED = {
	CONFIG, "hotstrings.engine.matcher.preferences", "settings.engine.migration.outdated",
}

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do out[key] = copy(item) end
	return setmetatable(out, getmetatable(value))
end

local function recording_logger(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(_, format, ...)
			w.logs[#w.logs + 1] = level .. " " .. tostring(format):format(...)
		end
	end
	return logger
end

--- How many logged lines of a level hold a literal fragment.
--- @param w table World.
--- @param level string
--- @param fragment string
--- @return number
function M.logged(w, level, fragment)
	local count = 0
	for _, line in ipairs(w.logs) do
		if line:sub(1, #level + 1) == level .. " " and line:find(fragment, 1, true) then count = count + 1 end
	end
	return count
end

--- An engine that counts its generations. `answers[n]` replaces the n-th
--- generation it reports after `script` was called; `load` replaces a load.
local function make_engine(w)
	local engine = { generation = 0, loads = 0, asked = 0, answers = {} }
	function engine.load_mappings(self, mappings)
		self.loads = self.loads + 1
		if self.load then return self.load(self, mappings) end
		self.generation, self.live = self.generation + 1, mappings
		return true
	end
	function engine.mapping_state(self)
		self.asked = self.asked + 1
		local answer = self.answers[self.asked]
		if type(answer) == "function" then answer = answer(self, w) end
		if answer ~= nil then return { generation = answer } end
		return { generation = self.generation }
	end
	--- Scripts the answers of the next generation reads.
	function engine.script(answers)
		engine.asked, engine.answers = 0, answers
	end
	return engine
end

local function loader_port(w)
	return {
		-- The real walk raises on a refused folder when completeness is required;
		-- an absent one is only an empty source where the caller allows it.
		find_toml_files = function(dir, _, require_complete, allow_absent_root)
			assert(type(dir) == "string", "a scan needs its folder")
			local refused = w.unlistable[dir]
			if refused and (refused ~= "absent" or allow_absent_root == false) then
				assert(not require_complete, "hotstring source enumeration refused: " .. refused)
				return {}, false
			end
			return copy(w.found[dir] or {}), true
		end,
		list_subdirs = function(dir) return w.subdirs[dir] or {} end,
		read_file = function(path) return Files.read(path) end,
		same_file = function(a, b) return w.same[a] == b end,
		unavailable_directories = function(dir, depth) return { dir = dir, depth = depth } end,
		load_catalogue = function(paths, options, ...)
			w.paths, w.options, w.inverse = paths, options, { ... }
			if w.catalogue_answer then return w.catalogue_answer end
			return { committed = true, errors = w.errors, source_receipt = w.receipt,
				categories = copy(w.categories), mappings = copy(w.mappings) }
		end,
		commit_source_snapshots = function(receipt)
			w.committed_receipts[#w.committed_receipts + 1] = receipt
			return w.refuse.receipt ~= true
		end,
	}
end

--- The real writer and shell, each of whose acknowledgements can be refused.
local function refusable(w, real, ports)
	local port = setmetatable({}, { __index = real })
	for name, key in pairs(ports) do
		port[name] = function(...)
			if w.on[key] then w.on[key](w, ...) end
			if w.refuse[key] then return false, "injected " .. key .. " refusal" end
			return real[name](...)
		end
	end
	return port
end

local function settings_paths(w)
	return setmetatable({
		config = function(name) return name and (w.dir .. "/" .. name) or w.dir end,
		default_config_dir = function() return w.dir .. "/.config" end,
	}, { __index = require("settings.engine.paths") })
end

local function shared_paths(w)
	local real = require("core.fs.engine.paths")
	return setmetatable({
		-- `w.roots = false` is a build that knows no extension folder.
		extension_roots = w.roots ~= false and function() return w.roots end,
		shared = function(path)
			if w.shared[path] == false then return nil end
			return w.shared[path] or real.shared(path)
		end,
	}, { __index = real })
end

--- Installs the ports, runs body, and restores every replaced module.
local function with_ports(w, body)
	local saved = {}
	local function install(name, value)
		saved[#saved + 1] = { name = name, value = package.loaded[name] }
		package.loaded[name] = value
	end
	for _, name in ipairs(RELOADED) do install(name, nil) end
	install("core.logger.engine.shim", recording_logger(w))
	install(LOADER, loader_port(w))
	install("settings.engine.paths", settings_paths(w))
	install("core.fs.engine.paths", shared_paths(w))
	install(WRITER, refusable(w, require(WRITER),
		{ prepare_batch = "prepare", publish_if_unchanged = "publish", batch_write = "write" }))
	install(SHELL, refusable(w, require(SHELL), { run = "shell" }))
	local ok, err = xpcall(body, debug.traceback)
	for index = #saved, 1, -1 do package.loaded[saved[index].name] = saved[index].value end
	if not ok then error(err, 0) end
end

--- Writes a file below the world's folder, creating its parents.
--- @param w table World.
--- @param relative string
--- @param content string
--- @return string path
function M.put(w, relative, content)
	local path = w.dir .. "/" .. relative
	assert(os.execute("mkdir -p '" .. path:match("^(.*)/") .. "'"))
	Files.write(path, content)
	return path
end

--- Initialises the owner over the world and publishes its catalogue.
--- @param w table World.
--- @return number count
--- @return boolean published
--- @return string|nil reason
function M.boot(w)
	helpers.assert_true(w.config.init(w.engine, w.hot, w.on_change), "the private choices must be readable")
	return w.config.load_all()
end

--- Runs body over a freshly loaded owner and a private folder.
--- @param body function body(world)
--- @param prepare function|nil prepare(world), before the owner is loaded.
function M.run(body, prepare)
	local dir = ScratchPath.new("config_a_world")
	local w = { dir = dir, hot = dir .. "/hotstrings", logs = {}, refuse = {}, on = {}, found = {},
		subdirs = {}, same = {}, unlistable = {}, roots = {}, shared = {}, errors = 0, committed_receipts = {}, changes = 0,
		categories = {}, mappings = {} }
	w.config_path = dir .. "/config.toml"
	w.override_path = dir .. "/hotstrings_overrides.toml"
	w.on_change = function() w.changes = w.changes + 1 end
	assert(os.execute("mkdir -p '" .. w.hot .. "'"))
	local ok, err = pcall(function()
		if prepare then prepare(w) end
		with_ports(w, function()
			w.engine = make_engine(w)
			w.config = require(CONFIG)
			body(w)
		end)
	end)
	os.execute("rm -rf '" .. dir .. "'")
	if not ok then error(err, 0) end
end

return M
