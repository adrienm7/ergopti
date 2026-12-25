--- tests/unit/ai/engine/ollama/test_install_errors_refusals_mutation.lua

--- ==============================================================================
--- MODULE: Install Error Classes Refusals
--- DESCRIPTION:
--- Every malformed part of ollama_install_errors.json is refused with its own
--- reason, blamed on the caller, and so is every wrong argument.
--- ==============================================================================

local helpers = require("tests.helpers")

local Errors = require("ai.engine.ollama.install_errors")

local HERE = "test_install_errors_refusals_mutation%.lua:%d+: "

--- @return table data A well-formed data file with one row of each kind.
local function data()
	return {
		schema_version = 1,
		unmatched = "other",
		messages = { other = "ollama.install_error.other", disk = "ollama.install_error.disk_full" },
		classes = { { "no space", "disk" } },
		pull = { no_space = "disk" },
		pull_messages = { disk = "ollama.pull_error.disk_full" },
		pull_levels = { disk = "error" },
	}
end

--- Calls the function and returns its error without the place, which must be here.
--- @param call function
--- @return string reason
local function blamed(call)
	local ok, reason = pcall(call)
	helpers.assert_eq(ok, false)
	helpers.assert_true(reason:match("^.-" .. HERE) ~= nil, "not blamed on the caller: " .. reason)
	return (reason:gsub("^.-" .. HERE, ""))
end

--- @param change function change(data) spoils one part of the data.
--- @return string reason Why the data is refused.
local function refusal(change)
	local spoilt = data()
	change(spoilt)
	return blamed(function() Errors.new(spoilt) end)
end

local MALFORMED = "ollama_install_errors.json is malformed"
local UNMATCHED = "ollama_install_errors.json names no message for its unmatched class"
local ROW = "ollama_install_errors.json class row 1 is malformed"
local NO_PULLS = "ollama_install_errors.json names no pull classes"





-- ================================
-- ================================
-- ======= 1/ The Data File =======
-- ================================
-- ================================

