--- common/tests/lua/dictionary/word_owner_fixture.lua

--- ==============================================================================
--- MODULE: Words Owner Fixture (Shared)
--- DESCRIPTION:
--- A private copy of dictionary/engine/word_owner.lua over a recorded engine,
--- disk and loop, which the owner contracts share: every call to the engine is
--- recorded, a load is made of world.slices pauses, and the files of the words
--- and of the next-word models each answer for their own kind.
--- ==============================================================================

local Recorder = require("tests.lua.dictionary.recorder")
local Packed = require("dictionary.engine.words.packed")

local M = {}

local OWNER = "dictionary.engine.word_owner"
M.LEARNED = "/private/learned.txt"
local LEARNED = M.LEARNED
M.INITIALIZED = "success dictionary.words Words in context initialized (2 learned word(s))."

--- The engine double: every call recorded, a load made of world.slices pauses.
local function service_double(world)
	local service = {}
	for _, name in ipairs({ "remove_language", "set_languages", "set_keys", "learn", "keep", "correct", "suggest",
		"remove_model", "prepare_next" }) do
		service[name] = function(_, ...)
			world.calls[#world.calls + 1] = { name, ... }
			return world[name]
		end
	end
	function service.learned() return { "a", "b" } end
	function service.engine_now() return world.engine end
	function service.save() return "learned words" end
	function service.add_packed(_, code, text, step)
		world.calls[#world.calls + 1] = { "add_packed", code, text }
		for _ = 1, world.slices do step() end
		if world.load_failure then error(world.load_failure, 0) end
	end
	function service.add_model(_, code, bytes, step)
		world.calls[#world.calls + 1] = { "add_model", code, bytes }
		for _ = 1, world.slices do step() end
		if world.model_refusal then return nil, world.model_refusal end
		return true
	end
	return service
end

--- A private copy of the owner and the world it acts on, not initialized.
function M.new_owner()
	local logger, lines = Recorder.logger()
	local world = { lines = lines, calls = {}, deferred = {}, stored = {}, synced = {}, models = {}, models_synced = {},
		written = {}, write_answer = true,
		slices = 0, clock = 1000, layout = "azerty", files = {
			["/shared/word_keyboards.json"] = "keyboards", ["/shared/charset.txt"] = "charset", ["/shared/context.toml"] = "rules",
			[LEARNED] = "saved" } }
	local owner = Recorder.with_modules({
		[OWNER] = false, ["core.logger.engine.shim"] = logger,
		["dictionary.engine.words.service"] = { new = function(given) world.given = given; return service_double(world) end },
		["dictionary.engine.words.data.keys"] = { of_rows = function(rows) return { keys_of = rows } end },
	}, function() return require(OWNER) end)
	world.ports = {
		shared_dir = "/shared", learned_path = LEARNED,
		read = function(path) return world.files[assert(path, "a path to read")] end,
		write = function(path, text) world.written[#world.written + 1] = { path, text }; return world.write_answer end,
		decode_json = function(text) return { layouts = { azerty = text .. " azerty", qwerty = text .. " qwerty" } } end,
		defer = function(fn) world.deferred[#world.deferred + 1] = fn end,
		now_ms = function() world.clock = world.clock + 7; return world.clock end,
		keyboard = function() return world.layout end,
		-- The words, then the next-word models, each with its own files.
		files = function(arrived, kind)
			local words = kind == Packed.WORDS
			if not words and kind ~= Packed.MODELS then error("not a kind of packed.lua") end
			world[words and "arrived" or "model_arrived"] = arrived
			local stored, synced = world[words and "stored" or "models"], world[words and "synced" or "models_synced"]
			return {
				stored = function(_, code) return stored[code] end,
				sync = function(_, codes) synced[#synced + 1] = codes end,
			}
		end,
	}
	return owner, world
end

--- An initialized owner; `codes` have their words on this computer.
function M.initialized(codes)
	local owner, world = M.new_owner()
	for _, code in ipairs(codes or {}) do
		world.stored[code] = "/words/" .. code
		world.files["/words/" .. code] = code .. " words"
	end
	owner.init(world.ports)
	Recorder.take(world.lines)
	return owner, world
end

--- Runs the loop turns asked for, those they ask for included.
function M.run_loop(world)
	while #world.deferred > 0 do table.remove(world.deferred, 1)() end
end

--- The calls of one name, in order.
function M.calls_of(world, name)
	local out = {}
	for _, call in ipairs(world.calls) do
		if call[1] == name then out[#out + 1] = { (table.unpack or unpack)(call, 2) } end
	end
	return out
end

return M
