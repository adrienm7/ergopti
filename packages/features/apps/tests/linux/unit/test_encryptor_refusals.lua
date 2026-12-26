--- tests/unit/apps/test_encryptor_refusals.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Conversion Refusals
--- DESCRIPTION:
--- Every step of a conversion can fail: OpenSSL, the digest, a program of the
--- system or the filesystem. Each failure answers its own reason, leaves the
--- user's files as they were, and removes the stages and the private folder
--- that held the password. A wrapper around the real openssl plays the faults.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local Commands = require("core.process.engine.system_commands")
local quote = require("core.text.engine.utils_core").shell_quote

local FORMAT = {}
for key, value in pairs(Core.load_format()) do FORMAT[key] = value end
FORMAT.iterations = 1000

local function write(path, bytes) local f = assert(io.open(path, "wb")); f:write(bytes); f:close() end
local function read(path) local f = io.open(path, "rb"); if not f then return nil end local b = f:read("*a"); f:close(); return b end
local function output_of(command)
	local pipe = assert(io.popen(command))
	local text = pipe:read("*a")
	pipe:close()
	return text
end
local REAL = output_of("command -v openssl"):gsub("\n$", "")

--- A scratch folder holding « plain », removed afterwards.
local function scratch(body)
	local dir = output_of("mktemp -d"):gsub("\n$", "")
	write(dir .. "/plain", "secret")
	local ok, err = pcall(body, dir)
	os.execute("rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end

local function listing(dir) return output_of("ls -A " .. quote(dir)) end

local DIRNAME, CAT, LS, TR, GREP = helpers.program("dirname"), helpers.program("cat"), helpers.program("ls"),
	helpers.program("tr"), helpers.program("grep")

--- An openssl that records each call and the private folder's content then,
--- and runs « before » (shell) first. $n numbers the digest calls.
local function openssl(dir, before)
	local path = dir .. "/.openssl"
	write(path, table.concat({
		"#!/bin/sh",
		"case $1 in enc) for w; do case $w in file:*) p=${w#file:}; " .. DIRNAME .. " \"$p\" > " .. quote(dir .. "/.private") .. ";; esac; done;; esac",
		"private=$(" .. CAT .. " " .. quote(dir .. "/.private") .. ")",
		"echo \"$1 $(" .. LS .. " \"$private\" | " .. TR .. " '\\n' ' ')\" >> " .. quote(dir .. "/.calls"),
		"n=$(" .. GREP .. " -c '^dgst' " .. quote(dir .. "/.calls") .. ")",
		before or "",
		"exec " .. quote(REAL) .. " \"$@\"",
	}, "\n") .. "\n")
	os.execute("chmod 755 " .. quote(path))
	return path
end

local function private_folder(dir) local text = read(dir .. "/.private"); return text and (text:gsub("\n$", "")) end
local function gone(path) return os.execute("test -e " .. quote(path)) ~= 0 and os.execute("test -e " .. quote(path)) ~= true end

--- The folder shows only the named files beside the wrapper's own notes.
local function assert_clean(dir, expected)
	local found = {}
	for name in listing(dir):gmatch("[^\n]+") do
		if name ~= ".openssl" and name ~= ".private" and name ~= ".calls" then found[#found + 1] = name end
	end
	table.sort(found)
	helpers.assert_eq(found, expected)
	local private = private_folder(dir)
	if private then helpers.assert_true(gone(private), "the private folder is left: " .. private) end
end

--- Replaces the programs the core runs, by name, around the body.
local function with_programs(replacements, body)
	local path = Commands.path
	Commands.path = function(name) return replacements[name] or path(name) end
	local ok, err = pcall(body)
	Commands.path = path
	if not ok then error(err, 0) end
end

local function program(dir, name, script)
	local path = dir .. "/." .. name
	write(path, "#!/bin/sh\n" .. script .. "\n")
	os.execute("chmod 755 " .. quote(path))
	return path
end

--- Encrypts « plain » to « out » with a faulty openssl and expects a refusal.
local function assert_seal_refused(before, reason)
	scratch(function(dir)
		write(dir .. "/out", "previous bytes")
		local ok, got = Core.convert(FORMAT, "encrypt", dir .. "/plain", dir .. "/out", "pw", openssl(dir, before))
		helpers.assert_eq(ok, false, before)
		helpers.assert_eq(got, reason, before)
		helpers.assert_eq(read(dir .. "/out"), "previous bytes", before)
		assert_clean(dir, { "out", "plain" })
	end)
end

local function sealed(dir)
	helpers.assert_true((Core.convert(FORMAT, "encrypt", dir .. "/plain", dir .. "/box.enc", "pw", REAL)))
end

helpers.describe("Linux Encryptor refusals (encryptor-refusals)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end

	helpers.it("refuses an OpenSSL that fails or prints no usable key", function()
		assert_seal_refused("[ $1 = enc ] && exit 1", "command_exited_nonzero")
		local key, iv = string.rep("a", 64), string.rep("b", 32)
		for _, printed in ipairs({ "", "key=" .. key, "iv =" .. iv, "key=" .. key:sub(3) .. "\\niv =" .. iv,
			"key=" .. key .. "\\niv =" .. iv:sub(3) }) do
			assert_seal_refused("[ $1 = enc ] && { printf '" .. printed .. "\\n'; exit 0; }", "command_exited_nonzero")
		end
	end)

	helpers.it("refuses a digest that fails or is short, at every step of the tag", function()
		-- 1 and 2 key the tag, 3 and 4 compute it.
		for step = 1, 4 do
			assert_seal_refused("[ $1 = dgst ] && [ $n -eq " .. step .. " ] && exit 1", "command_exited_nonzero")
			assert_seal_refused("[ $1 = dgst ] && [ $n -eq " .. step .. " ] && { echo short; exit 0; }", "command_exited_nonzero")
		end
		-- 5 and 6 verify the written container.
		for step = 5, 6 do
			assert_seal_refused("[ $1 = dgst ] && [ $n -eq " .. step .. " ] && exit 1", "open_failed")
		end
		assert_seal_refused("[ $1 = dgst ] && [ $n -eq 6 ] && { printf '%032d' 0; exit 0; }", "open_failed")
	end)

	helpers.it("removes the printed key before it computes anything from it", function()
		scratch(function(dir)
			local wrapper = openssl(dir)
			helpers.assert_true((Core.convert(FORMAT, "encrypt", dir .. "/plain", dir .. "/box.enc", "pw", wrapper)))
			helpers.assert_true((Core.convert(FORMAT, "decrypt", dir .. "/box.enc", dir .. "/back", "pw", wrapper)))
			local digests = 0
			for line in read(dir .. "/.calls"):gmatch("[^\n]+") do
				if line:find("^dgst") then
					digests = digests + 1
					helpers.assert_contains(line, "password")
					helpers.assert_eq(line:find("params", 1, true), nil, line)
				end
			end
			helpers.assert_true(digests > 0)
			assert_clean(dir, { "back", "box.enc", "plain" })
		end)
	end)

	helpers.it("refuses a tag input a program could not write whole", function()
		scratch(function(dir)
			local head = program(dir, "head", "/usr/bin/head \"$@\"; exit 1")
			with_programs({ head = head }, function()
				local ok, reason = Core.convert(FORMAT, "encrypt", dir .. "/plain", dir .. "/out", "pw", openssl(dir))
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "command_exited_nonzero")
			end)
			assert_clean(dir, { ".head", "plain" })
		end)
	end)

	helpers.it("refuses a container it cannot assemble", function()
		scratch(function(dir)
			local cat = program(dir, "cat", "[ $# -eq 2 ] && exit 1; exec /usr/bin/cat \"$@\"")
			with_programs({ cat = cat }, function()
				local ok, reason = Core.convert(FORMAT, "encrypt", dir .. "/plain", dir .. "/out", "pw", openssl(dir))
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "open_failed")
			end)
			assert_clean(dir, { ".cat", "plain" })
		end)
	end)

	helpers.it("refuses a written container that grew beyond its tag", function()
		scratch(function(dir)
			local open = io.open
			io.open = function(path, mode)
				local file = open(path, mode)
				if mode ~= "ab" or not file then return file end
				return {
					write = function(_, bytes) return file:write(bytes, "junk") end,
					close = function() return file:close() end,
				}
			end
			local ran, ok, reason = pcall(Core.convert, FORMAT, "encrypt", dir .. "/plain", dir .. "/out", "pw", openssl(dir))
			io.open = open
			helpers.assert_true(ran)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "open_failed")
			assert_clean(dir, { "plain" })
		end)
	end)

	helpers.it("refuses a decryption whose OpenSSL or digest fails, tagged or not", function()
		scratch(function(dir)
			sealed(dir)
			local sealed_bytes = read(dir .. "/box.enc")
			local faults = { "[ $1 = enc ] && exit 1", "[ $1 = enc ] && exit 0", "[ $1 = dgst ] && exit 1" }
			for _, before in ipairs(faults) do
				local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/box.enc", dir .. "/out", "pw", openssl(dir, before))
				helpers.assert_eq(ok, false, before)
				helpers.assert_eq(reason, "command_exited_nonzero", before)
				assert_clean(dir, { "box.enc", "plain" })
			end
			-- The bare envelope inside the container is the former format.
			write(dir .. "/old.enc", sealed_bytes:sub(#Core.header(FORMAT) + 1, -FORMAT.mac_bytes - 1))
			for _, before in ipairs({ faults[1], faults[2] }) do
				local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/old.enc", dir .. "/out", "pw", openssl(dir, before))
				helpers.assert_eq(ok, false, before)
				helpers.assert_eq(reason, "command_exited_nonzero", before)
				assert_clean(dir, { "box.enc", "old.enc", "plain" })
			end
			helpers.assert_true((Core.convert(FORMAT, "decrypt", dir .. "/old.enc", dir .. "/out", "pw", openssl(dir))))
			helpers.assert_eq(read(dir .. "/out"), "secret")
		end)
	end)

	helpers.it("refuses a truncated container before OpenSSL reads it", function()
		scratch(function(dir)
			sealed(dir)
			local bytes = read(dir .. "/box.enc")
			local header = #Core.header(FORMAT)
			local prefix = bytes:sub(1, header + #FORMAT.envelope_magic + FORMAT.salt_bytes)
			local tag = bytes:sub(-FORMAT.mac_bytes)
			for _, cipher_bytes in ipairs({ 0, 8, 17 }) do
				write(dir .. "/cut.enc", prefix .. string.rep("x", cipher_bytes) .. tag)
				os.remove(dir .. "/.calls")
				local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/cut.enc", dir .. "/out", "pw", openssl(dir))
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "command_exited_nonzero", cipher_bytes .. " cipher bytes")
				helpers.assert_eq(read(dir .. "/.calls"), nil, cipher_bytes .. " cipher bytes")
			end
		end)
	end)

	helpers.it("decrypts an empty file, whose cipher text is a single block", function()
		scratch(function(dir)
			write(dir .. "/plain", "")
			sealed(dir)
			helpers.assert_true((Core.convert(FORMAT, "decrypt", dir .. "/box.enc", dir .. "/back", "pw", REAL)))
			helpers.assert_eq(read(dir .. "/back"), "")
		end)
	end)

	helpers.it("refuses a missing source as a wrong file, without creating anything", function()
		scratch(function(dir)
			local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/absent.enc", dir .. "/absent", "pw", REAL)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "command_exited_nonzero")
			assert_clean(dir, { "plain" })
		end)
	end)
end)
