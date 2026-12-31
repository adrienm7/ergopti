--- tests/unit/dictionary/test_dictionary_word_downloads.lua

--- ==============================================================================
--- MODULE: Word Downloads (Linux)
--- DESCRIPTION:
--- The words of a language brought to this computer: what the managed HTTP
--- client is asked, the file in place once checked, and each way a download
--- fails without leaving a file or stopping the daemon. Only the transfer, the
--- digest child and the folder of the user are answered by the test.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Words = require("tests.lua.dictionary.packed_words")

local DOWNLOADS = "dictionary.engine.word_downloads"
local WORD_FILES = "dictionary.engine.word_files"
local HTTP = "core.network.adapters.http_client"
local DIGEST = "core.fs.adapters.file_digest"
local PATHS = "settings.engine.paths"
local LOGGER = "core.logger.engine.shim"
local FAILED = "error dictionary.word_files The words of fr were not downloaded: %s."
local AWAITED = "warn dictionary.word_files The words of fr are not published yet; they are asked for again later."

-- Loaded now with the runner's own logger, so none of them keeps a case's.
for _, name in ipairs({ DOWNLOADS, HTTP, DIGEST, PATHS, "core.fs.engine.no_replace_move", "core.fs.engine.native_directory",
	"core.process.adapters.shell_runner", "core.timing.engine.timings" }) do
	require(name)
end

--- A transfer that settled with a receipt.
local function settled(receipt)
	return {
		is_settled = function() return true end,
		settled_result = function() return receipt end,
		on_settled = function() return true end,
	}
end

--- The digest child, answered at once.
local function digest_double(world)
	return { sha256 = function(path, options, done)
		world.digest_options = options
		local digest = require("core.crypto.engine.sha256").digest(Words.read(path))
		done((digest:gsub(".", function(sign) return string.format("%02x", sign:byte()) end)))
	end }
end

