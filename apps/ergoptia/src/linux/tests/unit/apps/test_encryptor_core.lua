--- tests/unit/apps/test_encryptor_core.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Tests
--- DESCRIPTION:
--- Runs the Linux Encryptor's conversion with the real openssl over the shared
--- vectors (_shared/tests/corpus/encryptor/vectors.json): every container the
--- other drivers write decrypts here, the former untagged ones included, a file
--- encrypted here decrypts back, the destination names are the macOS ones, a
--- wrong password is always refused (one that passes the CBC padding included)
--- and leaves an approved destination untouched, a former container never
--- replaces a file, and neither the password nor the derived key enters a
--- command line. The flow the user sees runs with scripted dialogs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local quote = require("core.text.engine.utils_core").shell_quote

local FORMAT = Core.load_format()
local VECTORS = (function()
	local file = assert(io.open(Paths.shared("tests/corpus/encryptor/vectors.json"), "rb"))
	local raw = file:read("*a")
	file:close()
	return Json.decode(raw)
end)()

local function from_hex(hex) return (hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)) end
local function to_hex(bytes) return (bytes:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end

local function work_dir()
	local pipe = assert(io.popen("mktemp -d"))
	local dir = pipe:read("*l")
	pipe:close()
	return dir
end
local function write(path, bytes) local f = assert(io.open(path, "wb")); f:write(bytes); f:close() end
local function read(path) local f = io.open(path, "rb"); if not f then return nil end local b = f:read("*a"); f:close(); return b end
local function cleanup(dir) os.execute("rm -rf " .. quote(dir)) end

local function openssl_available()
	local status = os.execute("command -v openssl >/dev/null 2>&1")
	return status == true or status == 0
end

helpers.describe("Linux Encryptor (shared container)", function()
	helpers.it("encryptor: names destinations as the macOS Encryptor does", function()
		for _, case in ipairs(VECTORS.names) do
			if not case.source:find("\\", 1, true) then
				local mode, destination = Core.destination(FORMAT, case.source)
				helpers.assert_eq(mode, case.mode, case.source)
				helpers.assert_eq(destination, case.destination, case.source)
			end
		end
	end)

	helpers.it("encryptor: passes the shared cipher, KDF and iterations to openssl", function()
		local words = table.concat(Core.openssl_words(FORMAT, "encrypt", "in", "out", "/p"), " ")
		helpers.assert_contains(words, "-aes-256-cbc -pbkdf2 -iter 600000 -md sha256 -p")
		helpers.assert_contains(words, "-pass file:/p")
	end)

	helpers.it("encryptor: names the header every driver writes", function()
		helpers.assert_eq(to_hex(Core.header(FORMAT)), "4572676f707469456e630201000927c0")
		helpers.assert_eq(Core.kind(FORMAT, from_hex(VECTORS.containers[1].container_hex)), "current")
		helpers.assert_eq(Core.kind(FORMAT, from_hex(VECTORS.legacy_containers[1].container_hex)), "legacy")
		helpers.assert_eq(Core.kind(FORMAT, "plain text"), "foreign")
	end)

	if not openssl_available() then return end

	helpers.it("encryptor: decrypts every shared container to its plaintext", function()
		local dir = work_dir()
		for _, group in ipairs({ "containers", "legacy_containers" }) do
			for _, vector in ipairs(VECTORS[group]) do
				write(dir .. "/v.enc", from_hex(vector.container_hex))
				os.remove(dir .. "/v")
				local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/v.enc", dir .. "/v", vector.password, "openssl")
				helpers.assert_true(ok, group .. " " .. vector.id .. ": " .. tostring(reason))
				helpers.assert_eq(to_hex(read(dir .. "/v")), vector.plaintext_hex, group .. " " .. vector.id)
			end
		end
		cleanup(dir)
	end)

	helpers.it("(encryptor-wrong-password-always-refused) refuses a wrong password that passes the CBC padding", function()
		local dir = work_dir()
		local index = VECTORS.padding_container + 1
		write(dir .. "/v.enc", from_hex(VECTORS.containers[index].container_hex))
		write(dir .. "/v", "previous bytes")
		local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/v.enc", dir .. "/v", VECTORS.padding_wrong_password, "openssl")
		helpers.assert_true(not ok, "the tag refuses what the padding let through")
		helpers.assert_eq(reason, "command_exited_nonzero")
		helpers.assert_eq(read(dir .. "/v"), "previous bytes")
		-- The former container had only its padding: the same password decodes garbage there.
		write(dir .. "/old.enc", from_hex(VECTORS.legacy_containers[index].container_hex))
		helpers.assert_true((Core.convert(FORMAT, "decrypt", dir .. "/old.enc", dir .. "/old", VECTORS.padding_wrong_password, "openssl")))
		helpers.assert_eq(to_hex(read(dir .. "/old")), VECTORS.padding_legacy_plaintext_hex)
		cleanup(dir)
	end)

	helpers.it("(encryptor-wrong-password-always-refused) refuses every one of many wrong passwords", function()
		local cheap = {}
		for key, value in pairs(FORMAT) do cheap[key] = value end
		cheap.iterations = 1000
		local dir = work_dir()
		write(dir .. "/a", "seventeen bytes!!")
		helpers.assert_true((Core.convert(cheap, "encrypt", dir .. "/a", dir .. "/a.enc", "right", "openssl")))
		write(dir .. "/out", "previous bytes")
		for index = 1, 48 do
			local ok = Core.convert(cheap, "decrypt", dir .. "/a.enc", dir .. "/out", "wrong-" .. index, "openssl")
			helpers.assert_true(not ok, "wrong-" .. index .. " must be refused")
		end
		helpers.assert_eq(read(dir .. "/out"), "previous bytes")
		helpers.assert_true((Core.convert(cheap, "decrypt", dir .. "/a.enc", dir .. "/out", "right", "openssl")))
		helpers.assert_eq(read(dir .. "/out"), "seventeen bytes!!")
		cleanup(dir)
	end)

	helpers.it("(encryptor-wrong-password-always-refused) refuses a tampered or truncated container", function()
		local dir = work_dir()
		local vector = VECTORS.containers[2]
		local sealed = from_hex(vector.container_hex)
		for _, offset in ipairs({ 13, 21, #sealed - 32, #sealed }) do
			local byte = sealed:byte(offset)
			write(dir .. "/v.enc", sealed:sub(1, offset - 1) .. string.char((byte + 1) % 256) .. sealed:sub(offset + 1))
			local ok = Core.convert(FORMAT, "decrypt", dir .. "/v.enc", dir .. "/v", vector.password, "openssl")
			helpers.assert_true(not ok, "a changed byte at " .. offset .. " is refused")
		end
		write(dir .. "/v.enc", sealed:sub(1, -17))
		helpers.assert_true(not Core.convert(FORMAT, "decrypt", dir .. "/v.enc", dir .. "/v", vector.password, "openssl"))
		helpers.assert_eq(read(dir .. "/v"), nil, "nothing is written")
		cleanup(dir)
	end)

	helpers.it("(encryptor-legacy-keeps-destination) a former container never replaces an existing file", function()
		local dir = work_dir()
		local vector = VECTORS.legacy_containers[VECTORS.padding_container + 1]
		write(dir .. "/old.enc", from_hex(vector.container_hex))
		write(dir .. "/old", "valuable")
		for _, password in ipairs({ VECTORS.padding_wrong_password, vector.password }) do
			local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/old.enc", dir .. "/old", password, "openssl")
			helpers.assert_true(not ok)
			helpers.assert_eq(reason, "legacy_keeps_destination")
		end
		helpers.assert_eq(read(dir .. "/old"), "valuable")
		local pipe = io.popen("ls -A " .. quote(dir))
		local listing = pipe:read("*a")
		pipe:close()
		helpers.assert_eq(listing, "old\nold.enc\n", "no stage is left")
		-- Saving again writes the tagged container.
		helpers.assert_true((Core.convert(FORMAT, "encrypt", dir .. "/old", dir .. "/old.enc", "pw", "openssl")))
		helpers.assert_eq(Core.kind(FORMAT, read(dir .. "/old.enc")), "current")
		cleanup(dir)
	end)

	helpers.it("(encryptor-legacy-keeps-destination) the flow names the former container, not a wrong password", function()
		local dir = work_dir()
		local vector = VECTORS.legacy_containers[1]
		write(dir .. "/old.enc", from_hex(vector.container_hex))
		write(dir .. "/old", "valuable")
		local errors = {}
		local outcomes = Core.run({ dir .. "/old.enc" }, {
			dialogs = {
				entry = function() return vector.password end,
				message = function(kind, _, text) if kind == "error" then errors[#errors + 1] = text end return true end,
				question = function() return true end,
			},
			t = function(key) return key end, format = FORMAT, openssl = "openssl", reveal = function() end,
		})
		helpers.assert_eq(outcomes, { "failed" })
		helpers.assert_eq(errors[1], "apps.encryptor.err_legacy_keeps_destination\n\n" .. dir .. "/old")
		helpers.assert_eq(read(dir .. "/old"), "valuable")
		cleanup(dir)
	end)

	helpers.it("encryptor: writes a container that decrypts back and carries the shared header", function()
		local dir = work_dir()
		local plaintext = "Bonjour ✓\0binary\255"
		write(dir .. "/note.txt", plaintext)
		helpers.assert_true((Core.convert(FORMAT, "encrypt", dir .. "/note.txt", dir .. "/note.txt.enc", "pässwörd", "openssl")))
		local container = read(dir .. "/note.txt.enc")
		helpers.assert_eq(container:sub(1, 16), Core.header(FORMAT))
		helpers.assert_eq(container:sub(17, 24), FORMAT.envelope_magic)
		helpers.assert_true((Core.convert(FORMAT, "decrypt", dir .. "/note.txt.enc", dir .. "/back", "pässwörd", "openssl")))
		helpers.assert_eq(read(dir .. "/back"), plaintext)
		cleanup(dir)
	end)

	helpers.it("encryptor: leaves an approved destination intact when the password is wrong", function()
		local dir = work_dir()
		local vector = VECTORS.containers[1]
		write(dir .. "/v.enc", from_hex(vector.container_hex))
		write(dir .. "/v", "previous bytes")
		local ok = Core.convert(FORMAT, "decrypt", dir .. "/v.enc", dir .. "/v", VECTORS.wrong_password, "openssl")
		helpers.assert_true(not ok)
		helpers.assert_eq(read(dir .. "/v"), "previous bytes")
		local pipe = io.popen("ls -A " .. quote(dir))
		local listing = pipe:read("*a")
		pipe:close()
		helpers.assert_eq(listing, "v\nv.enc\n")
		cleanup(dir)
	end)

	helpers.it("(bap-001-folder-destination) refuses a folder destination instead of reporting success", function()
		local dir = work_dir()
		local vector = VECTORS.containers[1]
		write(dir .. "/v.enc", from_hex(vector.container_hex))
		os.execute("mkdir " .. quote(dir .. "/v"))
		local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/v.enc", dir .. "/v", vector.password, "openssl")
		helpers.assert_true(not ok, "the folder is not replaced")
		helpers.assert_eq(reason, "destination_is_folder")
		local pipe = io.popen("ls -A " .. quote(dir .. "/v"))
		local listing = pipe:read("*a")
		pipe:close()
		helpers.assert_eq(listing, "", "no stage is left inside the folder")
		cleanup(dir)
	end)

	helpers.it("encryptor: never puts the password in a command line", function()
		local dir = work_dir()
		write(dir .. "/a", "x")
		local secret = "s3ntinel-'pw $HOME é"
		local seen = {}
		local execute, popen = os.execute, io.popen
		os.execute = function(command) seen[#seen + 1] = command; return execute(command) end
		io.popen = function(command, mode) seen[#seen + 1] = command; return popen(command, mode) end
		local ok, err = pcall(Core.convert, FORMAT, "encrypt", dir .. "/a", dir .. "/a.enc", secret, "openssl")
		local back_ok, back = pcall(Core.convert, FORMAT, "decrypt", dir .. "/a.enc", dir .. "/b", secret, "openssl")
		os.execute, io.popen = execute, popen
		helpers.assert_true(ok and err, tostring(err))
		helpers.assert_true(back_ok and back, tostring(back))
		helpers.assert_eq(read(dir .. "/b"), "x")
		for _, command in ipairs(seen) do
			helpers.assert_true(not command:find("s3ntinel", 1, true), "password in: " .. command)
			-- the derived key and the HMAC keys are 32-byte values, 64 hex digits
			helpers.assert_true(not command:find("%x" .. string.rep("%x", 63)), "key material in: " .. command)
		end
		cleanup(dir)
	end)

	helpers.it("(bap-007-failure-reason) a refused write names its reason; a wrong password does not", function()
		local dir = work_dir()
		local vector = VECTORS.containers[1]
		write(dir .. "/v.enc", from_hex(vector.container_hex))
		write(dir .. "/w.enc", from_hex(vector.container_hex))
		os.execute("mkdir " .. quote(dir .. "/v"))
		local answers = { vector.password, VECTORS.wrong_password }
		local errors = {}
		local dialogs = {
			entry = function() return table.remove(answers, 1) end,
			message = function(kind, _, text) if kind == "error" then errors[#errors + 1] = text end return true end,
			question = function() return true end,
			file = function() error("no picker expected") end,
		}
		local outcomes = Core.run({ dir .. "/v.enc", dir .. "/w.enc" }, {
			dialogs = dialogs, t = function(key) return key end, format = FORMAT, openssl = "openssl",
			reveal = function() end,
		})
		helpers.assert_eq(outcomes, { "failed", "failed" })
		helpers.assert_eq(errors[1], "apps.encryptor.err_decrypt_failed\n\napps.encryptor.reason_destination_folder")
		helpers.assert_eq(errors[2], "apps.encryptor.err_decrypt_failed", "the wrong password keeps the plain message")
		cleanup(dir)
	end)

	helpers.it("encryptor: runs the dialog sequence: confirm, mismatch retry, convert, reveal", function()
		local dir = work_dir()
		write(dir .. "/doc.pdf", "pdf bytes")
		local answers = { "one", "two", "pw", "pw" }
		local log = {}
		local dialogs = {
			entry = function(_, text) log[#log + 1] = "entry:" .. text; return table.remove(answers, 1) end,
			message = function(kind, _, text) log[#log + 1] = kind .. ":" .. text; return true end,
			question = function(_, text) log[#log + 1] = "question:" .. text; return true end,
			file = function() error("no picker expected") end,
		}
		local revealed
		local outcomes = Core.run({ dir .. "/doc.pdf" }, {
			dialogs = dialogs, t = function(key) return key end, format = FORMAT, openssl = "openssl",
			reveal = function(path) revealed = path end,
		})
		helpers.assert_eq(outcomes[1], "done")
		helpers.assert_eq(log[3], "warning:apps.encryptor.err_password_mismatch")
		helpers.assert_eq(revealed, dir .. "/doc.pdf.enc")
		helpers.assert_true((Core.convert(FORMAT, "decrypt", dir .. "/doc.pdf.enc", dir .. "/check", "pw", "openssl")))
		helpers.assert_eq(read(dir .. "/check"), "pdf bytes")
		cleanup(dir)
	end)

	helpers.it("encryptor: asks before overwriting and stops on cancel", function()
		local dir = work_dir()
		write(dir .. "/doc", "a")
		write(dir .. "/doc.enc", "keep")
		local asked = false
		local outcomes = Core.run({ dir .. "/doc" }, {
			dialogs = {
				question = function() asked = true; return false end,
				entry = function() error("no password after a refused overwrite") end,
			},
			t = function(key) return key end, format = FORMAT, openssl = "openssl", reveal = function() end,
		})
		helpers.assert_true(asked)
		helpers.assert_eq(outcomes[1], "cancelled")
		helpers.assert_eq(read(dir .. "/doc.enc"), "keep")
		cleanup(dir)
	end)
end)
