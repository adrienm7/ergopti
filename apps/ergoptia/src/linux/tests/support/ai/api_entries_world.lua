--- tests/support/ai/api_entries_world.lua

--- ==============================================================================
--- MODULE: API Entries World
--- DESCRIPTION:
--- Loads ai/engine/settings/api_entries.lua over a real private file in a scratch
--- folder and over a fake secret service that numbers its references. The real
--- catalogues classify the providers; only the access-token prewarm is recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local RecordingLogger = require("tests.support.ai.engine.runtime.recording_logger")

local M = {}

local MODULE = "ai.engine.settings.api_entries"
local REMOTE = "ai.engine.api.api_remote"
local PREFIX = "secret-service:"

--- The clock second every case runs in, so entry ids are known.
M.NOW = 1700000000

--- The fake secret service, with the results the real owner gives.
--- @param world table
--- @return table store
local function token_store(world)
	local count = 0
	return {
		is_reference = function(stored) return type(stored) == "string" and stored:sub(1, #PREFIX) == PREFIX end,
		lookup_many = function(references)
			world.lookups[#world.lookups + 1] = references
			local tokens, reasons = {}, {}
			for _, reference in ipairs(references) do
				if world.lookup_refusal then reasons[reference] = world.lookup_refusal
				else tokens[reference], reasons[reference] = world.secrets[reference], not world.secrets[reference] and "absent" or nil end
			end
			return tokens, reasons
		end,
		store = function(id, token)
			world.stores[#world.stores + 1] = { id, token }
			if world.refuse_store and world.refuse_store(id) then return nil, "store refused" end
			count = count + 1
			local reference = PREFIX .. id .. "#" .. count
			world.secrets[reference] = token
			return reference
		end,
		clear = function(reference)
			world.cleared[#world.cleared + 1] = reference
			if world.refuse_clear then return false, "clear refused" end
			world.secrets[reference] = nil
			return true
		end,
	}
end

local _real_remote = nil

--- The shipped provider catalogue owner, loaded once.
--- @return table remote
local function real_remote()
	_real_remote = _real_remote or helpers.fresh_module(REMOTE)
	return _real_remote
end

--- The real provider catalogue with a recorded prewarm and, when a case asks,
--- its own publication receipt.
--- @param world table
--- @return table remote
local function remote_port(world)
	return setmetatable({
		prewarm_access = function(entry)
			world.prewarmed[#world.prewarmed + 1] = entry.id
			if world.on_prewarm then world.on_prewarm() end
		end,
		provider_config_receipt = function() return world.receipt or real_remote().provider_config_receipt() end,
	}, { __index = real_remote() })
end

--- Gives a world its file helpers.
--- @param world table
local function add_file_helpers(world)
	--- Reads a file of the scratch folder, nil when absent.
	function world.read(path)
		local handle = io.open(path or world.path, "rb")
		if not handle then return nil end
		local text = handle:read("*a")
		handle:close()
		return text
	end
	--- Replaces the entries file's bytes.
	function world.write(text, path)
		local handle = assert(io.open(path or world.path, "wb"))
		handle:write(text)
		handle:close()
	end
	--- Writes a file holding rows and the given root fields.
	function world.store(rows, root)
		local image = { version = 1, active_id = "", entries = Json.array(rows) }
		for key, value in pairs(root or {}) do image[key] = value end
		world.write(Json.encode(image))
	end
	--- The decoded entries file.
	function world.decoded() return Json.decode(assert(world.read(), "the entries file exists")) end
	--- The ids the file lists, in order.
	function world.stored_ids()
		local ids = {}
		for index, row in ipairs(world.decoded().entries) do ids[index] = row.id end
		return ids
	end
end

--- One complete stored row; `fields` replaces the usual values.
--- @param id string
--- @param fields table|nil
--- @return table row
function M.row(id, fields)
	local row = { id = id, provider = "cerebras", label = "label-" .. id, token = "key-" .. id, model = "model-" .. id, base_url = "" }
	for key, value in pairs(fields or {}) do row[key] = value end
	return row
end

--- Declares a case over an empty scratch folder and the installed doubles.
--- @param name string
--- @param body function Receives (world); world.open() loads the module.
function M.case(name, body)
	helpers.it(name, function()
		local folder = os.tmpname()
		os.remove(folder)
		local made = os.execute(helpers.program("mkdir") .. " -p '" .. folder .. "'")
		assert(made == true or made == 0, "the scratch folder was not created")
		local world = { folder = folder, path = folder .. "/api_keys.json", secrets = {}, lookups = {}, stores = {}, cleared = {},
			prewarmed = {}, reports = {} }
		add_file_helpers(world)
		local doubles = {
			["ai.engine.settings.api_token_store"] = token_store(world),
			["core.logger.engine.shim"] = RecordingLogger.attach(world),
			["settings.engine.migration.outdated"] = { report_in_file = function(path, entry, reason)
				world.reports[#world.reports + 1] = { path = path, name = entry, reason = reason }
			end },
			[REMOTE] = remote_port(world),
		}
		local saved, clock, rename, execute = {}, os.time, os.rename, os.execute
		--- Doubles a module until the case ends.
		function world.replace(module, double)
			if saved[module] == nil then saved[module] = package.loaded[module] or false end
			package.loaded[module] = double
		end
		for module, double in pairs(doubles) do world.replace(module, double) end
		os.time = function() return M.NOW end
		--- Loads the module as a new process would.
		function world.open()
			local entries = helpers.fresh_module(MODULE)
			entries._set_path_for_test(world.path)
			return entries
		end
		local ok, err = pcall(body, world)
		os.time, os.rename, os.execute = clock, rename, execute
		for module, original in pairs(saved) do package.loaded[module] = original or nil end
		os.execute(helpers.program("rm") .. " -rf '" .. folder .. "'")
		if not ok then error(err, 0) end
	end)
end

--- Fails unless the file, the memory and the secret service are as before `change`.
--- @param world table
--- @param entries table The loaded module.
--- @param change function
--- @return any ... What `change` returned.
function M.unchanged(world, entries, change)
	local function observe()
		local list = {}
		for index, entry in ipairs(entries.list()) do
			list[index] = { entry.id, entry.provider, entry.label, entry.token, entry.model, entry.base_url }
		end
		local active, secrets = entries.active(), {}
		for reference, token in pairs(world.secrets) do secrets[reference] = token end
		return { list = list, active = active and active.id or "", secrets = secrets, text = world.read() or "",
			staged = world.read(world.path .. ".tmp") or "" }
	end
	local before = observe()
	local results = { change() }
	helpers.assert_eq(observe(), before)
	return unpack(results, 1, 4)
end

return M
