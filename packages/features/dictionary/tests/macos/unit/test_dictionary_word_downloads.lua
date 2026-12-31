--- tests/unit/dictionary/test_dictionary_word_downloads.lua

--- ==============================================================================
--- MODULE: Word Downloads (macOS)
--- DESCRIPTION:
--- The words of a language brought to this Mac: the redirects of a release
--- address followed over HTTPS alone, the file in place once checked, and each
--- way a download fails without leaving a file. Only the launcher's worker, the
--- timers, the version that runs and the folder of the user are answered by the test.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Words = require("tests.lua.dictionary.packed_words")

local DOWNLOADS = "dictionary.engine.word_downloads"
local WORKER = "core.network.adapters.managed_http_worker"
local TIMERS = "core.events.timer_scheduler"
local PATHS = "settings.engine.paths"
local UPDATER = "updater.engine"
local CRYPTO = "core.crypto.crypto"
local LOGGERS = { "core.logger.engine.logger", "core.logger.engine.shim" }
local FAILED = "error dictionary.word_files The words of fr were not downloaded: %s."
local AWAITED = "warn dictionary.word_files The words of fr are not published yet; they are asked for again later."
local STORAGE = "https://storage.example.org/fr.gz"

-- Loaded now with the runner's own logger, so none of them keeps a case's.
for _, name in ipairs({ "dictionary.engine.words.service", "core.network.engine.failure", "core.timing.engine.timings",
	"core.fs.adapters.file_system", "core.fs.engine.dir" }) do
	require(name)
end

local function hexadecimal(bytes)
	return (bytes:gsub(".", function(sign) return string.format("%02x", sign:byte()) end))
end

