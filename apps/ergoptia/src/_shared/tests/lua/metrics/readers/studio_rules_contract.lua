--- _shared/tests/lua/metrics/readers/studio_rules_contract.lua

--- ==============================================================================
--- MODULE: Saved N-gram Read Rules Contract
--- DESCRIPTION:
--- The refusals of the Studio's n-gram read: a malformed contract, counts no
--- store can hold, a saved read out of its format, and when the store is read
--- again. studio_ngrams_snapshot_contract.lua replays the saved read's corpus.
--- ==============================================================================

local M = {}

local MODULE = "metrics.engine.view.studio_ngrams"
local CONTRACT = "metrics.engine.view.studio_ngrams_contract"

-- Set by register().
local helpers, Studio

local function fails(message, body, here)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
	if here then helpers.assert_true(tostring(failure):find("studio_rules_contract%.lua:%d+: ") ~= nil, tostring(failure)) end
end

--- Loads the module over another contract, then puts both modules back.
local function load_over(contract)
	local saved, saved_contract = package.loaded[MODULE], package.loaded[CONTRACT]
	package.loaded[MODULE], package.loaded[CONTRACT] = nil, contract
	local ok, failure = pcall(require, MODULE)
	package.loaded[MODULE], package.loaded[CONTRACT] = saved, saved_contract
	return ok, failure
end

--- A well-formed contract with one field replaced; `false` stands for nil.
local function contract_with(field, value, inner)
	local contract = { schema = 2, source = "keystats", families = {}, codes = {}, final_field = "final",
		snapshot = { file = "saved", format = "v" } }
	local target = inner and contract.snapshot or contract
	if field then target[field] = value end
	return contract
end

