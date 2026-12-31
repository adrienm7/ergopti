--- tests/unit/clipboard/adapters/test_history_storage_refusals.lua

--- ==============================================================================
--- MODULE: Clipboard History Storage Refusals (Linux)
--- DESCRIPTION:
--- What the storage of the history answers when the disk, the loop or the key
--- store refuses: false or nothing, one log line without the content, and no
--- unfinished file left behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Cipher = require("clipboard.adapters.history_cipher")
local Files = require("clipboard.adapters.history_files")
local Key = require("clipboard.adapters.history_key")

local KEY = string.rep("k", 32)

--- A loop whose calls answer at once; `answers` replaces some of them.
local function loop_of(answers)
	return setmetatable(answers, { __index = function(_, name)
		local real = uv[name]
		if name:sub(1, 3) ~= "fs_" then return real end
		return function(...)
			local arguments = { ... }
			local done = arguments[#arguments]
			if type(done) ~= "function" then return real(...) end
			arguments[#arguments] = nil
			local result, failure = real(unpack(arguments))
			done(result == nil and failure or nil, result)
		end
	end })
end

--- Runs a body with a folder of its own, and what the logger was told.
local function in_folder(body)
	local Logger, said = require("core.logger.engine.shim"), {}
	local held, root = Logger.error, assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-clipboard-XXXXXX"))
	Logger.error = function(_, text, ...) said[#said + 1] = text:format(...) end
	local ok, failure = xpcall(function() body(root, said) end, debug.traceback)
	Logger.error = held
	os.execute("rm -rf '" .. root .. "'")
	if not ok then error(failure, 0) end
end

local function files_over(root, answers)
	return Files.new({ folder = root .. "/clipboard", pictures = "pictures", cipher = Cipher.new, uv = loop_of(answers),
		after = function(_, fn) fn() end })
end

helpers.describe("clipboard history files (Linux): what the disk refuses", function()
	helpers.it("keeps nothing in a folder it cannot make", function()
		in_folder(function(root, said)
			local files = files_over(root, { fs_mkdir = function() return nil, "EACCES: permission denied" end })
			helpers.assert_eq(files.write("history", "a line"), false)
			local sealed
			files.pictures.seal(1, "a picture", KEY, function(ok) sealed = ok end)
			helpers.assert_eq(sealed, false)
			helpers.assert_contains(said[1], "EACCES")
			helpers.assert_nil(uv.fs_stat(root .. "/clipboard"))
		end)
	end)

	helpers.it("says that a write failed, and leaves no unfinished file", function()
		in_folder(function(root, said)
			local files = files_over(root, { fs_write = function(_, _, _, done) done("ENOSPC: no space left") end })
			local sealed
			files.pictures.seal(1, "a picture", KEY, function(ok) sealed = ok end)
			helpers.assert_eq(sealed, false)
			helpers.assert_eq(#said, 1)
			helpers.assert_contains(said[1], "ENOSPC")
			helpers.assert_nil(said[1]:find("a picture", 1, true))
			local left = require("core.fs.engine.native_directory").entries(root .. "/clipboard/pictures")
			helpers.assert_eq(#left, 0)
		end)
	end)

	helpers.it("gives no picture whose size cannot be read, and closes its file", function()
		in_folder(function(root)
			local closed = 0
			local answers = {}
			local files = files_over(root, answers)
			files.pictures.seal(1, "a picture", KEY, function(ok) helpers.assert_eq(ok, true) end)
			local seen
			files.pictures.open(1, KEY, function(bytes) seen = bytes end)
			helpers.assert_eq(seen, "a picture", "control: it opens")
			answers.fs_fstat = function(_, done) done("EIO: i/o error") end
			answers.fs_close = function(descriptor, done)
				closed = closed + 1
				uv.fs_close(descriptor)
				done()
			end
			local answered = false
			files.pictures.open(1, KEY, function(bytes) answered, seen = true, bytes end)
			helpers.assert_eq({ answered, closed }, { true, 1 })
			helpers.assert_nil(seen)
		end)
	end)

	helpers.it("opens no file that the history did not seal", function()
		for _, sealed in ipairs({ "", "a picture put there by hand", string.rep("x", 4096) }) do
			local step = Cipher.new(KEY).opening(1, sealed)
			helpers.assert_nil(step())
		end
	end)
end)

helpers.describe("clipboard history key (Linux): a pipe that cannot be closed", function()
	helpers.it("ends the input all the same, so the wait for the store ends", function()
		local held, input, answered = uv.shutdown, nil, 0
		uv.shutdown = function() return nil, "ENOTCONN: socket is not connected" end
		local ok, failure = pcall(function()
			local keys = Key.new({ has_command = function() return true end, probe = function(_, done) done("unlocked") end,
				start_process = function(_, _, options, done)
					input = options.stdin_owner
					local reader = uv.new_pipe(false)
					local pair = uv.pipe({ nonblock = true }, { nonblock = true })
					input.handle:open(pair.write)
					reader:open(pair.read)
					input:on_settled(function()
						answered = answered + 1
						reader:close()
						input.handle:close()
						done({ exit_code = input.result().ok and 0 or 1 })
					end)
					return { started = true }
				end })
			local stored
			keys.set(KEY, function(kept) stored = kept end)
			helpers.assert_eq(input.is_settled(), false, "the text is not written yet")
			for _ = 1, 1000 do
				if stored ~= nil then break end
				uv.run("nowait")
				uv.sleep(1)
			end
			helpers.assert_eq({ stored, answered, input.can_close() }, { true, 1, true })
		end)
		uv.shutdown = held
		if not ok then error(failure, 0) end
	end)
end)
