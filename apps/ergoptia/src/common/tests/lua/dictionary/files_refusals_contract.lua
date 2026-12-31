--- common/tests/lua/dictionary/files_refusals_contract.lua

--- ==============================================================================
--- MODULE: Files Of The Dictionary, What Goes Wrong (Shared Tests)
--- DESCRIPTION:
--- A folder of words that cannot be made, earlier words that cannot be deleted, a
--- computer without a random source, and learned words that cannot start: each is
--- said once with its reason, and the dictionary goes on without them.
--- ==============================================================================

local M = {}

local Recorder = require("tests.lua.dictionary.recorder")
local Words = require("tests.lua.dictionary.packed_words")

local WORD_FILES = "dictionary.engine.word_files"
local START = "dictionary.engine.learned_start"
local OWNER = "dictionary.engine.learned_owner"
local PORTS = "dictionary.engine.learned_ports"
local LOGGER = "core.logger.engine.shim"

-- The clock of a place where midnight is still yesterday in Greenwich.
local HOURS_AHEAD = 2

for _, name in ipairs({ OWNER, PORTS, START, "dictionary.engine.learned_file", "core.events.timer_scheduler" }) do require(name) end

--- Asks for French over a folder; changes says which effects refuse.
local function words_over(changes, body)
	local logger, lines = Recorder.logger()
	local offer = { code = "fr", url = Words.URL, bytes = #Words.PACKED, sha256 = "digest", name = Words.NAME }
	local state = { lines = lines, fetches = 0, arrived = {} }
	local deps = {
		dir = "/words", kind = require("dictionary.engine.words.packed").WORDS, offers = { offer }, list = function() return { "words-fr-0000000000000000.txt" } end,
		ensure_dir = function() return true end, size = function() return #Words.PACKED end,
		fetch = function(_, _, _, done) state.fetches = state.fetches + 1; done(true) end,
		sha256 = function(_, done) done("digest") end, read = function() return Words.PACKED end,
		write = function() return true end, rename = function() return true end, delete = function() return true end,
		defer = function(fn) fn() end, later = function(fn) state.retry = fn end,
		arrived = function(code) state.arrived[#state.arrived + 1] = code end,
	}
	for name, change in pairs(changes) do deps[name] = change end
	Recorder.with_modules({ [WORD_FILES] = false, [LOGGER] = logger }, function()
		state.files = require(WORD_FILES).new(deps)
		state.files:sync({ "fr" })
		body(state)
	end)
end

--- The ports of learned words kept in memory.
local function sealed_ports(changes)
	local ports = {
		read = function() return nil end, write = function() return true end, remove = function() return true end,
		random = function(count) return ("r"):rep(count) end, digest = require("core.crypto.engine.sha256").digest,
		encrypt = function(_, _, text) return text end, decrypt = function(_, _, text) return text end,
		key = { get = function(callback) callback(nil) end, put = function(_, callback) callback(true) end },
	}
	for name, change in pairs(changes) do ports[name] = change end
	return ports
end

--- What every computer says of the words that do not come, one try after the other.
local function told_cases(helpers)
	local Json = require("core.text.engine.json")
	local NativePath = require("core.fs.engine.native_path")
	local shared = debug.getinfo(1, "S").source:gsub("^@", "")
	for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end
	local handle = assert(io.open(shared .. "/tests/corpus/dictionary/word_files_vectors.json", "rb"))
	local cases = assert(Json.decode(handle:read("*a"))).cases
	handle:close()
	local variants = { debug = "debug", info = "info", warning = "warn", error = "error" }
	helpers.assert_true(#cases > 0, "the shared cases are read")
	for _, case in ipairs(cases) do
		helpers.it("says of the words that do not come: " .. case.name, function()
			local answer = 0
			words_over({
				list = function() return {} end,
				fetch = function(_, _, _, done)
					answer = answer + 1
					local given = case.answers[answer]
					done(false, given.why, given.offline, given.status)
				end,
			}, function(state)
				for index, expected in ipairs(case.answers) do
					if index > 1 then state.retry() end
					helpers.assert_eq(answer, index, "one try each time")
					helpers.assert_eq(state.lines[#state.lines],
						variants[expected.level] .. " dictionary.word_files " .. expected.told)
					helpers.assert_eq(state.files:failed("fr"), true, "the menu says that they are missing")
				end
			end)
		end)
	end
end

local function word_cases(helpers)
	helpers.it("asks for no download when the folder of the words cannot be made", function()
		words_over({ ensure_dir = function() return false end }, function(state)
			helpers.assert_eq(state.lines, { "error dictionary.word_files The words of fr were not downloaded: "
				.. "the folder /words cannot be made." })
			helpers.assert_eq(state.fetches, 0)
			helpers.assert_eq(type(state.retry), "function", "it is asked again later")
		end)
	end)

	helpers.it("uses the new words even when the earlier ones cannot be deleted, and says so", function()
		words_over({ delete = function(path) return not path:find("0000", 1, true) end }, function(state)
			helpers.assert_eq(state.arrived, { "fr" })
			local told = {}
			for _, line in ipairs(state.lines) do if line:match("^error") then told[#told + 1] = line end end
			helpers.assert_eq(told,
				{ "error dictionary.word_files The earlier words words-fr-0000000000000000.txt could not be deleted." })
		end)
	end)
end

local function learned_cases(helpers)
	helpers.it("writes no learned word without a random source or a cipher", function()
		local File = require("dictionary.engine.learned_file")
		for _, case in ipairs({
			{ { random = function() return nil end }, "no random source", 0 },
			{ { random = function(count) return count == 32 and ("k"):rep(32) or nil end }, "no random source" },
			{ { encrypt = function() return nil end }, "not encrypted" },
		}) do
			local wrote, keys, answer = false, 0, nil
			case[1].write = function() wrote = true; return true end
			case[1].key = { get = function(callback) callback(nil) end,
				put = function(_, callback) keys = keys + 1; callback(true) end }
			File.new(sealed_ports(case[1])):save("1\t2\tzorblax\n", function(...) answer = { ... } end)
			helpers.assert_eq(answer, { false, case[2] })
			helpers.assert_eq({ wrote, keys }, { false, case[3] or 1 }, "no key is stored that could not be made")
		end
	end)

	helpers.it("counts the days of this place, from midnight here", function()
		local given
		local function day_at(hour)
			local clock = { date = function() return { year = 2026, month = 3, day = 5, hour = hour } end,
				time = function(at) return ((at.day * 24) + at.hour - HOURS_AHEAD) * 3600 end }
			require(START).start("/data", function(path)
				return path:match("%.toml$") and "[learned]\nsave_after_ms = 1500\n" or "text"
			end, clock, function() end)
			return given.day()
		end
		Recorder.with_modules({ [START] = false, ["dictionary.engine.charset"] = { load = function() return {} end },
			[PORTS] = { sealed_file = function() return {} end },
			[OWNER] = { init = function(deps) given = deps end, follow = function() end } }, function()
			helpers.assert_eq({ day_at(0), day_at(23) }, { 5, 5 })
			helpers.assert_eq(given.save_after_sec, 1.5)
		end)
	end)

	helpers.it("keeps the window of the learned words closed until they start", function()
		local logger, lines = Recorder.logger()
		Recorder.with_modules({ [OWNER] = false, ["dictionary.engine.learned_page"] = false, [LOGGER] = logger }, function()
			local open = require("dictionary.engine.learned_page").opener({ open = function() error("a window opened") end }, {})
			helpers.assert_eq(open(), false)
			helpers.assert_true(lines[1]:find("The learned words are not started yet", 1, true) ~= nil, lines[1])
		end)
	end)
end

--- Registers the cases.
--- @param helpers table The suite's helpers.
function M.register(helpers)
	helpers.describe("files of the dictionary: the words of a language", function()
		word_cases(helpers)
		told_cases(helpers)
	end)
	helpers.describe("files of the dictionary: the learned words", function() learned_cases(helpers) end)
end

return M
