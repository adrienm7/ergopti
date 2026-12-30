--- tests/unit/keyboard/layers/test_nav_layer_proof_functions.lua

--- ==============================================================================
--- MODULE: Navigation Layer Proof And Its Reading Functions
--- DESCRIPTION:
--- The proof of a loaded layer holds only while the module, its file reader, its
--- decoders and the shared loader are the ones it was built with. A replaced one
--- still loads the layer, but nothing vouches for the result.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sources = require("tests.unit.keyboard.layers.nav_sources")

local BINDINGS = { 'KeyJ = "up"' }
local KEY_J = 36

--- Private copies of the four modules the layer reads through, so that a case
--- can break them without touching the driver's own.
local function private_modules()
	local doubles = {}
	for _, name in pairs(Sources.PORTS) do doubles[name] = Sources.copy_of(name) end
	return doubles
end

--- Every function whose replacement withdraws the proof.
local function each_function(source, doubles, visit)
	for name, functions in pairs({ [Sources.PORTS.writer] = { "read_classified" }, [Sources.PORTS.json] = { "decode" },
		[Sources.PORTS.toml] = { "decode" },
		[Sources.PORTS.layers] = { "load_context", "load_user_file", "user_file_path", "new_context", "load", "error_signature" },
		[Sources.MODULE] = { "load", "compile", "capture_source_observation" } }) do
		for _, field in ipairs(functions) do visit(doubles[name] or source.nav, field, name .. "." .. field) end
	end
end

helpers.describe("navigation layer proof whose reading functions change", function()
	helpers.it("fails while any of its functions or modules is another one", function()
		local doubles = private_modules()
		Sources.with_folder({ doubles = doubles }, function(source)
			source.bind(BINDINGS)
			local map, observation = source.load()
			local capture = source.nav.capture_source_observation
			local proof = source.proof(map, observation)
			local function check(label)
				local again = capture(map, observation, source.shared_root, source.config_dir)
				helpers.assert_eq({ proof.sealed(), proof.current(), again == nil }, { false, false, true }, label)
			end
			helpers.assert_true(proof.current())
			each_function(source, doubles, function(owner, field, label)
				local original = owner[field]
				owner[field] = function(...) return original(...) end
				check(label .. " replaced")
				owner[field] = nil
				check(label .. " removed")
				owner[field] = original
				helpers.assert_true(proof.current(), label .. " put back")
			end)
			for _, name in ipairs({ Sources.MODULE, Sources.PORTS.writer, Sources.PORTS.json, Sources.PORTS.toml, Sources.PORTS.layers }) do
				local loaded = package.loaded[name]
				package.loaded[name] = Sources.copy_of(name)
				check(name .. " loaded again")
				package.loaded[name] = loaded
				setmetatable(loaded, {})
				check(name .. " with a metatable")
				setmetatable(loaded, nil)
				helpers.assert_true(proof.current(), name .. " put back")
			end
		end)
	end)
	helpers.it("still loads through a replaced function, without vouching for the layer", function()
		local used = { ["read_classified"] = true, ["decode"] = true, ["load_context"] = true, ["load_user_file"] = true, ["compile"] = true }
		local doubles = private_modules()
		Sources.with_folder({ doubles = doubles }, function(source)
			source.bind(BINDINGS)
			local load = source.nav.load
			each_function(source, doubles, function(owner, field, label)
				local original, calls = owner[field], 0
				owner[field] = function(...)
					calls = calls + 1
					return original(...)
				end
				local map, observation = load({ shared_root = source.shared_root, config_dir = source.config_dir })
				owner[field] = original
				helpers.assert_true(map[KEY_J] ~= nil, label .. ": the layer loads")
				helpers.assert_eq(observation, nil, label .. ": nothing vouches for it")
				helpers.assert_eq(calls > 0, used[field] == true, label .. ": the function in place is the one that runs")
			end)
			local _, observation = source.load()
			helpers.assert_true(observation ~= nil, "the original functions are proven again")
		end)
	end)
	helpers.it("never vouches when the shared loader lacks a function from the start", function()
		local layers = Sources.copy_of(Sources.PORTS.layers)
		layers.new_context = nil
		Sources.with_folder({ doubles = { [Sources.PORTS.layers] = layers } }, function(source)
			source.bind(BINDINGS)
			local map, observation = source.load()
			helpers.assert_true(map[KEY_J] ~= nil)
			helpers.assert_eq(observation, nil)
		end)
	end)
end)




