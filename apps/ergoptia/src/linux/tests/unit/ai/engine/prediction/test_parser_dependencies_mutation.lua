--- tests/unit/ai/engine/prediction/test_parser_dependencies_mutation.lua

--- ==============================================================================
--- MODULE: What The Prediction Parser Reads And Requires
--- DESCRIPTION:
--- The parser reads its work limits from a shared policy file and splits texts with
--- the UTF-8 library of the interpreter, or with its own when that one is missing
--- or partial. The cases pin the file it reads, the values it refuses, the library
--- it chooses, and that a failing library never lets another text through.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("tests.support.ai.engine.parser_report")

local JSON        = "core.text.engine.json"
local NATIVE_PATH = "core.fs.engine.native_path"
local COMPAT      = "core.lifecycle.engine.compat.utf8"

-- Refusals the parser reported since the last call to load_parser().
local _refusals = {}

--- Loads a private parser with an empty list of refusals.
--- @return table parser
local function load_parser()
	_refusals = {}
	return Report.load_parser(_refusals)
end

--- Runs a callback with package entries replaced, then puts them back.
--- @param doubles table Module name to double.
--- @param callback function
--- @return any The callback's answer.
local function with_modules(doubles, callback)
	local saved = {}
	for name, double in pairs(doubles) do
		saved[name] = package.loaded[name]
		package.loaded[name] = double
	end
	local ok, answer = pcall(callback)
	for name in pairs(doubles) do package.loaded[name] = saved[name] end
	if not ok then error(answer, 0) end
	return answer
end

--- Returns the message a callback raises, without its source position.
--- @param callback function
--- @return string message
local function raised(callback)
	local ok, message = pcall(callback)
	helpers.assert_eq(ok, false, "the parser had to refuse")
	return (tostring(message):gsub("^[^\n]-:%d+: ", ""))
end





-- =====================================
-- =====================================
-- ======= 1/ Shared Policy File =======
-- =====================================
-- =====================================

--- Runs one untagged prediction on a fresh parser with a decoded policy.
--- @param policy any What the policy file decodes to.
--- @param text string Text before the caret.
--- @param block string Reply.
--- @return table|nil result
local function predict_with(policy, text, block)
	return with_modules({ [JSON] = { decode = function() return policy end } }, function()
		return load_parser().process_prediction(text, text, block)
	end)
end

helpers.describe("parser dependencies: values of the policy", function()
	helpers.it("applies the limits it reads", function()
		local policy = { max_operand_bytes = 2, max_grid_cells = 3, max_repeated_words = 8 }
		helpers.assert_eq(predict_with(policy, "a", "bc").to_type, " bc")
		helpers.assert_nil(predict_with(policy, "a", "bcd"))
		helpers.assert_nil(predict_with({ max_operand_bytes = 9, max_grid_cells = 3, max_repeated_words = 8 }, "a", "bcd"))
		helpers.assert_eq(predict_with({ max_operand_bytes = 1, max_grid_cells = 2, max_repeated_words = 8 }, "a", "b").to_type, " b")
	end)

	helpers.it("looks for repeated words no further than it says", function()
		local policy = { max_operand_bytes = 64, max_grid_cells = 64, max_repeated_words = 1 }
		helpers.assert_eq(predict_with(policy, "a b", "b c").to_type, " c")
		helpers.assert_eq(predict_with(policy, "a b", "a b c").to_type, " a b c")
	end)

	for _, name in ipairs({ "max_operand_bytes", "max_grid_cells", "max_repeated_words" }) do
		for _, value in ipairs({ 0, 1.5, -1, math.huge, "64", false }) do
			helpers.it("refuses " .. tostring(value) .. " as " .. name, function()
				local policy = { max_operand_bytes = 64, max_grid_cells = 64, max_repeated_words = 8 }
				policy[name] = value
				helpers.assert_eq(raised(function() predict_with(policy, "a", "b") end),
					"invalid shared parser limit: " .. name)
			end)
		end
	end

	helpers.it("refuses a policy that is not an object or not readable", function()
		helpers.assert_eq(raised(function() predict_with(12, "a", "b") end),
			"shared parser resource policy must be an object")
		helpers.assert_eq(raised(function() predict_with(nil, "a", "b") end),
			"invalid shared parser resource policy")
	end)
end)