helpers.describe("a malformed install error file", function()
	local rows = {
		{ "another schema", function(d) d.schema_version = 2 end, MALFORMED },
		{ "messages that are no object", function(d) d.messages = "x" end, MALFORMED },
		{ "classes that are no list", function(d) d.classes = "x" end, MALFORMED },
		{ "no class at all", function(d) d.classes = {} end, MALFORMED },
		{ "an unmatched class that is no name", function(d)
			d.unmatched = 1
			d.messages[1] = "ollama.install_error.other"
		end, UNMATCHED },
		{ "an unmatched class without a message", function(d) d.unmatched = "absent" end, UNMATCHED },
		{ "a row that is no list", function(d) d.classes = { "x" } end, ROW },
		{ "a needle that is no text", function(d) d.classes = { { 5, "disk" } } end, ROW },
		{ "an empty needle", function(d) d.classes = { { "", "disk" } } end, ROW },
		{ "a needle with a capital", function(d) d.classes = { { "No space", "disk" } } end, ROW },
		{ "a row class that is no name", function(d)
			d.messages[1] = "ollama.install_error.other"
			d.classes = { { "x", 1 } }
		end, ROW },
		{ "a row class without a message", function(d) d.classes = { { "x", "absent" } } end, ROW },
		{ "a message class that is no name", function(d) d.messages[1] = "ollama.install_error.other" end,
			"ollama_install_errors.json message of 1 is malformed" },
		{ "a message key that is no text", function(d) d.messages.extra = 5 end,
			"ollama_install_errors.json message of extra is malformed" },
		{ "a message key of another family", function(d) d.messages.extra = "other.key" end,
			"ollama_install_errors.json message of extra is malformed" },
		{ "no pull table", function(d) d.pull = nil end, NO_PULLS },
		{ "no pull messages", function(d) d.pull_messages = nil end, NO_PULLS },
		{ "no pull levels", function(d) d.pull_levels = nil end, NO_PULLS },
		{ "a pull message class that is no name", function(d) d.pull_messages = { "ollama.pull_error.x" } end,
			"ollama_install_errors.json pull message of 1 is malformed" },
		{ "an empty pull message class", function(d) d.pull_messages = { [""] = "ollama.pull_error.x" } end,
			"ollama_install_errors.json pull message of  is malformed" },
		{ "a pull message key that is no text", function(d) d.pull_messages.disk = 5 end,
			"ollama_install_errors.json pull message of disk is malformed" },
		{ "a pull message key of another family", function(d) d.pull_messages.disk = "other.key" end,
			"ollama_install_errors.json pull message of disk is malformed" },
		{ "an unknown pull level", function(d) d.pull_levels.disk = "warn" end,
			"ollama_install_errors.json pull level of disk is malformed" },
		{ "a pull class that is no name", function(d) d.pull = { "disk" } end,
			"ollama_install_errors.json pull class 1 is malformed" },
		{ "an empty pull class", function(d) d.pull = { [""] = "disk" } end,
			"ollama_install_errors.json pull class  is malformed" },
		{ "a pull class naming no class", function(d) d.pull = { no_space = 5 } end,
			"ollama_install_errors.json pull class no_space is malformed" },
		{ "a pull class without a presentation", function(d) d.pull = { no_space = "other" } end,
			"ollama_install_errors.json pull class no_space is malformed" },
	}
	for _, row in ipairs(rows) do
		helpers.it("refuses " .. row[1], function()
			helpers.assert_eq(refusal(row[2]), row[3])
		end)
	end

	helpers.it("refuses data that is no object", function()
		helpers.assert_eq(blamed(function() Errors.new("x") end), MALFORMED)
	end)

	helpers.it("accepts an informative pull level", function()
		local informative = data()
		informative.pull_levels.disk = "info"
		local _, _, level = Errors.new(informative).pull_failure("no_space")
		helpers.assert_eq(level, "info")
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Arguments ========
-- =============================
-- =============================

helpers.describe("install error arguments", function()
	local classifier = Errors.new(data())

	helpers.it("refuses evidence that is no text", function()
		helpers.assert_eq(blamed(function() classifier.classify(5) end), "install failure evidence must be a string")
	end)

	helpers.it("refuses an unknown class", function()
		helpers.assert_eq(blamed(function() classifier.message_key("absent") end),
			"unknown Ollama install error class absent")
	end)

	helpers.it("refuses a pull class that is no text", function()
		helpers.assert_eq(blamed(function() classifier.pull_failure(5) end), "pull class must be a string")
	end)

	helpers.it("answers three absences for an ordinary pull failure", function()
		helpers.assert_eq(select("#", classifier.pull_failure("other")), 3)
	end)

	helpers.it("refuses a size that is no whole number of bytes", function()
		for position = 1, 4 do
			for _, wrong in ipairs({ "1", -1, 0.5 }) do
				local sizes = { 1, 1, 1, 10 }
				sizes[position] = wrong
				helpers.assert_eq(blamed(function() Errors.fits((table.unpack or unpack)(sizes, 1, 4)) ; return end),
					"free-space inputs must be non-negative integers")
			end
		end
	end)

	helpers.it("accepts empty sizes", function()
		helpers.assert_eq(Errors.fits(0, 0, 0, 0), true)
	end)
end)





-- =============================
-- =============================
-- ======= 3/ The Loader =======
-- =============================
-- =============================

local TEXT = '{"schema_version":1,"unmatched":"other","messages":{"other":"ollama.install_error.other"},'
	.. '"classes":[["x","other"]],"pull":{},"pull_messages":{},"pull_levels":{}}'

--- @return function classifier A loader over a fixed path and file.
--- @return table reads How often the file was read.
local function loader(path, text, reason)
	local reads = { count = 0 }
	return Errors.loader(function() return path end, function()
		reads.count = reads.count + 1
		return text, reason
	end), reads
end

helpers.describe("the install error loader", function()
	helpers.it("reads the file once", function()
		local load, reads = loader("file", TEXT)
		helpers.assert_eq(load(), load())
		helpers.assert_eq(reads.count, 1)
	end)

	helpers.it("refuses a tree without the file", function()
		for _, path in ipairs({ false, "", 5 }) do
			local load = loader(path, TEXT)
			helpers.assert_eq(blamed(function() load() ; return end),
				"ollama_install_errors.json is not in the shared tree")
		end
	end)

	helpers.it("says why the file cannot be read", function()
		local load = loader("file", nil, "denied")
		helpers.assert_eq(blamed(function() load() ; return end), "ollama_install_errors.json is unreadable: denied")
	end)

	helpers.it("refuses a file that is no JSON object", function()
		for _, text in ipairs({ "{", "5" }) do
			local load = loader("file", text)
			local reason = blamed(function() load() ; return end)
			helpers.assert_eq(reason:sub(1, 40), "ollama_install_errors.json is not JSON: ")
		end
	end)
end)
