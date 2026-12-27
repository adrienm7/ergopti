--- tests/unit/keyboard/layers/test_nav_layer_source_proof.lua

--- ==============================================================================
--- MODULE: Navigation Layer Proof Of Its Files
--- DESCRIPTION:
--- A loaded layer comes with a proof that it is still what the files said. The
--- tap-hold engine relies on it before it reserves a key, so the proof must fail
--- as soon as the layer, one of its files or one of the functions that read them
--- is no longer the original.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sources = require("tests.unit.keyboard.layers.nav_sources")

local BINDINGS = { 'KeyJ = "keystroke:primary+Home,End"', 'KeyK = "up"', 'KeyL = "none"', 'WheelUp = "repeat_count:3"' }
local KEY_J, KEY_K, KEY_L, WHEEL_UP = 36, 37, 38, require("platform.input.event").wheel_layer_code("vertical", 1)

--- Loads resolutions the shared loader would hand over, and says whether the
--- module vouches for the layer they give.
local function vouches(resolutions, keys, brightness)
	local layers = Sources.copy_of(Sources.PORTS.layers)
	local load_user_file, load_context = layers.load_user_file, layers.load_context
	layers.load_context = function(opts)
		local context = load_context(opts)
		for name, code in pairs(keys or {}) do context.registry.keys[name].evdev = code end
		return context
	end
	layers.load_user_file = function(opts)
		local result = load_user_file(opts)
		result.layers.nav = resolutions
		return result
	end
	local doubles = { [Sources.PORTS.layers] = layers }
	if brightness then
		doubles[Sources.BRIGHTNESS] = { load = function() return { actions = { up = { linux_code = brightness } } } end }
	end
	local answer
	Sources.with_folder({ doubles = doubles }, function(source)
		local map, observation = source.load()
		answer = observation ~= nil
		if answer then helpers.assert_true(source.proof(map, observation).current()) end
	end)
	return answer
end

helpers.describe("navigation layer proof at load", function()
	local HOME = { kind = "keystroke", chords = { { mods = {}, key = "Home" } } }
	local CTRL_HOME = { kind = "keystroke", chords = { { mods = { "ctrl", "alt" }, key = "Home" }, { mods = {}, key = "End" } } }
	local function count(value) return { kind = "repeat_count", count = value } end
	local function call() return { kind = "call", handler = "up" } end
	helpers.it("vouches for every layer the engine can run", function()
		for label, case in pairs({
			["an empty layer"] = { {} }, ["one chord"] = { { KeyJ = HOME } }, ["two chords"] = { { KeyJ = CTRL_HOME, KeyK = HOME } },
			["a counted chord"] = { { KeyJ = { kind = "keystroke", chords = HOME.chords, repeatable = true } } },
			["the first count"] = { { KeyJ = count(1) } }, ["a larger count"] = { { KeyJ = count(12), KeyK = HOME } },
			["a swallowed key"] = { { KeyJ = { kind = "none" } } }, ["a brightness key"] = { { KeyJ = call() }, nil, 225 },
			["the code zero"] = { { KeyJ = HOME }, { KeyJ = 0, Home = 0 } },
		}) do helpers.assert_eq(vouches(unpack(case, 1, 3)), true, label) end
	end)
	helpers.it("never vouches for a code or a count that is no whole number in range", function()
		local not_a_number = 0 / 0
		for label, value in pairs({ ["a fraction"] = 36.5, ["a negative number"] = -1, ["infinity"] = math.huge,
			["minus infinity"] = -math.huge }) do
			helpers.assert_eq(vouches({ KeyJ = HOME }, { KeyJ = value }), false, label .. " as the bound key")
			helpers.assert_eq(vouches({ KeyJ = HOME }, { Home = value }), false, label .. " as the sent key")
			helpers.assert_eq(vouches({ KeyJ = CTRL_HOME }, { AltLeft = value }), false, label .. " as a modifier")
			helpers.assert_eq(vouches({ KeyJ = count(value) }), false, label .. " as a count")
			helpers.assert_eq(vouches({ KeyJ = call() }, nil, value), false, label .. " as a brightness key")
		end
		helpers.assert_eq(vouches({ KeyJ = HOME }, { Home = not_a_number }), false)
		helpers.assert_eq(vouches({ KeyJ = count(not_a_number) }), false)
		for _, value in ipairs({ 0, 0.5, 1.5, "3", true, {} }) do
			helpers.assert_eq(vouches({ KeyJ = count(value) }), false, "the count " .. tostring(value))
			helpers.assert_eq(vouches({ KeyJ = HOME, KeyK = count(value), KeyL = HOME }), false, "the count between two keys")
		end
		helpers.assert_eq(vouches({ KeyJ = count(nil) }), false, "no count")
		for _, value in ipairs({ "225", true, {} }) do
			helpers.assert_eq(vouches({ KeyJ = call() }, nil, value), false, "the brightness code " .. tostring(value))
		end
	end)
	helpers.it("never vouches for a load whose folders or files are not the ones it was asked", function()
		local function path_like(path) return setmetatable({}, { __tostring = function() return path end }) end
		Sources.with_folder(nil, function(source)
			source.bind(BINDINGS)
			for _, name in ipairs({ "shared_root", "config_dir" }) do
				local map, observation = source.load({ [name] = path_like(source[name]) })
				helpers.assert_true(map[KEY_K] ~= nil, "the layer itself loads")
				helpers.assert_eq(observation, nil, name .. " is no text")
			end
		end)
	end)
	--- The answer for a loader that treats its files another way than the driver's.
	local function loaded_with(change)
		local layers = Sources.copy_of(Sources.PORTS.layers)
		local load_user_file = layers.load_user_file
		layers.load_user_file = function(opts) return change(opts, load_user_file) end
		local bound, vouched
		Sources.with_folder({ doubles = { [Sources.PORTS.layers] = layers } }, function(source)
			source.bind(BINDINGS)
			local map, observation = source.load()
			bound, vouched = map[KEY_K] ~= nil, observation ~= nil
		end)
		return { bound, vouched }
	end
	helpers.it("never vouches for a loader that read another set of files", function()
		helpers.assert_eq(loaded_with(function(opts, load) return load(opts) end), { true, true })
		helpers.assert_eq(loaded_with(function(opts, load)
			local result = load(opts)
			result.path = result.path .. ".old"
			return result
		end), { true, false }, "another file is named")
		helpers.assert_eq(loaded_with(function(opts, load)
			opts.read_file(opts.config_dir .. "/layers.toml")
			return load(opts)
		end), { true, false }, "a file is read twice")
		helpers.assert_eq(loaded_with(function(opts)
			return { path = opts.config_dir .. "/layers.toml", errors = {}, written = {},
				layers = { nav = { KeyK = { kind = "none" } } } }
		end), { true, false }, "the file was not read")
	end)
end)