helpers.describe("parser dependencies: file of the policy", function()
	helpers.it("reads the whole file once and closes it", function()
		local real_open, handles, texts = io.open, {}, {}
		local Json = require(JSON)
		local double = { decode = function(text) texts[#texts + 1] = text; return Json.decode(text) end }
		local parser = load_parser()
		io.open = function(path, mode)
			local handle, reason = real_open(path, mode)
			handles[#handles + 1] = { handle = handle, path = path, mode = mode }
			return handle, reason
		end
		local ok, failure = pcall(with_modules, { [JSON] = double }, function()
			parser.process_prediction("a", "a", "b")
			parser.process_prediction("a", "a", "c")
		end)
		io.open = real_open
		helpers.assert_true(ok, tostring(failure))
		helpers.assert_eq(#handles, 1)
		helpers.assert_eq(handles[1].mode, "rb")
		helpers.assert_eq(handles[1].path:match("[^/]+$"), "parser_limits.json")
		helpers.assert_eq(io.type(handles[1].handle), "closed file")
		helpers.assert_eq(#texts, 1)
		helpers.assert_eq(Json.decode(texts[1]), { max_operand_bytes = 4096, max_grid_cells = 262144, max_repeated_words = 21 })
	end)

	helpers.it("names what is missing to find the file", function()
		helpers.assert_eq(raised(function()
			with_modules({ [NATIVE_PATH] = { dirname = function() return nil end } }, function()
				load_parser().process_prediction("a", "a", "b")
			end)
		end), "parser source directory is unavailable")
		helpers.assert_contains(raised(function()
			with_modules({ [NATIVE_PATH] = { dirname = function() return "/nonexistent" end } }, function()
				load_parser().process_prediction("a", "a", "b")
			end)
		end), "/nonexistent/")
	end)

	helpers.it("refuses to run from a source that has no file", function()
		local path = debug.getinfo(load_parser().process_prediction, "S").source:sub(2)
		local file = assert(io.open(path, "rb"))
		local source = file:read("*a")
		file:close()
		local detached = assert(loadstring(source, "=detached"))()
		helpers.assert_eq(raised(function() detached.process_prediction("a", "a", "b") end),
			"parser resource policy requires its shipped source location")
	end)
end)





-- ================================
-- ================================
-- ======= 2/ UTF-8 Library =======
-- ================================
-- ================================

--- Runs a callback with another global utf8 table, then puts it back.
--- @param library any
--- @param callback function
--- @return any The callback's answer.
local function with_global_utf8(library, callback)
	local saved = rawget(_G, "utf8")
	rawset(_G, "utf8", library)
	local ok, answer = pcall(callback)
	rawset(_G, "utf8", saved)
	if not ok then error(answer, 0) end
	return answer
end

--- A complete library that counts its calls and can answer in place of the
--- real one.
--- @param overrides table|nil Functions to replace.
--- @return table library, table calls
local function counting_library(overrides)
	local calls, library = {}, {}
	for _, name in ipairs({ "len", "offset", "codes", "char" }) do
		local real = (overrides and overrides[name]) or require(COMPAT)[name]
		calls[name] = 0
		library[name] = function(...)
			calls[name] = calls[name] + 1
			return real(...)
		end
	end
	return library, calls
end

helpers.describe("parser dependencies: choice of the UTF-8 library", function()
	helpers.it("uses a complete native library", function()
		local library, calls = counting_library()
		local parser = with_global_utf8(library, load_parser)
		helpers.assert_eq(parser.process_prediction("à", "à", "é").to_type, " é")
		for _, name in ipairs({ "len", "codes", "char" }) do
			helpers.assert_true(calls[name] > 0, name .. " of the native library was not used")
		end
	end)

	for _, missing in ipairs({ "len", "offset", "codes", "char" }) do
		helpers.it("ignores a native library without " .. missing, function()
			local library, calls = counting_library()
			library[missing] = nil
			local parser = with_global_utf8(library, load_parser)
			helpers.assert_eq(parser.process_prediction("à", "à", "é").to_type, " é")
			helpers.assert_eq(calls, { len = 0, offset = 0, codes = 0, char = 0 })
		end)
	end

	helpers.it("ignores a global that is not a library", function()
		local parser = with_global_utf8(12, load_parser)
		helpers.assert_eq(parser.process_prediction("à", "à", "é").to_type, " é")
	end)
end)

helpers.describe("parser dependencies: failure of the UTF-8 library", function()
	-- A library that fails half-way must never let a truncated text through: the
	-- parser refuses, raises, or had already finished with the right answer.
	helpers.it("never types another text when the library fails half-way", function()
		local real_len = require(COMPAT).len
		local typed = "ab " .. ("z"):rep(60) .. " je vai"
		local block = Report.reply("je vais", "vais au parc")
		local healthy = load_parser().process_prediction(typed, typed, block)
		helpers.assert_eq({ healthy.deletes, healthy.to_type }, { 0, "s au parc" })
		local reasons, completed = {}, false
		for allowed = 0, 400 do
			local count = 0
			local parser = with_global_utf8(counting_library({ len = function(text)
				count = count + 1
				if count > allowed then return nil end
				return real_len(text)
			end }), load_parser)
			local ok, answer = pcall(parser.process_prediction, typed, typed, block)
			if not ok then
				local contract = tostring(answer):match(": ([%a%- ]+ requires valid UTF%-8)$")
				if contract then reasons[contract] = true end
			elseif answer == nil then
				helpers.assert_eq(#_refusals, 1, "a refusal must give its reason")
				reasons[_refusals[1]] = true
			else
				helpers.assert_eq({ answer.deletes, answer.to_type }, { healthy.deletes, healthy.to_type })
				completed = true
			end
			if count <= allowed then break end
		end
		helpers.assert_true(completed, "the sweep has to reach a healthy run")
		local PREFIX = "error: Prediction parser "
		helpers.assert_eq(reasons, {
			["prediction padding requires valid UTF-8"] = true,
			["word overlap requires valid UTF-8"] = true,
			[PREFIX .. "refused invalid UTF-8 in full text."] = true,
			[PREFIX .. "refused invalid UTF-8 in tail text."] = true,
			[PREFIX .. "refused invalid UTF-8 in model output."] = true,
			[PREFIX .. "refused invalid UTF-8 in next-word overlap."] = true,
			[PREFIX .. "produced invalid UTF-8 before alignment."] = true,
			[PREFIX .. "produced an invalid UTF-8 alignment window."] = true,
			[PREFIX .. "refused invalid UTF-8 or excessive work during token alignment."] = true,
			[PREFIX .. "refused invalid UTF-8 in next words."] = true,
		})
	end)

	helpers.it("refuses an untagged reply the library cannot split", function()
		local parser = with_global_utf8(counting_library({ codes = function() return function() end end }), load_parser)
		helpers.assert_eq(raised(function() parser.process_prediction("a", "a", "b") end),
			"prediction bullet prefix requires valid UTF-8")
	end)

	helpers.it("refuses a text whose length the library cannot give", function()
		for _, broken in ipairs({ function() error("broken") end, function() return "3" end }) do
			local parser = with_global_utf8(counting_library({ len = broken }), load_parser)
			helpers.assert_nil(parser.process_prediction("a", "a", "b"))
			helpers.assert_eq(_refusals, { "error: Prediction parser refused invalid UTF-8 in full text." })
		end
	end)
end)