local function contract_cases()
	helpers.it("(metrics-studio) refuses to load over a malformed contract", function()
		helpers.assert_eq(load_over(contract_with()), true)
		helpers.assert_eq(load_over(contract_with("final_field", "mutated")), true)
		helpers.assert_eq(load_over(contract_with("file", "mutated", true)), true)
		helpers.assert_eq(load_over(contract_with("format", "mutated", true)), true)
		local broken = { 5 }
		for _, case in ipairs({ { "schema", "2" }, { "source", 5 }, { "families", 5 }, { "codes", 5 }, { "final_field", 5 },
			{ "final_field", "" }, { "snapshot", 5 } }) do
			broken[#broken + 1] = contract_with(case[1], case[2])
		end
		for _, case in ipairs({ { "file", 5 }, { "file", "" }, { "format", 5 }, { "format", "" } }) do
			broken[#broken + 1] = contract_with(case[1], case[2], true)
		end
		for index, contract in ipairs(broken) do
			local ok, failure = load_over(contract)
			helpers.assert_eq(ok, false, tostring(index))
			helpers.assert_true(tostring(failure):find("n-gram contract is malformed", 1, true) ~= nil,
				index .. " " .. tostring(failure))
		end
	end)
end

local function count_cases()
	helpers.it("(metrics-studio) counts whole positive counts only", function()
		local payload = Studio.project({ c = {
			a = { c = 1 }, b = { c = 0 }, d = { c = -1 }, e = { c = 0 / 0 }, f = { c = math.huge }, g = {}, h = 5,
			i = { c = 3, hs = 1, llm = 1, o = 1 },
		} })
		helpers.assert_eq(payload.chars, { a = 1 })
		helpers.assert_eq(payload[Studio.FINAL_FIELD].chars, { a = 1, i = 3 })
		helpers.assert_eq({ payload.total, payload[Studio.FINAL_FIELD].total }, { 1, 4 })
		fails("studio_ngrams.project needs the reader's dictionaries", function() Studio.project(nil) end)
	end)
end

local function payload_of() return Studio.project({ c = { a = { c = 1 } } }) end

local function format_cases()
	helpers.it("(metrics-studio) keeps the saved read beside the store", function()
		helpers.assert_eq(Studio.snapshot_path("/x/db.sqlite"), "/x/" .. Studio.SNAPSHOT.file)
		helpers.assert_eq(Studio.snapshot_path("/x/mutated"), "/x/" .. Studio.SNAPSHOT.file)
		for _, path in ipairs({ "", 5 }) do
			fails("studio_ngrams.snapshot_path needs the store's path", function() Studio.snapshot_path(path) end)
		end
		fails("the keystats store has no folder: db.sqlite", function() Studio.snapshot_path("db.sqlite") end)
		fails("studio_ngrams.retire_snapshot needs its delete port", function() Studio.retire_snapshot("/x/db") end)
	end)

	helpers.it("(metrics-studio) writes only one payload of the contract under a stamp", function()
		local payload = payload_of()
		for _, stamp in ipairs({ 5, "", "a\nb", "a\rb" }) do
			fails("read needs its store stamp.",
				function() Studio.encode_snapshot(stamp, payload) end, true)
		end
		fails("read is one payload of the contract.",
			function() Studio.encode_snapshot("1", {}) end, true)
		local Json = require("core.text.engine.json")
		local encode = Json.encode
		for _, written in ipairs({ "[]", false }) do
			Json.encode = function() return written or nil end
			local ok, failure = pcall(fails, "read is one JSON object.",
				function() Studio.encode_snapshot("1", payload) end, true)
			Json.encode = encode
			helpers.assert_true(ok, tostring(failure))
		end
	end)

	helpers.it("(metrics-studio) reads back only the format it writes", function()
		local text = Studio.encode_snapshot("7", payload_of())
		helpers.assert_eq(Studio.decode_snapshot(text).stamp, "7")
		local header, body = text:match("^(.-\n)(.*)$")
		local function refused(message, value)
			fails(message, function() Studio.decode_snapshot(value) end, true)
		end
		refused("read is no text.", 5)
		for _, value in ipairs({ "", "\n{}", header, header .. body .. " ", header .. " " .. body, header:sub(1, -2) .. "\r\n" .. body,
			Studio.SNAPSHOT.header .. "\n" .. body, "other 7\n" .. body }) do
			refused("read is not in its format.", value)
		end
		refused("read is corrupt.", header .. "{nope}")
		refused("read is not of this schema or source.", header .. "{\"schema\":0}")
	end)
end

--- A host over one store: what it read, saved, logged and answered.
local function host(options)
	local seen = { reads = 0, loads = 0, answers = {}, logged = {}, saved = {} }
	local deps = {
		path = "/x/db.sqlite",
		exists = function() return seen.gone ~= true end,
		read = function()
			seen.reads = seen.reads + 1
			return { c = { a = { c = 1 } } }, true
		end,
		stamp = function() return "1" end,
		log = function(level, message, detail) seen.logged[#seen.logged + 1] = { level, message, detail } end,
	}
	for name, value in pairs(options or {}) do deps[name] = value end
	local function read()
		Studio.read(deps, function(answer) seen.answers[#seen.answers + 1] = answer end)
		return seen.answers[#seen.answers]
	end
	return deps, seen, read
end

local function port_cases()
	helpers.it("(metrics-studio) refuses to read without its ports", function()
		local function nothing() end
		fails("studio_ngrams.read needs its exists and read ports", function() Studio.read(nil, nothing) end)
		fails("studio_ngrams.read needs its exists and read ports", function() Studio.read({ exists = nothing }, nothing) end)
		fails("studio_ngrams.read needs its exists and read ports", function() Studio.read({ read = nothing }, nothing) end)
		local deps = host()
		fails("studio_ngrams.read needs its answer callback", function() Studio.read(deps) end)
		for _, broken in ipairs({
			{ snapshot = 5 }, { snapshot = { read = nothing } }, { snapshot = { write = nothing } },
			{ snapshot = { read = nothing, write = nothing }, log = false },
		}) do
			local with = host(broken)
			fails("studio_ngrams.read needs the snapshot's read and write ports and a log",
				function() Studio.read(with, nothing) end)
		end
	end)

	helpers.it("(metrics-studio) answers from memory while the store keeps its stamp", function()
		Studio.reset_cache()
		local _, seen, read = host()
		helpers.assert_eq(read().cached, false)
		local again = read()
		helpers.assert_eq({ again.ok, again.cached, again.saved, seen.reads }, { true, true, false, 1 })
		seen.gone = true
		helpers.assert_eq(read(), { ok = false, code = Studio.CODES.absent })
		seen.gone = false
		helpers.assert_eq(read().cached, false, "a store that went away is forgotten")
		helpers.assert_eq(seen.reads, 2)
	end)

	helpers.it("(metrics-studio) reads in full a store without a usable stamp", function()
		for name, stamp in pairs({ number = function() return 5 end, empty = function() return "" end,
			failing = function() error("no revision") end, none = false }) do
			Studio.reset_cache()
			local deps, seen, read = host({ stamp = stamp or nil })
			if not stamp then deps.stamp = nil end
			read()
			helpers.assert_eq({ read().cached, seen.reads }, { false, 2 }, name)
		end
		Studio.reset_cache()
		local _, seen, read = host({ stamp = function() return "mutated" end })
		read()
		helpers.assert_eq({ read().cached, seen.reads }, { true, 1 })
		for name, path in pairs({ empty = "", number = 5 }) do
			local _, _, other = host({ path = path })
			helpers.assert_eq(other().code, Studio.CODES.absent, name)
		end
		local _, _, named = host({ path = "mutated" })
		helpers.assert_true(named().ok)
	end)

	helpers.it("(metrics-studio) refuses a read that failed or is partial", function()
		for name, answer in pairs({ partial = { {}, false }, text = { "rows", true }, raised = false }) do
			Studio.reset_cache()
			local _, _, read = host({ read = function()
				if not answer then error("locked") end
				return answer[1], answer[2]
			end })
			helpers.assert_eq(read(), { ok = false, code = Studio.CODES.unreadable }, name)
		end
	end)
end

--- The logged lines from « read » on: each opens with the product's name.
local function unnamed(logged)
	local lines = {}
	for index, line in ipairs(logged) do
		local copy = {}
		for key, value in pairs(line) do copy[key] = type(value) == "string" and (value:gsub("^[Tt]he .- read ", "read ")) or value end
		lines[index] = copy
	end
	return lines
end

--- A snapshot port over one file.
local function file(seen, content, status)
	return {
		read = function()
			seen.loads = seen.loads + 1
			return content, status
		end,
		write = function(path, text) seen.saved[#seen.saved + 1] = { path, text } return true end,
	}
end

local function saved_cases()
	helpers.it("(metrics-studio) shows a saved read of this stamp once and keeps it", function()
		Studio.reset_cache()
		local deps, seen, read = host()
		deps.snapshot = file(seen, Studio.encode_snapshot("1", payload_of()), "ok")
		local answer = read()
		helpers.assert_eq({ answer.ok, answer.saved, answer.cached, seen.reads, #seen.answers }, { true, true, true, 0, 1 })
		answer = read()
		helpers.assert_eq({ answer.saved, answer.cached, seen.loads }, { false, true, 1 })
	end)

	helpers.it("(metrics-studio) saves the fresh read, or logs why it could not", function()
		for name, case in pairs({
			saved = { function() return true end, nil },
			refused = { function() return false end, "read could not be saved beside the keystats store." },
			raised = { function() error("disk", 0) end, "read could not be saved: %s", "disk" },
		}) do
			Studio.reset_cache()
			local deps, seen, read = host()
			deps.snapshot = file(seen, nil, "absent")
			deps.snapshot.write = case[1]
			helpers.assert_true(read().ok, name)
			helpers.assert_eq(unnamed(seen.logged), case[2] and { { "error", case[2], case[3] } } or {}, name)
		end
	end)

	helpers.it("(metrics-studio) logs a saved read it cannot read and reads the store", function()
		Studio.reset_cache()
		local deps, seen, read = host()
		deps.snapshot = file(seen, nil, "denied")
		local answer = read()
		helpers.assert_eq({ answer.ok, answer.saved }, { true, false })
		helpers.assert_eq(unnamed(seen.logged), { { "error", "read is ignored: %s",
			"read cannot be read: /x/" .. Studio.SNAPSHOT.file } })
		helpers.assert_eq(seen.saved[1][1], "/x/" .. Studio.SNAPSHOT.file)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	Studio = require(MODULE)
	helpers.describe("read rules (metrics-studio)", function()
		contract_cases()
		count_cases()
		format_cases()
		port_cases()
		saved_cases()
		Studio.reset_cache()
	end)
end

return M
