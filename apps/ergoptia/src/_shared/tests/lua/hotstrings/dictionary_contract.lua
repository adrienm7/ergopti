--- _shared/tests/lua/hotstrings/dictionary_contract.lua

--- The shared dictionary layer answers every vector of
--- _shared/tests/corpus/dictionary/dictionary_vectors.json against the shipped
--- dictionaries: the language policy, case and accent folding, corrections
--- and completions. The Windows port reads the same file.
return function(helpers)
	local Json = require("core.text.engine.json")
	local Codec = require("core.text.engine.toml_codec.codec")
	local Dictionary = require("dictionary.engine")
	local Charset = require("dictionary.engine.charset")
	local NativePath = require("core.fs.engine.native_path")
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	local shared = NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(source)))))))
	assert(shared, "the shared tree must enclose this contract")

	local function read(path)
		local handle = assert(io.open(path, "rb"), "missing " .. path)
		local text = handle:read("*a")
		handle:close()
		return text
	end

	local document = assert(Json.decode(read(shared .. "/tests/corpus/dictionary/dictionary_vectors.json")))
	assert(#document.correct > 0 and #document.complete > 0, "the vector corpus must not be empty")
	local data_dir = shared .. "/dictionary/data"
	local constants = Codec.decode(read(data_dir .. "/constants.toml"))
	local available = Dictionary.available_languages(data_dir, read)
	local engine = Dictionary.new({ data_dir = data_dir, languages = available, constants = constants,
		read_file = read })
	local charset = engine.charset

	local function list(value)
		return table.concat(value or {}, ",")
	end
	-- The decoder drops a null member, so an expected null reads as nil.
	local function null(value)
		return value
	end
	local function active(name)
		local setup = assert(document.setups[name], "unknown setup " .. tostring(name))
		return Dictionary.active_languages(setup.selected, setup.typed, available)
	end

	for index, vector in ipairs(document.active_languages) do
		helpers.it("dictionary languages vector " .. index, function()
			local result = Dictionary.active_languages(vector.selected, vector.typed, available)
			helpers.assert_eq(list(result.candidates), list(vector.candidates), "candidates")
			helpers.assert_eq(list(result.guards), list(vector.guards), "guards")
			helpers.assert_eq(result.autocorrect, vector.autocorrect, "autocorrect")
			helpers.assert_eq(result.reason, null(vector.reason), "reason")
		end)
	end

	for _, vector in ipairs(document.fold) do
		helpers.it("dictionary fold: " .. vector.word, function()
			helpers.assert_eq(Charset.fold(charset, Charset.chars(vector.word)), vector.key, "folded key")
		end)
	end

	for _, vector in ipairs(document.case_shape) do
		helpers.it("dictionary case shape: " .. vector.word, function()
			helpers.assert_eq(Charset.case_shape(charset, Charset.chars(vector.word)), null(vector.shape), "shape")
		end)
	end

	for _, vector in ipairs(document.correct) do
		helpers.it("dictionary correction: " .. vector.setup .. " " .. vector.typed, function()
			local result, reason = engine:correct(vector.typed, active(vector.setup))
			helpers.assert_eq(result and result.output, null(vector.output), "output")
			helpers.assert_eq(result and result.kind, null(vector.kind), "kind")
			helpers.assert_eq(not result and reason or nil, null(vector.reason), "reason")
		end)
	end

	for _, vector in ipairs(document.complete) do
		helpers.it("dictionary completion: " .. vector.setup .. " " .. vector.typed, function()
			local result, reason = engine:complete(vector.typed, active(vector.setup))
			helpers.assert_eq(result and result.output, null(vector.output), "output")
			helpers.assert_eq(result and result.suffix, null(vector.suffix), "suffix")
			helpers.assert_eq(not result and reason or nil, null(vector.reason), "reason")
		end)
	end

	local Learned = require("dictionary.engine.learned")
	local Ledger = require("dictionary.engine.learned_ledger")
	for _, vector in ipairs(document.complete_personal) do
		helpers.it("dictionary completion with the user's own words: " .. vector.name, function()
			local memory = Learned.create()
			for _, pair in ipairs(vector.counted) do
				Ledger.gather(memory, engine:personal_limits(), charset, pair[1], pair[2], 1)
			end
			local result, reason = engine:complete(vector.typed, active(vector.setup), memory)
			helpers.assert_eq(result and result.output, null(vector.output), "output")
			helpers.assert_eq(not result and reason or nil, null(vector.reason), "reason")
		end)
	end

	for index, vector in ipairs(document.excluded_apps) do
		helpers.it("dictionary excluded application vector " .. index, function()
			local matches = Dictionary.excluded_app_matcher(data_dir, vector.platform, read)
			helpers.assert_eq(matches(vector.app), vector.excluded, vector.platform .. " " .. vector.app)
		end)
	end

	helpers.it("a missing dictionary file is an error that names it", function()
		local ok, err = pcall(require("dictionary.engine.store").load, "fr.txt", function() return nil end)
		assert(not ok and tostring(err):find("missing: fr.txt", 1, true), tostring(err))
	end)

	helpers.it("a dictionary file refuses another format version", function()
		local ok, err = pcall(require("dictionary.engine.store").load, "fr.txt", function()
			return "@format 2\n@language fr\n@alphabet a\n@count 0\n@end\n"
		end)
		assert(not ok and tostring(err):find("format", 1, true), "format 2 must be refused")
	end)
end