--- What the driver answers around the downloads.
local function driver(world, folder, answers)
	local worker = { get = function(url, _, callback)
		world.asked[#world.asked + 1] = url
		return answers(url, callback)
	end }
	return {
		[DOWNLOADS] = false, ["dictionary.engine.word_files"] = false,
		[WORKER] = { new = function(options) world.worker_options = options; return worker end },
		[UPDATER] = { build_identity = function() return world.identity end },
		[CRYPTO] = { sha256_bytes = function(bytes)
			return world.no_digest and "" or hexadecimal(require("core.crypto.engine.sha256").digest(bytes))
		end },
		[TIMERS] = { now_ns = function() return 5e6 end, after = function(seconds, fn)
			if world.no_timer then return nil, false end
			if seconds == 0 then fn() end
			return {}, true
		end },
		[PATHS] = { cache_dir = function() return folder end, get_config_dir = function() return folder end,
			ensure_dir = function(path) return os.execute("mkdir -p '" .. path .. "'") == true end },
	}
end

--- Runs body() while hs.fs.dir reads the disk, which the suite's own double never does.
local function with_real_folders(body)
	local previous = hs.fs.dir
	hs.fs.dir = function(path)
		local names, at = Words.names(path), 0
		return function() at = at + 1; return names[at] end
	end
	local ok, failure = pcall(body)
	hs.fs.dir = previous
	if not ok then error(failure, 0) end
end

--- Asks for the words of French, then runs body(world).
--- @param answers function answers(url, callback) is the worker's get.
--- @param body function
--- @param adjust function|nil Changes the world before the start.
local function downloading(answers, body, adjust)
	Words.with_folder(function(folder)
		local logger, lines = Recorder.logger()
		local world = { asked = {}, arrived = {}, lines = lines, shared = folder, folder = folder .. "/dictionary/words",
			identity = { kind = "release", version = "1.2.3" } }
		if adjust then adjust(world) end
		local replaced = driver(world, folder, answers)
		for _, name in ipairs(LOGGERS) do replaced[name] = logger end
		Words.write(folder .. "/word_downloads.json", require("core.text.engine.json").encode(Words.LISTED))
		Recorder.with_modules(replaced, function()
			with_real_folders(function()
				world.ports = require(DOWNLOADS).ports(folder)
				world.files = world.ports.files(function(code) world.arrived[#world.arrived + 1] = code end)
				world.files:sync({ "fr" })
				body(world)
			end)
		end)
	end)
end

--- A worker that answers each address from a table, 404 for the others.
local function serving(answers)
	return function(url, callback)
		callback(answers[url] or { status = 404, headers = {}, body = "" })
		return true
	end
end

local PUBLISHED = { status = 200, headers = {}, body = Words.PACKED }

local function success_cases()
	helpers.it("puts the words of a language in place, from the storage its release points to", function()
		downloading(serving({ [Words.URL] = { status = 302, headers = { ["Location"] = STORAGE } }, [STORAGE] = PUBLISHED }),
			function(world)
				helpers.assert_eq(world.asked, { Words.URL, STORAGE })
				helpers.assert_eq(world.arrived, { "fr" })
				helpers.assert_eq(Words.names(world.folder), { Words.NAME })
				helpers.assert_eq(Words.read(world.folder .. "/" .. Words.NAME), Words.TEXT)
				helpers.assert_eq(world.ports.read(world.files:stored("fr")), Words.TEXT)
				world.files:sync({})
				helpers.assert_eq(Words.names(world.folder), {}, "a language no longer written leaves")
			end)
	end)

	helpers.it("gives the word engine the shared data, a clock in milliseconds and the worker its time", function()
		downloading(serving({ [Words.URL] = PUBLISHED }), function(world)
			helpers.assert_eq(world.ports.now_ms(), 5)
			helpers.assert_eq(world.ports.decode_json("[1]"), { 1 })
			helpers.assert_eq(world.worker_options.timeout_sec,
				require("core.timing.engine.timings").ms("adapters", "word_files_timeout_ms") // 1000)
			helpers.assert_eq(world.worker_options.classify({}).cause, "unknown", "a receipt that says nothing names no cause")
		end)
	end)

	helpers.it("reads the keys of the layout it emulates, else those of the input source in use", function()
		downloading(serving({ [Words.URL] = PUBLISHED }), function(world)
			-- 12 is where a QWERTY has its Q, 122 the key F1, 0 its A.
			local typed = { [12] = "é", [122] = "f1" }
			local status = { active = true, id = "ergopti" }
			Recorder.with_modules({ [DOWNLOADS] = false,
				["keyboard.adapters.system_layout"] = { key = function(keycode) return typed[keycode] end },
				["layouts.engine.registry.emulation"] = { status = function() return status end } }, function()
				local ports = require(DOWNLOADS).ports(world.shared)
				helpers.assert_eq({ ports.key_text("KeyQ"), ports.key_text("F1") or false, ports.key_text("KeyA") or false },
					{ "é", false, false })
				helpers.assert_eq(ports.keyboard(), "ergopti")
				status = { active = false, id = "ergopti" }
				helpers.assert_nil(ports.keyboard())
			end)
		end)
	end)

	helpers.it("reads the words of the statistics from this Mac's store, for the word engine that asks", function()
		downloading(serving({}), function(world)
			local seen
			local source, words = { is_on = function() end }, {}
			Recorder.with_modules({
				["metrics.engine.reader.word_reader"] = { source = function() return source end },
				["dictionary.engine.statistics_words"] = { of_driver = function(...) seen = { ... }; return "the reading" end },
			}, function() helpers.assert_eq(world.ports.statistics(words), "the reading") end)
			helpers.assert_eq({ seen[1], seen[4]() }, { world.shared, 5 }, "the shared data and a clock in milliseconds")
			helpers.assert_true(seen[2] == world.ports.read and rawequal(seen[3], source) and rawequal(seen[5], words))
		end)
	end)

	helpers.it("gives the languages this Mac is set to", function()
		downloading(serving({}), function(world)
			Recorder.with_modules({ ["core.i18n.engine.i18n"] = { system_locales = function() return { "fr-FR", "eo" } end } },
				function() helpers.assert_eq(world.ports.locales(), { "fr-FR", "eo" }) end)
		end)
	end)

	helpers.it("downloads nothing in a build that no release published", function()
		for _, identity in ipairs({ { kind = "local", version = "1.2.3" }, "unknown" }) do
			downloading(serving({}), function(world) helpers.assert_eq(world.asked, {}) end,
				function(world) world.identity = identity end)
		end
	end)
end

local REDIRECTED = { status = 301, headers = { location = Words.URL } }

local function failure_cases()
	for _, case in ipairs({
		{ "the address leads away from HTTPS", { status = 302, headers = { location = "http://example.org/fr.gz" } },
			"a redirect away from HTTPS" },
		{ "a redirect says nowhere", { status = 302, headers = { [1] = "Location" } }, "HTTP 302 " },
		{ "the addresses lead to each other", REDIRECTED, "HTTP 301 " },
		{ "the server has no such file", { status = 404, headers = {}, body = "" } },
		{ "there is no network", { status = 0, error = "offline" }, "HTTP 0 offline" },
		{ "another file comes", { status = 200, headers = {}, body = "a page" },
			("the answer has 6 bytes, not %d"):format(#Words.PACKED) },
	}) do
		helpers.it("keeps nothing and says why when " .. case[1], function()
			downloading(serving({ [Words.URL] = case[2] }), function(world)
				helpers.assert_eq(world.lines[#world.lines], case[3] and FAILED:format(case[3]) or AWAITED)
				helpers.assert_eq(world.arrived, {})
				helpers.assert_eq(Words.names(world.folder), {})
				helpers.assert_eq(#world.asked, case[2] == REDIRECTED and 4 or 1, "three redirects at most")
			end)
		end)
	end

	helpers.it("says why the worker takes no request", function()
		for reason, get in pairs({ ["false"] = function() return false end, ["no launcher"] = function() error("no launcher", 0) end }) do
			downloading(get, function(world)
				helpers.assert_eq(world.lines[#world.lines], FAILED:format("the download was refused: " .. reason))
			end)
		end
	end)

	helpers.it("keeps no file it cannot check", function()
		downloading(serving({ [Words.URL] = PUBLISHED }), function(world)
			helpers.assert_eq(world.lines[#world.lines],
				FAILED:format("its SHA-256 differs: the SHA-256 digest is unavailable"))
			helpers.assert_eq(Words.names(world.folder), {})
		end, function(world) world.no_digest = true end)
	end)

	helpers.it("says that a slice of the words could not be scheduled", function()
		downloading(serving({}), function(world)
			world.ports.defer(function() error("never run") end)
			helpers.assert_eq(world.lines[#world.lines],
				"error dictionary.word_downloads A slice of the words could not be scheduled.")
		end, function(world) world.no_timer = true end)
	end)
end

helpers.describe("word downloads (macOS)", function()
	success_cases()
	failure_cases()
end)