--- Layers the driver's own compiler never builds.
local function foreign_layers()
	local function chord() return { mods = {}, keys = { 102 } } end
	local inside_row, inside_list, inside_chord, inside_codes = {}, {}, chord(), chord()
	inside_row.chords = inside_row
	inside_list[1] = inside_list
	inside_chord.mods = inside_chord
	inside_codes.keys[1] = inside_codes.keys
	local inside_map = {}
	inside_map[KEY_J] = inside_map
	return {
		["a layer inside itself"] = inside_map, ["a row inside itself"] = { [KEY_J] = inside_row },
		["a chord list inside itself"] = { [KEY_J] = { chords = inside_list } },
		["a chord inside itself"] = { [KEY_J] = { chords = { inside_chord } } }, ["a code list inside itself"] = { [KEY_J] = inside_codes },
		["a layer that refuses to be listed"] = setmetatable({}, { __pairs = function() error("PRIVATE LISTING") end }),
		["a row with a metatable"] = { [KEY_J] = setmetatable(chord(), { __pairs = function() error("PRIVATE LISTING") end }) },
		["a named key"] = { KeyJ = chord() }, ["a number as a row"] = { [KEY_J] = 5 }, ["text as a row"] = { [KEY_J] = "none" },
		["a number as a chord list"] = { [KEY_J] = { chords = 5 } }, ["a named chord"] = { [KEY_J] = { chords = { first = chord() } } },
		["a number as a chord"] = { [KEY_J] = { chords = { 5 } } }, ["a number as a code list"] = { [KEY_J] = { mods = 5, keys = {} } },
		["a named code"] = { [KEY_J] = { mods = { ctrl = 29 }, keys = {} } }, ["a textual code"] = { [KEY_J] = { mods = {}, keys = { "102" } } },
		["a table as a code"] = { [KEY_J] = { mods = {}, keys = { {} } } }, ["a textual count"] = { [KEY_J] = { repeat_count = "3" } },
		["a count beside chords"] = { [KEY_J] = { repeat_count = 3, chords = { chord() } } },
		["a textual flag"] = { [KEY_J] = { chords = { chord() }, counted = "yes" } }, ["a layer that is a number"] = 5,
		["an empty row"] = { [KEY_J] = {} }, ["an unknown field"] = { [KEY_J] = { speed = {} } },
		["an empty chord list"] = { [KEY_J] = { chords = {} } }, ["a hole"] = { [KEY_J] = { mods = {}, keys = { [3] = 102 } } },
	}
end

helpers.describe("navigation layer built by a replaced compiler", function()
	helpers.it("is handed over whatever its shape, and nothing vouches for it", function()
		for label, built in pairs(foreign_layers()) do
			Sources.with_folder(nil, function(source)
				source.bind(BINDINGS)
				source.nav.compile = function() return built end
				local map, observation = source.load()
				helpers.assert_true(rawequal(map, built), label .. ": the load still answers")
				helpers.assert_eq(observation, nil, label .. ": nothing vouches for it")
			end)
		end
	end)
end)




--- Loads once while `swap` replaces the JSON decoder and `restore` puts it back.
local function load_with_a_visit(prepare)
	local doubles = private_modules()
	local json = doubles[Sources.PORTS.json]
	local original = json.decode
	local function swap() json.decode = function(...) return original(...) end end
	local function restore() json.decode = original end
	prepare(doubles, swap, restore)
	local vouched
	Sources.with_folder({ doubles = doubles }, function(source)
		source.bind(BINDINGS)
		local map, observation = source.load()
		helpers.assert_true(map[KEY_J] ~= nil)
		restore()
		vouched = observation ~= nil
	end)
	return vouched
