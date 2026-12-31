--- dictionary/engine/word_downloads.lua

--- ==============================================================================
--- MODULE: Word Downloads (macOS)
--- DESCRIPTION:
--- The effects common/dictionary/engine/word_files.lua asks for on a Mac, and
--- the ports of the word engine shared with the phones: the launcher's native
--- HTTP worker (the system proxy route and trust), hs.hash for the SHA-256;
--- the file is unpacked in Lua. The words go to the Caches folder (macOS may purge it:
--- they come again), what the user's typing taught to the configuration
--- folder. A build that no release published downloads nothing.
---
--- FEATURES & RATIONALE:
--- 1. The worker follows no redirect and a release file is served from
---    another host than its address: this module follows a few, HTTPS only.
--- 2. The size is checked on the answer before anything is written.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.logger")
local NetworkFailure = require("core.network.engine.failure")
local Packed = require("dictionary.engine.words.packed")
local WordFiles = require("dictionary.engine.word_files")

local LOG = "dictionary.word_downloads"

--- How many redirects a download follows: a release address, then its storage.
local REDIRECTS_MOST = 3

-- Draws the menu again, once the menu follows the words that come.
local _redraw = nil

--- Has the menu drawn again when the languages that wait for their words change. A new start of the menu takes the
--- place of the one before.
--- @param redraw function
function M.follow(redraw)
	if type(redraw) ~= "function" then error("word downloads: follow needs the menu's redraw", 2) end
	_redraw = redraw
end

--- The location of a redirect, or nil.
local function location_of(headers)
	for name, value in pairs(type(headers) == "table" and headers or {}) do
		if type(name) == "string" and name:lower() == "location" and type(value) == "string" then return value end
	end
	return nil
end

--- Downloads a file through the launcher's worker, following HTTPS redirects, and tells done(ok, why, offline, status) once.
local function fetch(worker, contract)
	local function is_offline(receipt)
		return NetworkFailure.is_offline(contract, receipt, Logger, LOG, "word files")
	end
	return function(url, path, bytes, done)
		local function get(address, redirects)
			local sent_ok, sent = pcall(worker.get, address, {}, function(result)
				local location = location_of(result.headers)
				if result.status >= 300 and result.status < 400 and location and redirects > 0 then
					if not location:match("^https://") then done(false, "a redirect away from HTTPS") return end
					get(location, redirects - 1)
					return
				end
				if result.status ~= 200 or type(result.body) ~= "string" then
					done(false, "HTTP " .. tostring(result.status) .. " " .. tostring(result.error or ""),
						is_offline(result.failure_receipt), result.status)
				elseif #result.body ~= bytes then
					done(false, string.format("the answer has %d bytes, not %d", #result.body, bytes))
				else
					local written, write_err = FileSystem.write(path, result.body)
					if written == true then done(true) else done(false, tostring(write_err)) end
				end
			end)
			if not sent_ok or sent ~= true then done(false, "the download was refused: " .. tostring(sent)) end
		end
		get(url, REDIRECTS_MOST)
	end
end

--- What each key of the input source in use types, by its W3C code: the letters one hits by mistake are its neighbors.
local function system_key_text(Json, Paths)
	local path = Paths.shared("layouts/data/keycodes/physical_keys.json")
	local keys = Json.decode(assert(FileSystem.read(path), "physical_keys.json missing")).keys
	local SystemLayout = require("keyboard.adapters.system_layout")
	return function(code)
		-- A key that types nothing carries a name (« f1 », « space »), never a letter.
		local typed = SystemLayout.key(keys[code].hs)
		return type(typed) == "string" and utf8.len(typed) == 1 and typed or nil
	end
end

--- The ports of the word engine shared with the phones on this Mac.
--- @param data_dir string The shared dictionary data folder.
--- @return table The ports word_owner.init() takes.
function M.ports(data_dir)
	local Json = require("core.text.engine.json")
	local Crypto = require("core.crypto.crypto")
	local ConfigPaths = require("settings.engine.paths")
	local Updater = require("updater.engine")
	local Timings = require("core.timing.engine.timings")
	local TimerScheduler = require("core.events.timer_scheduler")
	local identity = Updater.build_identity()
	local release = type(identity) == "table" and identity.kind == "release" and identity.version or nil
	local listed = Json.decode(assert(FileSystem.read(data_dir .. "/word_downloads.json"), "word_downloads.json missing"))
	local Paths = require("core.fs.engine.paths")
	local contract = NetworkFailure.canonical_loader(function(rel) return Paths.shared(rel) end, FileSystem.read)
	local worker = require("core.network.adapters.managed_http_worker").new({
		timeout_sec = Timings.ms("adapters", "word_files_timeout_ms") // 1000,
		classify = function(receipt) return contract().classify(receipt, {}) end,
	})
	local function defer(fn)
		local _, committed = TimerScheduler.after(0, fn)
		if committed ~= true then Logger.error(LOG, "A slice of the words could not be scheduled.") end
	end
	local function later(fn)
		local _, committed = TimerScheduler.after(Timings.ms("adapters", "word_files_retry_ms") / 1000, fn)
		if committed ~= true then Logger.error(LOG, "The words still missing cannot be asked for again.") end
	end
	local function files(arrived)
		return WordFiles.new({
			dir = ConfigPaths.cache_dir() .. "/dictionary/words",
			offers = Packed.offers(listed, release),
			list = function(dir)
				if not FileSystem.exists(dir) then return nil end
				local names = require("core.fs.engine.dir").try_entries(dir)
				return names
			end,
			ensure_dir = function(dir) return ConfigPaths.ensure_dir(dir .. "/") == true end,
			fetch = fetch(worker, contract),
			size = function(path)
				local status, attributes = FileSystem.path_status(path)
				return status == "present" and type(attributes) == "table" and attributes.size or nil
			end,
			sha256 = function(path, done)
				local digest = Crypto.sha256_bytes(FileSystem.read(path) or "")
				done(digest ~= "" and digest or nil, digest == "" and "the SHA-256 digest is unavailable" or nil)
			end,
			read = FileSystem.read,
			write = FileSystem.write,
			defer = defer,
			later = later,
			rename = function(from, to) return os.rename(from, to) end,
			delete = function(path) return not FileSystem.exists(path) or FileSystem.delete(path) end,
			arrived = arrived,
		})
	end
	local function now_ms() return TimerScheduler.now_ns() / 1e6 end
	return {
		shared_dir = data_dir,
		read = FileSystem.read,
		decode_json = Json.decode,
		defer = defer,
		changed = function()
			if _redraw ~= nil then _redraw() end
		end,
		now_ms = now_ms,
		statistics = function(owner)
			return require("dictionary.engine.statistics_words").of_driver(data_dir, FileSystem.read,
				require("metrics.engine.reader.word_reader").source(), now_ms, owner)
		end,
		files = files,
		locales = function() return require("core.i18n.engine.i18n").system_locales() end,
		-- The layout the driver emulates, else what the keys of the input source in use type.
		keyboard = function()
			local status = require("layouts.engine.registry.emulation").status()
			return status.active == true and type(status.id) == "string" and status.id or nil
		end,
		key_text = system_key_text(Json, Paths),
	}
end

return M
