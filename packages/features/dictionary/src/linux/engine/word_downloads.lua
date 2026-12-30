--- dictionary/engine/word_downloads.lua

--- ==============================================================================
--- MODULE: Word Downloads (Linux)
--- DESCRIPTION:
--- The effects common/dictionary/engine/word_files.lua asks for on this computer: the managed HTTP
--- client (the desktop's proxy policy applies, HTTPS only), the file digest
--- child and the no-replace move, in the private data folder; the file is
--- unpacked in Lua. A build that no release published downloads nothing.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.shim")
local Packed = require("dictionary.engine.words.packed")
local WordFiles = require("dictionary.engine.word_files")

local LOG = "dictionary.word_downloads"
local OWNER = "dictionary.word_files"

--- The kind of a failure that no computer without a network can avoid (managed_network.json).
local OFFLINE = "offline"

--- Calls done once, whichever of its callers comes first.
local function once(done)
	local called = false
	return function(...)
		if called then return end
		called = true
		done(...)
	end
end

--- Why the client took no download: the refusal its operation settled with.
local function refusal_of(operation)
	local read, result = pcall(function() return operation:settled_result() end)
	return tostring(read and type(result) == "table" and result.error or "no reason given")
end

--- Downloads a file through the managed HTTP client and tells done(ok, why, offline) once its transfer is settled.
local function fetch(timeout_ms)
	local HttpClient = require("core.network.adapters.http_client")
	local NetworkFailure = require("core.network.engine.failure")
	local contract = NetworkFailure.canonical_loader(function(rel) return require("core.fs.engine.paths").shared(rel) end,
		FileSystem.read)
	local function is_offline(receipt)
		local report = NetworkFailure.report(contract, receipt, Logger, LOG, "word files")
		return report ~= nil and report.kind == OFFLINE
	end
	return function(url, path, bytes, done)
		done = once(done)
		local called, started, operation = pcall(HttpClient.download, url, {}, path,
			{ timeout_ms = timeout_ms, max_download_bytes = bytes, owner = OWNER, https_only = true }, function() end)
		if not called or started ~= true or type(operation) ~= "table" then
			done(false, "the download was not admitted: " .. (called and refusal_of(operation) or tostring(started)))
			return
		end
		-- The boolean alone does not prove the transfer released its file: its settled receipt does.
		local function settled()
			local observed, closed = pcall(operation.is_settled, operation)
			if not observed or closed ~= true then return end
			local read, result = pcall(operation.settled_result, operation)
			if read and type(result) == "table" and result.ok == true and result.status == 200 then done(true)
			elseif read and type(result) == "table" then
				done(false, tostring(result.error or result.status), is_offline(result.failure_receipt))
			else done(false, "no result") end
		end
		local registered, accepted = pcall(operation.on_settled, operation, settled)
		if not registered or accepted ~= true then
			-- Its end will not be told: it is given up, so that the other languages still come and this one is asked again.
			pcall(operation.cancel, operation)
			done(false, "the end of the download could not be followed")
			return
		end
		settled()
	end
end

--- The names in a folder, nil when it does not exist yet.
local function list(dir)
	local entries = require("core.fs.engine.native_directory").entries(dir)
	if entries == nil then return nil end
	local names = {}
	for _, entry in ipairs(entries) do
		if type(entry) == "table" and entry.kind == "file" then names[#names + 1] = entry.name end
	end
	return names
end

--- The word files of this computer.
--- @param listed table The decoded word_downloads.json.
--- @param version string|nil The release version that runs, nil for a build no release published.
--- @param defer function(fn) Runs fn on a later turn of the daemon's loop.
--- @param later function(fn) Runs fn once, when a failed download may be asked for again.
--- @param arrived function(code) Told once the words of a language are in place.
--- @return table word_files object
function M.files(listed, version, defer, later, arrived)
	local Paths = require("settings.engine.paths")
	local FileDigest = require("core.fs.adapters.file_digest")
	local ShellRunner = require("core.process.adapters.shell_runner")
	local SystemCommands = require("core.process.engine.system_commands")
	local timeout_ms = require("core.timing.engine.timings").ms("adapters", "word_files_timeout_ms")
	local luv = require("luv")
	return WordFiles.new({
		dir = Paths.data("dictionary/words"),
		offers = Packed.offers(listed, version),
		list = list,
		ensure_dir = function(dir)
			return ShellRunner.run(SystemCommands.path("mkdir") .. " -p " .. ShellRunner.quote(dir) .. " 2>/dev/null")
		end,
		fetch = fetch(timeout_ms),
		size = function(path)
			local stat = luv.fs_stat(path)
			return stat and stat.type == "file" and stat.size or nil
		end,
		sha256 = function(path, done)
			FileDigest.sha256(path, { timeout_ms = timeout_ms, owner = OWNER }, done)
		end,
		read = FileSystem.read,
		write = FileSystem.write,
		defer = defer,
		later = later,
		rename = require("core.fs.engine.no_replace_move").move,
		delete = function(path)
			return not FileSystem.exists(path) or FileSystem.delete(path)
		end,
		arrived = arrived,
	})
end

return M