--- Loads the usual layer and hands over its proof.
local function proven(body, options)
	Sources.with_folder(options, function(source)
		source.bind(BINDINGS)
		local map, observation = source.load()
		local proof = source.proof(map, observation)
		helpers.assert_true(proof.sealed() and proof.current(), "the fresh layer is proven")
		body(source, proof, map, observation)
		helpers.assert_true(proof.sealed() and proof.current(), "the proof holds again once all is back")
	end)
end

helpers.describe("navigation layer proof after the load", function()
	helpers.it("is given only for the layer, the receipt and the folders of one load", function()
		proven(function(source, _, map, observation)
			local other_map, other = source.load()
			local capture, shared, config = source.nav.capture_source_observation, source.shared_root, source.config_dir
			helpers.assert_true(capture(other_map, other, shared, config) ~= nil)
			for label, case in pairs({ ["another layer"] = { other_map, observation, shared, config },
				["another receipt"] = { map, other, shared, config }, ["a made-up receipt"] = { map, {}, shared, config },
				["another shared folder"] = { map, observation, config, config },
				["another configuration folder"] = { map, observation, shared, shared } }) do
				helpers.assert_eq(capture(unpack(case)), nil, label)
			end
		end)
	end)
	helpers.it("fails when the receipt is written to", function()
		proven(function(source, proof, map, observation)
			observation.trusted = true
			helpers.assert_eq({ proof.sealed(), proof.current(), source.proof(map, observation) == nil }, { false, false, true })
			observation.trusted = nil
			setmetatable(observation, {})
			helpers.assert_eq({ proof.sealed(), source.proof(map, observation) == nil }, { false, true })
			setmetatable(observation, nil)
		end)
	end)
end)




helpers.describe("navigation layer proof of a changed layer or file", function()
	helpers.it("fails when anything in the loaded layer changed", function()
		proven(function(source, proof, map, observation)
			local first = map[KEY_J].chords[1]
			--- Changes one field, checks the proof, and puts the field back.
			local function changed(label, owner, key, value)
				local before = owner[key]
				owner[key] = value
				helpers.assert_eq({ proof.sealed(), proof.current(), source.proof(map, observation) == nil }, { false, false, true }, label)
				owner[key] = before
				helpers.assert_true(proof.sealed(), label .. ", put back")
			end
			changed("a key removed", map, KEY_L, nil)
			changed("a key added", map, 99, { mods = {}, keys = {} })
			changed("a key replaced by text", map, KEY_L, "none")
			changed("a sent key replaced", first.keys, 1, 103)
			changed("a sent key as text", first.keys, 1, "102")
			changed("a modifier removed", first.mods, 1, nil)
			changed("a modifier added", first.mods, 2, 42)
			changed("a chord removed", map[KEY_J].chords, 2, nil)
			changed("the repetition switched off", map[KEY_K], "counted", nil)
			changed("the repetition switched on", map[KEY_J], "counted", true)
			changed("another count", map[WHEEL_UP], "repeat_count", 4)
			changed("the layer inside itself", map, KEY_L, map)
			changed("a chord list inside itself", map[KEY_J].chords, 2, map[KEY_J].chords)
			changed("a list of codes inside itself", first.keys, 1, first.keys)
			changed("a list with a hole", first.keys, 3, 103)
			changed("an unknown field", map[KEY_L], "speed", 1)
			for label, owner in pairs({ layer = map, row = map[KEY_L], chord = first, codes = first.keys }) do
				setmetatable(owner, {})
				helpers.assert_eq(proof.sealed(), false, "a metatable on the " .. label)
				setmetatable(owner, nil)
			end
		end)
	end)
	helpers.it("fails while one of its files says something else", function()
		proven(function(source, proof)
			local shared = { [source.user_file] = Sources.HEADER .. table.concat(BINDINGS, "\n") .. "\n" }
			for _, name in ipairs({ Sources.REGISTRY, Sources.VOCABULARY }) do
				local file = assert(io.open(source.shared_root .. name, "rb"))
				shared[source.shared_root .. name] = file:read("*a")
				file:close()
			end
			local function put(path, text)
				local file = assert(io.open(path, "wb"))
				file:write(text)
				file:close()
			end
			for path, text in pairs(shared) do
				put(path, text .. "\n")
				helpers.assert_eq({ proof.current(), proof.sealed() }, { false, true }, "changed: " .. path)
				source.remove(path)
				helpers.assert_eq(proof.current(), false, "removed: " .. path)
				put(path, text)
				helpers.assert_true(proof.current(), "put back: " .. path)
			end
		end)
	end)
end)