--- The real files transaction, told to the test instead of to the word engine.
local function files_double(world)
	local WordFiles = require(WORD_FILES)
	return { UNFOLLOWED = WordFiles.UNFOLLOWED, new = function(deps)
		deps.defer = function(fn) fn() end
		deps.later = function() end
		deps.arrived = function(code) world.arrived[#world.arrived + 1] = code end
		return WordFiles.new(deps)
	end }
end

--- Asks for the words of French over a transfer, then runs body(world).
--- @param download function download(path) answers what HttpClient.download does.
--- @param body function
local function downloading(download, body)
	Words.with_folder(function(folder)
		local logger, lines = Recorder.logger()
		local world = { asked = {}, arrived = {}, lines = lines, folder = folder .. "/dictionary/words" }
		local client = { download = function(url, headers, path, options, on_progress)
			world.asked[#world.asked + 1] = { url, headers, path, options }
			return download(path, on_progress)
		end }
		Recorder.with_modules({ [WORD_FILES] = false, [LOGGER] = logger }, function()
			Recorder.with_modules({
				[DOWNLOADS] = false, [WORD_FILES] = files_double(world), [HTTP] = client, [DIGEST] = digest_double(world),
				[PATHS] = { data = function(name) return folder .. "/" .. name end },
			}, function()
				world.files = require(DOWNLOADS).files(Words.LISTED, "1.2.3")
				world.files:sync({ "fr" })
				body(world)
			end)
		end)
	end)
end

--- A transfer that writes the published file.
local function published(path)
	Words.write(path, Words.PACKED)
	return true, settled({ ok = true, status = 200 })
end

local function success_cases()
	helpers.it("puts the words of a language in place, checked and unpacked", function()
		downloading(published, function(world)
			helpers.assert_eq(world.arrived, { "fr" })
			helpers.assert_eq(Words.names(world.folder), { Words.NAME })
			helpers.assert_eq(Words.read(world.folder .. "/" .. Words.NAME), Words.TEXT)
			helpers.assert_eq(world.files:stored("fr"), world.folder .. "/" .. Words.NAME)
			world.files:sync({ "fr" })
			helpers.assert_eq(#world.asked, 1, "words in place are not asked for again")
		end)
	end)

	helpers.it("asks for one file of the release, over HTTPS alone and no larger than published", function()
		downloading(published, function(world)
			local url, headers, path, options = (table.unpack or unpack)(world.asked[1])
			local timeout = require("core.timing.engine.timings").ms("adapters", "word_files_timeout_ms")
			helpers.assert_eq({ url, headers, path }, { Words.URL, {}, world.folder .. "/" .. Words.NAME .. ".part.gz" })
			helpers.assert_eq(options, { timeout_ms = timeout, max_download_bytes = #Words.PACKED,
				owner = "dictionary.word_files", https_only = true, failure_log_level = "caller" })
			helpers.assert_eq(world.digest_options, { timeout_ms = timeout, owner = "dictionary.word_files" })
		end)
	end)

	helpers.it("waits for the transfer to release its file, and hears it once", function()
		local told
		local transfer = settled({ ok = true, status = 200 })
		local released = false
		transfer.is_settled = function() return released end
		transfer.on_settled = function(_, listener) told = listener; return true end
		downloading(function(path) Words.write(path, Words.PACKED); return true, transfer end, function(world)
			helpers.assert_eq(world.arrived, {}, "the transfer still holds its file")
			released = true
			told()
			told()
			helpers.assert_eq(world.arrived, { "fr" })
		end)
	end)

	helpers.it("deletes the words of a language no longer written", function()
		downloading(published, function(world)
			world.files:sync({})
			helpers.assert_eq(Words.names(world.folder), {})
		end)
	end)

	helpers.it("downloads nothing in a build that no release published", function()
		Recorder.with_modules({ [WORD_FILES] = { new = function(deps) return deps end }, [DOWNLOADS] = false }, function()
			helpers.assert_eq(require(DOWNLOADS).files(Words.LISTED, nil).offers, {})
			helpers.assert_eq(require(DOWNLOADS).files(Words.LISTED, "1.2.3").offers[1].url, Words.URL)
		end)
	end)
end

local function failure_cases()
	for _, case in ipairs({
		{ "the client refuses it", function() return false, settled({ ok = false, error = "managed curl unavailable" }) end,
			"the download was not admitted: managed curl unavailable" },
		{ "the client refuses it without a reason", function() return false end, "the download was not admitted: no reason" },
		{ "the client raises", function() error("no libcurl", 0) end, "the download was not admitted: no libcurl" },
		{ "it gives no operation", function() return true end, "the download was not admitted: no reason" },
		{ "the transfer breaks", function() return true, settled({ ok = false, error = "reset by peer" }) end, "reset by peer" },
		{ "the server has no such file", function() return true, settled({ ok = true, status = 404 }) end },
		{ "the receipt is missing", function() return true, settled(nil) end, "no result" },
		{ "another file comes", function(path)
			Words.write(path, "a page of the proxy")
			return true, settled({ ok = true, status = 200 })
		end, "the file is not " .. #Words.PACKED .. " bytes" },
		{ "no file was written", function() return true, settled({ ok = true, status = 200 }) end,
			"the file is not " .. #Words.PACKED .. " bytes" },
	}) do
		helpers.it("keeps nothing and says why when " .. case[1], function()
			downloading(case[2], function(world)
				helpers.assert_eq(world.lines[#world.lines], case[3] and FAILED:format(case[3]) or AWAITED)
				helpers.assert_eq(world.arrived, {})
				helpers.assert_eq(Words.names(world.folder), {})
			end)
		end)
	end

	helpers.it("hands the client a progress it does not follow", function()
		local told
		downloading(function(path, on_progress)
			told = on_progress
			return published(path)
		end, function(world)
			helpers.assert_eq({ type(told), select("#", told(1, 2)) }, { "function", 0 })
			helpers.assert_eq(world.arrived, { "fr" })
		end)
	end)

	helpers.it("gives up a transfer it cannot follow, and its file", function()
		for _, on_settled in ipairs({ function() return false end, function() error("closed") end }) do
			local transfer = settled({ ok = true, status = 200 })
			local cancelled = 0
			transfer.on_settled = on_settled
			transfer.cancel = function() cancelled = cancelled + 1 end
			downloading(function(path) Words.write(path, "half"); return true, transfer end, function(world)
				helpers.assert_eq(world.lines[#world.lines],
					FAILED:format(require(WORD_FILES).UNFOLLOWED))
				helpers.assert_eq(cancelled, 1)
				helpers.assert_eq(Words.names(world.folder), {})
			end)
		end
	end)
end

helpers.describe("word downloads (Linux)", function()
	success_cases()
	failure_cases()
end)
