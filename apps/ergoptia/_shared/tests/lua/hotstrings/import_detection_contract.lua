--- _shared/tests/lua/hotstrings/import_detection_contract.lua

--- Finding the installed import sources: the shared module replays the cases of
--- _shared/tests/corpus/import_detection/cases.json for one driver's OS over the
--- shipped catalogue, touches nothing but the paths it names, and never lets a
--- failure or a tool's name out.
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Detection = require("hotstrings.engine.catalogue.import_detection")
local NativePath = require("core.fs.engine.native_path")
local source = debug.getinfo(1, "S").source:gsub("^@", "")
local shared = NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(source)))))))

local function read(relative)
	local handle = assert(io.open(shared .. "/" .. relative, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- The file ports of a computer where only `paths` exist.
local function computer(env, paths)
	local ports = { probes = 0, lists = 0 }
	ports.getenv = function(name) return env[name] end
	ports.exists = function(path)
		ports.probes = ports.probes + 1
		for _, known in ipairs(paths) do
			if known == path or known:sub(1, #path + 1) == path .. "/" then return true end
		end
		return false
	end
	ports.list = function(folder)
		ports.lists = ports.lists + 1
		local names = {}
		for _, known in ipairs(paths) do
			if known:sub(1, #folder + 1) == folder .. "/" then
				names[#names + 1] = known:sub(#folder + 2):match("^[^/]+")
			end
		end
		return names
	end
	ports.read_shared = read
	return ports
end

local catalogue = assert(Json.decode(read(Detection.CATALOGUE)))

--- Replays the corpus of one system.
--- @param helpers table The driver's test helpers.
--- @param system string
local function replay_corpus(helpers, system)
	local replayed = 0
	for _, case in ipairs(assert(Json.decode(read("tests/corpus/import_detection/cases.json"))).cases) do
		if case.system == system then
			replayed = replayed + 1
			helpers.it("(import-detection) " .. case.id, function()
				helpers.assert_eq(Detection.detect(catalogue, system, computer(case.env, case.paths)), case.expected)
			end)
		end
	end
	assert(replayed > 0, "the corpus must hold cases of " .. system)
end

--- What the look-up may touch, and what it may say.
--- @param helpers table The driver's test helpers.
--- @param system string
local function bounds(helpers, system)
	helpers.it("(import-detection) probes each catalogue location once and lists only pattern folders", function()
		local locations, patterns = 0, 0
		for _, row in ipairs(catalogue.sources) do
			for _, location in ipairs(row.locations[system] or {}) do
				locations = locations + 1
				if location.segments[#location.segments]:sub(-1) == "*" then patterns = patterns + 1 end
			end
		end
		local ports = computer({ HOME = "/home/ana" }, {})
		Detection.detect(catalogue, system, ports)
		helpers.assert_eq(ports.probes, locations)
		helpers.assert_eq(ports.lists, 0, "a folder that does not exist is never listed")
		assert(patterns > 0, "the catalogue still holds a pattern location")
	end)

	helpers.it("(import-detection) stops at the listing bound", function()
		local folder
		for _, row in ipairs(catalogue.sources) do
			for _, location in ipairs(row.locations[system] or {}) do
				if location.segments[#location.segments]:sub(-1) == "*" then folder = row.id end
			end
		end
		local ports = computer({ HOME = "/home/ana" }, {})
		ports.exists = function() return true end
		ports.list = function()
			local names = {}
			for index = 1, Detection.MAX_LISTED do names[index] = "other" .. index end
			names[#names + 1] = "acor_fr-FR.dat"
			return names
		end
		for _, entry in ipairs(Detection.detect(catalogue, system, ports)) do
			assert(entry.id ~= folder, "a match past the bound is not looked for")
		end
	end)

	helpers.it("(import-detection) answers none and logs when the look-up fails", function()
		local errors, original = 0, Logger.error
		Logger.error = function() errors = errors + 1 end
		local ok, detail = pcall(function()
			for _, broken in ipairs({
				{ read_shared = function() return nil end },
				{ read_shared = function() return "not json" end },
				{ read_shared = read, getenv = function() error("no environment") end },
			}) do
				helpers.assert_eq(Json.encode(Detection.payload(system, broken)), "[]")
			end
		end)
		Logger.error = original
		if not ok then error(detail, 0) end
		helpers.assert_eq(errors, 3)
	end)

	helpers.it("(import-detection) logs a count, never a tool or a path", function()
		local lines, saved = {}, {}
		for _, level in ipairs({ "info", "debug", "warn", "error", "start", "success", "trace", "done" }) do
			saved[level] = Logger[level]
			Logger[level] = function(_, template, ...) lines[#lines + 1] = string.format(template, ...) end
		end
		local everything = {}
		local ports = computer({ HOME = "/home/ana" }, {})
		ports.exists = function(path) everything[#everything + 1] = path; return true end
		local ok, found = pcall(Detection.payload, system, ports)
		for level, original in pairs(saved) do Logger[level] = original end
		if not ok then error(found, 0) end
		assert(#found > 0 and #everything > 0, "the case must find tools")
		helpers.assert_eq(#lines, 1)
		assert(lines[1]:find(tostring(#found), 1, true), "the count is logged")
		for _, entry in ipairs(found) do
			assert(not lines[1]:find(entry.id, 1, true) and not lines[1]:find(entry.path, 1, true),
				"the log names no tool and no folder")
		end
	end)
end

--- Registers the contract for one driver.
--- @param helpers table The driver's test helpers.
--- @param system string "linux" or "macos".
return function(helpers, system)
	replay_corpus(helpers, system)
	bounds(helpers, system)
end
