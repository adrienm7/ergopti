--- tests/unit/clipboard/adapters/test_history_storage.lua

--- ==============================================================================
--- MODULE: Clipboard History Custody Tests (Linux)
--- DESCRIPTION:
--- Where the history of copies and its key are kept: nothing in clear on the disk,
--- files only their owner can read, the key given to the system's store through
--- its standard input and nowhere else, and nothing left once forgotten. The real
--- files, the real cipher and a stand-in `secret-tool` that writes down what it
--- was given.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Cipher = require("clipboard.adapters.history_cipher")
local Files = require("clipboard.adapters.history_files")
local Key = require("clipboard.adapters.history_key")
local OwnedProcess = require("core.process.adapters.owned_process")

local KEY = string.rep("k", 32)
local LIMIT_MS = 10000

--- Runs the real loop until something is true.
local function wait_for(what, condition)
	-- The loop keeps the time of its last turn, which may be far behind.
	uv.update_time()
	local deadline = uv.now() + LIMIT_MS
	while not condition() do
		uv.run("nowait")
		uv.update_time()
		if uv.now() > deadline then error("timed out: " .. what, 2) end
		uv.sleep(1)
	end
end

local function after(seconds, fn)
	local timer = uv.new_timer()
	timer:start(math.floor(seconds * 1000), 0, function()
		timer:close()
		fn()
	end)
	return timer
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Every file under a folder.
local function files_of(folder)
	local found = {}
	require("core.fs.engine.native_directory").walk(folder, nil, function(path, kind)
		if kind == "file" then found[#found + 1] = path end
	end)
	return found
end

--- Runs a test in its own folder, which is then removed.
local function in_folder(run)
	local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-clipboard-XXXXXX"))
	local ok, failure = pcall(run, root)
	os.execute("rm -rf '" .. root .. "'")
	if not ok then error(failure, 0) end
end

local function open_files(root)
	return Files.new({ folder = root .. "/state/clipboard", pictures = "pictures", cipher = Cipher.new, after = after })
end

helpers.describe("clipboard history cipher", function()
	helpers.it("opens what it sealed, never twice the same line", function()
		local cipher = Cipher.new(KEY)
		local line = cipher.seal("déjà vu 👋\n")
		helpers.assert_true(line ~= cipher.seal("déjà vu 👋\n"))
		helpers.assert_eq(line:find("\n"), nil)
		helpers.assert_eq(cipher.open(line), "déjà vu 👋\n")
	end)

	helpers.it("refuses a changed line and another key", function()
		local cipher = Cipher.new(KEY)
		local line = cipher.seal("a secret")
		local middle = math.floor(#line / 2)
		local other = line:sub(middle, middle) == "A" and "B" or "A"
		helpers.assert_nil(cipher.open(line:sub(1, middle - 1) .. other .. line:sub(middle + 1)))
		helpers.assert_nil(Cipher.new(string.rep("x", 32)).open(line))
		helpers.assert_nil(cipher.open(""))
		helpers.assert_nil(cipher.open("not base64"))
	end)

	local function sealed_picture(id, bytes)
		local pieces = {}
		for piece in Cipher.new(KEY).sealing(id, bytes) do pieces[#pieces + 1] = piece end
		return table.concat(pieces)
	end
	local function opened(id, sealed)
		local step, result = Cipher.new(KEY).opening(id, sealed), true
		while result == true do result = step() end
		return result
	end

	helpers.it("seals a picture block by block and opens only that picture", function()
		for _, size in ipairs({ 1, 1048576, 1048577, 3000000 }) do
			local bytes = string.rep("0123456789", math.ceil(size / 10)):sub(1, size)
			local sealed = sealed_picture(7, bytes)
			helpers.assert_eq(opened(7, sealed) == bytes, true, "size " .. size)
			helpers.assert_eq(sealed:find("0123456789", 1, true), nil)
			helpers.assert_nil(opened(8, sealed), "another picture's file")
			helpers.assert_nil(opened(7, sealed:sub(1, -2)), "a cut file")
			local at = math.floor(#sealed / 2)
			local flipped = string.char((sealed:byte(at) + 1) % 256)
			helpers.assert_nil(opened(7, sealed:sub(1, at - 1) .. flipped .. sealed:sub(at + 1)), "a changed file")
		end
	end)
end)

helpers.describe("clipboard history files", function()
	helpers.it("writes files only the user can read, and none left half written", function()
		in_folder(function(root)
			local files = open_files(root)
			local sealed = nil
			assert(uv.fs_mkdir(root .. "/state", tonumber("755", 8)))
			helpers.assert_true(files.write("history", "one"))
			helpers.assert_true(files.write("history", "two"))
			files.pictures.seal(12, "picture in clear", KEY, function(ok) sealed = ok end)
			wait_for("the writes", function() return sealed ~= nil and files.read("history") == "two" end)
			helpers.assert_true(sealed)
			local folder = root .. "/state/clipboard"
			helpers.assert_eq(uv.fs_stat(folder).mode % 512, tonumber("700", 8))
			local found = files_of(folder)
			helpers.assert_eq(#found, 2)
			for _, path in ipairs(found) do
				helpers.assert_eq(uv.fs_stat(path).mode % 512, tonumber("600", 8), path)
				helpers.assert_eq(read(path):find("in clear", 1, true), nil)
			end
			helpers.assert_eq(files.pictures.list()[1], 12)
			local picture
			files.pictures.open(12, KEY, function(bytes) picture = bytes or false end)
			wait_for("the picture", function() return picture ~= nil end)
			helpers.assert_eq(picture, "picture in clear")
			local missing
			files.pictures.open(13, KEY, function(bytes) missing = bytes == nil end)
			wait_for("the missing picture", function() return missing ~= nil end)
			helpers.assert_true(missing)
		end)
	end)

	helpers.it("lets no write under way survive what forgets it", function()
		in_folder(function(root)
			local files, called = open_files(root), false
			assert(uv.fs_mkdir(root .. "/state", tonumber("755", 8)))
			files.write("history", "a line")
			files.pictures.seal(5, string.rep("p", 2500000), KEY, function() called = true end)
			helpers.assert_true(files.delete("history"))
			helpers.assert_true(files.pictures.delete(5))
			local settled = false
			after(0.3, function() settled = true end)
			wait_for("the loop", function() return settled end)
			helpers.assert_eq(#files_of(root), 0)
			helpers.assert_eq(called, false)
		end)
	end)

	helpers.it("finishes at the end of the session what was being written", function()
		in_folder(function(root)
			local files = open_files(root)
			assert(uv.fs_mkdir(root .. "/state", tonumber("755", 8)))
			files.write("history", "first")
			files.write("history", "last")
			files.pictures.seal(3, "picture in clear", KEY, function() end)
			files.finish()
			helpers.assert_eq(files.read("history"), "last")
			helpers.assert_eq(files.pictures.list()[1], 3)
			files.write("history", "after")
			helpers.assert_eq(files.read("history"), "after")
			local settled = false
			after(0.2, function() settled = true end)
			wait_for("the loop", function() return settled end)
			helpers.assert_eq(files.read("history"), "after")
			helpers.assert_eq(#files_of(root), 2)
		end)
	end)

	helpers.it("removes what a crash left half written", function()
		in_folder(function(root)
			assert(uv.fs_mkdir(root .. "/state", tonumber("755", 8)))
			assert(uv.fs_mkdir(root .. "/state/clipboard", tonumber("700", 8)))
			local left = root .. "/state/clipboard/history.1-1.tmp"
			local file = assert(io.open(left, "wb"))
			file:write("half")
			file:close()
			open_files(root).read("history")
			helpers.assert_nil(read(left))
		end)
	end)
end)

--- A `secret-tool` that keeps one item in a file and writes down its arguments and
--- its environment.
local STAND_IN = [[
import os, sys
root = %q
with open(root + "/seen", "a") as seen:
	seen.write(" ".join(sys.argv[1:]) + "\n" + "\n".join(k + "=" + v for k, v in os.environ.items()) + "\n")
item, command = root + "/item", sys.argv[1]
def pairs(words): return set(zip(words[0::2], words[1::2]))
if command == "store":
	data = sys.stdin.read()
	open(item, "w").write(data)
	open(root + "/attributes", "w").write("\n".join(sys.argv[3:]))
elif command == "lookup":
	if not os.path.exists(item) or os.path.exists(root + "/locked"): sys.exit(1)
	sys.stdout.write(open(item).read())
elif command == "search":
	if os.path.exists(item): print("[/org/freedesktop/secrets/collection/login/1]")
elif command == "clear":
	if not os.path.exists(item): sys.exit(1)
	if not pairs(sys.argv[2:]) <= pairs(open(root + "/attributes").read().split("\n")): sys.exit(1)
	os.remove(item)
]]

local function key_store(root, state)
	local script = assert(io.open(root .. "/secret-tool.py", "w"))
	script:write((STAND_IN:format(root)))
	script:close()
	return Key.new({
		has_command = function() return true end,
		probe = function(_, done) done(state or "unlocked") end,
		start_process = function(tool, args, options, callback)
			helpers.assert_eq(tool, "secret-tool")
			local argv = { root .. "/secret-tool.py" }
			for _, value in ipairs(args) do argv[#argv + 1] = value end
			return OwnedProcess.start("/usr/bin/python3", argv, options, callback)
		end,
	})
end

--- Asks one thing of the store and waits for its answer.
local function ask(call, ...)
	local answer
	local arguments = { ... }
	arguments[#arguments + 1] = function(...) answer = { ... } end
	call(unpack(arguments))
	wait_for("the key store", function() return answer ~= nil end)
	return answer[1], answer[2]
end

helpers.describe("clipboard history cipher: what is already on the disk", function()
	helpers.it("opens a line an earlier version sealed", function()
		-- Computed apart from the driver, with the contexts the first version derived its keys with.
		local sealed = "AAECAwQFBgcICQoLDA0ODzYJys5dXkVMrUfKWcXHzbfD8wNsPEftaWz+eX9JyyUpKrX8id2LOCu+30aM"
			.. "xrhFtuymdEOdYj6/NJX8l4YMTKs="
		local key = {}
		for byte = 0, 31 do key[#key + 1] = string.char(byte) end
		helpers.assert_eq(Cipher.new(table.concat(key)).open(sealed), "kept since the first version")
	end)
end)

helpers.describe("clipboard history key", function()
	helpers.it("keeps the key in the store, and shows it to nobody on the way", function()
		in_folder(function(root)
			local keys = key_store(root)
			local key = assert(Cipher.random_bytes(32))
			local none, reason = ask(keys.get)
			helpers.assert_nil(none)
			helpers.assert_eq(reason, "absent")
			helpers.assert_true((ask(keys.set, key)))
			helpers.assert_eq((ask(keys.get)) == key, true)
			local encoded = read(root .. "/item")
			helpers.assert_true(#encoded >= 44)
			local seen = read(root .. "/seen")
			helpers.assert_contains(seen, "store --label=")
			helpers.assert_eq(seen:find(encoded, 1, true), nil, "neither an argument nor the environment holds the key")
			helpers.assert_eq(seen:find(key, 1, true), nil)
			helpers.assert_true((ask(keys.forget)))
			helpers.assert_nil(read(root .. "/item"))
			helpers.assert_true((ask(keys.forget)), "a key already gone is forgotten")
		end)
	end)

	helpers.it("never takes a locked keyring for one without a key", function()
		in_folder(function(root)
			local keys = key_store(root)
			helpers.assert_true((ask(keys.set, KEY)))
			assert(io.open(root .. "/locked", "w")):close()
			local none, reason = ask(keys.get)
			helpers.assert_nil(none)
			helpers.assert_true(reason ~= "absent", "a new key would lose the history")
			local before = read(root .. "/seen")
			none, reason = ask(key_store(root, "locked").get)
			helpers.assert_nil(none)
			helpers.assert_true(reason ~= "absent")
			none, reason = ask(key_store(root, "none").get)
			helpers.assert_nil(none)
			helpers.assert_true(reason ~= "absent")
			helpers.assert_eq(read(root .. "/seen"), before, "nothing is asked that would open a prompt")
		end)
	end)

	helpers.it("goes with its files when the uninstall erases everything", function()
		in_folder(function(root)
			helpers.assert_true((ask(key_store(root).set, KEY)))
			local Uninstall = require("menu.ui.transactions.uninstall")
			local Paths = require("settings.engine.paths")
			local commands = {}
			local fields = { "S" }
			for _ = 2, 20 do fields[#fields + 1] = "7" end
			helpers.assert_true(Uninstall.run({
				root = "/home/user/prefix/lib/ergopti/linux", title = "T", confirmation = "C", failure = "F",
				missing_program = "M {1}", paths = Paths, i18n = { get = function(key) return key end },
				run = function(command) commands[#commands + 1] = command; return true end,
				read = function() return "123 (daemon) " .. table.concat(fields, " ") end,
				getenv = function() return nil end, confirm = function() return true end,
				ask = function() return true end, fail = function() error("the uninstall was refused") end,
				quit = function() end,
			}))
			local worker = commands[#commands]
			local folder, held = require("clipboard.engine.history_owner").folder(), false
			local named = 0
			for erased in worker:gmatch(" %-%-erase%-data '([^']+)'") do
				named = named + 1
				held = held or folder:sub(1, #erased + 1) == erased .. "/"
			end
			helpers.assert_true(named > 0, "control: the worker is told which folders to erase")
			helpers.assert_true(held, "its files are in a folder that is erased")
			-- What uninstall.sh gives to secret-tool: every item that has this attribute.
			local name, value = worker:match(" %-%-erase%-secrets '([^']+)' '([^']+)'")
			local cleared
			OwnedProcess.start("/usr/bin/python3", { root .. "/secret-tool.py", "clear", name, value }, { owner = "test-clear", timeout_ms = LIMIT_MS },
				function(result) cleared = result.exit_code end)
			wait_for("the erasure", function() return cleared ~= nil end)
			helpers.assert_eq(cleared, 0)
			helpers.assert_nil(read(root .. "/item"), "the key is gone")
		end)
	end)
end)
