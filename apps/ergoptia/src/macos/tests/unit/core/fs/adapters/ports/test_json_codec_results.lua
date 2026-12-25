--- tests/unit/core/fs/adapters/ports/test_json_codec_results.lua

--- ==============================================================================
--- MODULE: JsonCodec Encode And File Results
--- DESCRIPTION:
--- Exact pairs of encode(), decode() and decode_file(). Callers trust the error
--- slot alone, since JSON null is a nil value: a lost or invented error turns a
--- broken file into an empty configuration.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local NO_VALUE = "native JSON decoder returned no value."

--- Loads the codec over one native hs.json, inside the in-memory world.
local function with_codec(json, scenario)
	World.with(function(world)
		package.loaded["core.fs.adapters.json_codec"] = nil
		scenario(require("core.fs.adapters.json_codec"), world)
	end, { modules = { "core.fs.adapters.json_codec" }, hs = { json = json } })
end


helpers.describe("JsonCodec.encode", function()
	helpers.it("passes the value through and returns the native text", function()
		local given = {}
		with_codec({ encode = function(...) given[#given + 1] = pack(...); return "text" end }, function(Codec, world)
			local value = { 1 }
			returns(pack(Codec.encode(value)), "text", nil)
			returns(pack(Codec.encode(false)), "text", nil)
			helpers.assert_eq({ rawequal(given[1][1], value), given[2] }, { true, pack(false) })
			returns(pack(Codec.encode(nil)), nil, "nil input")
			helpers.assert_eq({ #given, world.log }, { 2, {} })
		end)
	end)

	helpers.it("turns a native error into one logged reason", function()
		with_codec({ encode = function() error("cannot encode", 0) end }, function(Codec, world)
			returns(pack(Codec.encode({})), nil, "cannot encode")
			helpers.assert_eq({ world.levels(), world.log[1].scope }, { "error", "core.fs.adapters.json_codec" })
		end)
	end)
end)


helpers.describe("JsonCodec.decode", function()
	helpers.it("returns nil without an error for a JSON null only", function()
		with_codec({ decode = function() return nil end }, function(Codec, world)
			for _, text in ipairs({ "null", " null", "null ", "\t\r\n null \t\r\n" }) do
				returns(pack(Codec.decode(text)), nil, nil)
			end
			helpers.assert_eq(world.log, {})
			for index, text in ipairs({ "nul", "nullx", "xnull", "\"null\"", "null null", "{" }) do
				returns(pack(Codec.decode(text)), nil, NO_VALUE)
				helpers.assert_eq(#world.log, index)
			end
			helpers.assert_eq(world.log[1].level, "error")
		end)
	end)

	helpers.it("refuses an unusable input before the native decoder", function()
		with_codec({ decode = function() error("must not be asked") end }, function(Codec, world)
			for _, text in ipairs({ "", 5, false }) do
				returns(pack(Codec.decode(text)), nil, "empty or non-string input")
			end
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("reports a native error, and returns false and values as decoded", function()
		with_codec({ decode = function(text)
			if text == "raise" then error("bad json", 0) end
			if text == "false" then return false end
			return { text }
		end }, function(Codec, world)
			returns(pack(Codec.decode("raise")), nil, "bad json")
			helpers.assert_eq(world.levels(), "error")
			returns(pack(Codec.decode("false")), false, nil)
			returns(pack(Codec.decode("other")), { "other" }, nil)
			helpers.assert_eq(world.levels(), "error")
		end)
	end)
end)


helpers.describe("JsonCodec.decode_file", function()
	local function echo() return { decode = function(text) return { text } end } end

	helpers.it("decodes the raw bytes of the file and closes it", function()
		with_codec(echo(), function(Codec, world)
			world.file("/w/data.json", "{\r\n}")
			local modes = {}
			world.before.open = function(_, mode) modes[#modes + 1] = mode end
			returns(pack(Codec.decode_file("/w/data.json")), { "{\r\n}" }, nil)
			helpers.assert_eq(modes, { "rb" })
			world.file("/w/empty.json", "")
			returns(pack(Codec.decode_file("/w/empty.json")), nil, "empty or non-string input")
		end)
	end)

	helpers.it("reports a missing path or file", function()
		with_codec(echo(), function(Codec)
			for _, path in ipairs({ "", 5, false }) do
				returns(pack(Codec.decode_file(path)), nil, "path is required")
			end
			returns(pack(Codec.decode_file("/w/none.json")), nil, "/w/none.json: No such file or directory")
		end)
	end)
end)

return true