end

helpers.describe("navigation layer proof whose functions change for a moment", function()
	helpers.it("notices a function replaced for the time of one read", function()
		local function visit(during)
			return load_with_a_visit(function(doubles, swap, restore)
				local writer, layers = doubles[Sources.PORTS.writer], doubles[Sources.PORTS.layers]
				local read, load_context = writer.read_classified, layers.load_context
				writer.read_classified = function(path)
					-- The registry and the vocabulary only: the visit is over before
					-- the user's file is read.
					if during and path:sub(-12) ~= "/layers.toml" then swap() end
					return read(path)
				end
				layers.load_context = function(opts)
					local read_file = opts.read_file
					opts.read_file = function(path)
						local text = read_file(path)
						restore()
						return text
					end
					return load_context(opts)
				end
			end)
		end
		helpers.assert_eq(visit(false), true, "nothing was replaced")
		helpers.assert_eq(visit(true), false, "the decoder was replaced while a file was read")
	end)
	helpers.it("notices a function put back just as the read starts", function()
		local function visit(loader, during)
			return load_with_a_visit(function(doubles, swap, restore)
				local writer, layers = doubles[Sources.PORTS.writer], doubles[Sources.PORTS.layers]
				local read, load = writer.read_classified, layers[loader]
				writer.read_classified = function(path)
					restore()
					return read(path)
				end
				layers[loader] = function(opts)
					local read_file = opts.read_file
					opts.read_file = function(path)
						if during then swap() end
						return read_file(path)
					end
					return load(opts)
				end
			end)
		end
		for _, loader in ipairs({ "load_context", "load_user_file" }) do
			helpers.assert_eq(visit(loader, false), true, loader .. ": nothing was replaced")
			helpers.assert_eq(visit(loader, true), false, loader .. ": the decoder was replaced when the read was asked")
		end
	end)
	helpers.it("notices a function replaced once the layer is compiled", function()
		local function visit(late)
			return load_with_a_visit(function(doubles, swap)
				local layers = doubles[Sources.PORTS.layers]
				local load_user_file = layers.load_user_file
				layers.load_user_file = function(opts)
					local result = load_user_file(opts)
					result.written = setmetatable({}, { __index = function() if late then swap() end end })
					return result
				end
			end)
		end
		helpers.assert_eq(visit(false), true)
		helpers.assert_eq(visit(true), false)
	end)
end)




helpers.describe("navigation layer proof of a file that was not really read", function()
	--- Loads through a shared loader that hides the failure of the user's file.
	local function vouches(content, status, path)
		local doubles = private_modules()
		local writer, layers = doubles[Sources.PORTS.writer], doubles[Sources.PORTS.layers]
		local read = writer.read_classified
		writer.read_classified = function(target)
			if tostring(target):sub(-12) == "/layers.toml" then return content, status end
			return read(target)
		end
		layers.load_user_file = function(opts)
			local target = path or opts.config_dir .. "/layers.toml"
			pcall(opts.read_file, target)
			return { path = target, errors = {}, layers = {}, written = {} }
		end
		local vouched
		Sources.with_folder({ doubles = doubles }, function(source)
			local _, observation = source.load()
			vouched = observation ~= nil
		end)
		return vouched
	end
	helpers.it("vouches for read bytes and for a proven absence only", function()
		helpers.assert_eq(vouches("", "ok"), true)
		helpers.assert_eq(vouches(nil, "absent"), true)
		for label, case in pairs({ ["a refused read"] = { nil, "error" }, ["bytes of a refused read"] = { "", "error" },
			["bytes of an absent file"] = { "", "absent" }, ["a read without bytes"] = { nil, "ok" }, ["a read of a number"] = { 7, "ok" } }) do
			helpers.assert_eq(vouches(case[1], case[2]), false, label)
		end
	end)
	helpers.it("vouches for no file whose path is not text", function()
		local path = setmetatable({}, { __tostring = function() return "/controlled/layers.toml" end })
		helpers.assert_eq(vouches("", "ok", path), false)
	end)
end)
