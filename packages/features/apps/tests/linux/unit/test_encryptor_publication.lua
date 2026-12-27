--- tests/unit/apps/test_encryptor_publication.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Publication
--- DESCRIPTION:
--- What a conversion does around OpenSSL: the arguments it refuses, the private
--- folder and stages it cannot create, the permissions of the published file, a
--- publication the system refuses and a destination that appears meanwhile.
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

local function scratch(body)
	local dir = output_of("mktemp -d"):gsub("\n$", "")
	write(dir .. "/plain", "secret")
	local ok, err = pcall(body, dir)
	os.execute("rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end

local function program(dir, name, script)
	local path = dir .. "/." .. name
	write(path, "#!/bin/sh\n" .. script .. "\n")
	os.execute("chmod 755 " .. quote(path))
	return path
end

local function with_programs(replacements, body)
	local path = Commands.path
	Commands.path = function(name) return replacements[name] or path(name) end
	local ok, err = pcall(body)
	Commands.path = path
	if not ok then error(err, 0) end
end

local function encrypt(dir, openssl)
	return Core.convert(FORMAT, "encrypt", dir .. "/plain", dir .. "/out", "pw", openssl or "openssl")
end

local function assert_refused(dir, reason, ok, got, extra)
	helpers.assert_eq(ok, false)
	helpers.assert_eq(got, reason)
	local expected = extra and (extra .. "\nplain\n") or "plain\n"
	helpers.assert_eq(output_of("ls -A " .. quote(dir)), expected)
end

--- Answers the shell's umask with a given text.
local function with_umask(printed, body)
	local popen = io.popen
	io.popen = function(command, mode)
		if command ~= "umask" then return popen(command, mode) end
		return popen("printf '%s\\n' " .. quote(printed), mode)
	end
	local ok, err = pcall(body)
	io.popen = popen
	if not ok then error(err, 0) end
end

helpers.describe("Linux Encryptor publication (encryptor-publication)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end

	helpers.it("rejects a missing password and an unknown mode by name", function()
		for _, password in ipairs({ "", false }) do
			local ok, err = pcall(Core.convert, FORMAT, "encrypt", "/a", "/b", password, "openssl")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "an Encryptor password is required")
		end
		local ok, err = pcall(Core.convert, FORMAT, "shred", "/a", "/b", "pw", "openssl")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "unknown Encryptor mode: shred")
		ok, err = pcall(Core.openssl_words, FORMAT, "shred", "/a", "/b", "/p")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "unknown Encryptor mode: shred")
	end)

	helpers.it("refuses a password with a line break before touching anything", function()
		for _, password in ipairs({ "a\nb", "a\rb" }) do
			local ok, reason = Core.convert(FORMAT, "encrypt", "/nowhere/a", "/nowhere/b", password, "openssl")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "password_line_break")
		end
	end)

	helpers.it("refuses to go on without a private folder", function()
		scratch(function(dir)
			for _, script in ipairs({ "exit 1", "echo relative/folder" }) do
				with_programs({ mktemp = program(dir, "mktemp", script) }, function()
					local ok, reason = encrypt(dir)
					helpers.assert_eq(ok, false, script)
					helpers.assert_eq(reason, "private_folder_not_created", script)
				end)
			end
			helpers.assert_eq(read(dir .. "/out"), nil)
		end)
	end)

	helpers.it("refuses when either stage cannot be created, and removes the other", function()
		for _, failing in ipairs({ 1, 2 }) do
			scratch(function(dir)
				local count = dir .. "/.count"
				local mktemp = program(dir, "mktemp", "[ \"$1\" = -d ] && exec /usr/bin/mktemp -d\n"
					.. "echo x >> " .. quote(count) .. "\n"
					.. "[ $(" .. helpers.program("wc") .. " -l < " .. quote(count) .. ") -eq " .. failing .. " ] && exit 1\n"
					.. "exec /usr/bin/mktemp \"$@\"")
				with_programs({ mktemp = mktemp }, function()
					local ok, reason = encrypt(dir)
					os.remove(count)
					os.remove(mktemp)
					assert_refused(dir, "open_failed", ok, reason)
				end)
			end)
		end
	end)

	helpers.it("publishes with the permissions of a new file under the umask", function()
		for _, case in ipairs({ { "0022", "644" }, { "0027", "640" }, { "0000", "666" }, { "0077", "600" },
			{ "0777", "0" }, { "0111", "666" } }) do
			scratch(function(dir)
				with_umask(case[1], function() helpers.assert_true((encrypt(dir))) end)
				helpers.assert_eq(output_of("stat -c %a " .. quote(dir .. "/out")), case[2] .. "\n", case[1])
			end)
		end
	end)

	helpers.it("publishes nothing when the umask cannot be read", function()
		scratch(function(dir)
			with_umask("u=rwx", function()
				local ok, reason = encrypt(dir)
				assert_refused(dir, "unreadable", ok, reason)
			end)
		end)
	end)

	helpers.it("reports a publication the system refuses and removes the stage", function()
		for _, name in ipairs({ "chmod", "mv" }) do
			scratch(function(dir)
				local fake = program(dir, name, "exit 1")
				with_programs({ [name] = fake }, function()
					local ok, reason = encrypt(dir)
					os.remove(fake)
					assert_refused(dir, "rename_failed", ok, reason)
				end)
			end)
		end
	end)

	helpers.it("keeps a destination created while a former container was being decrypted", function()
		scratch(function(dir)
			helpers.assert_true((encrypt(dir)))
			local bytes = read(dir .. "/out")
			write(dir .. "/old.enc", bytes:sub(#Core.header(FORMAT) + 1, -FORMAT.mac_bytes - 1))
			os.remove(dir .. "/out")
			local real = output_of("command -v openssl"):gsub("\n$", "")
			local late = program(dir, "openssl", "printf keep > " .. quote(dir .. "/old") .. "\nexec " .. quote(real) .. " \"$@\"")
			local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/old.enc", dir .. "/old", "pw", late)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "legacy_keeps_destination")
			helpers.assert_eq(read(dir .. "/old"), "keep")
			helpers.assert_eq(output_of("ls -A " .. quote(dir)), ".openssl\nold\nold.enc\nplain\n")
		end)
	end)

	helpers.it("refuses an existing destination of a former container without running OpenSSL", function()
		scratch(function(dir)
			write(dir .. "/old.enc", FORMAT.envelope_magic .. string.rep("x", 24))
			write(dir .. "/old", "keep")
			local seen = dir .. "/.ran"
			local spy = program(dir, "openssl", ": > " .. quote(seen))
			local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/old.enc", dir .. "/old", "pw", spy)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "legacy_keeps_destination")
			helpers.assert_eq(read(seen), nil)
		end)
	end)

	helpers.it("names the private file it cannot write, with the system's reason", function()
		for _, failing in ipairs({ "open", "close" }) do
			scratch(function(dir)
				local open = io.open
				io.open = function(path, mode)
					if not path:find("/password$") or mode ~= "wb" then return open(path, mode) end
					if failing == "open" then return nil end
					local file = open(path, mode)
					return {
						write = function(_, bytes) return file:write(bytes) end,
						close = function() file:close() return nil, "No space left on device" end,
					}
				end
				local ran, ok, reason = pcall(encrypt, dir)
				io.open = open
				helpers.assert_true(ran)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(reason, "cannot write /")
				helpers.assert_contains(reason, failing == "close" and "/password: No space left on device" or "/password")
			end)
		end
	end)

	helpers.it("refuses, without raising, when the system starts no command", function()
		for _, case in ipairs({ { " %-d ", "private_folder_not_created" }, { "^umask$", "unreadable" } }) do
			scratch(function(dir)
				local popen = io.popen
				io.popen = function(command, mode)
					if command:find(case[1]) then return nil end
					return popen(command, mode)
				end
				local ran, ok, reason = pcall(encrypt, dir)
				io.popen = popen
				helpers.assert_true(ran, tostring(ok))
				assert_refused(dir, case[2], ok, reason)
			end)
		end
	end)

	-- The app's output reaches the desktop's journal: a program's complaint there
	-- would name the user's files.
	helpers.it("lets no program write on its error output", function()
		scratch(function(dir)
			local real = output_of("command -v openssl"):gsub("\n$", "")
			local noisy = program(dir, "openssl", "echo openssl-noise >&2\nexec " .. quote(real) .. " \"$@\"")
			local mktemp = program(dir, "mktemp", "echo mktemp-noise >&2\nexec /usr/bin/mktemp \"$@\"")
			local script = dir .. "/.child.lua"
			write(script, "package.path = " .. string.format("%q", package.path) .. "\n"
				.. "local C = require('core.process.engine.system_commands')\n"
				.. "C.path = function(n) return n == 'mktemp' and " .. string.format("%q", mktemp) .. " or '/usr/bin/' .. n end\n"
				.. "local Core = require('apps.encryptor_core')\n"
				.. "local f = Core.load_format() f.iterations = 1000\n"
				.. "local d = " .. string.format("%q", dir) .. "\n"
				.. "local o = " .. string.format("%q", noisy) .. "\n"
				.. "print(Core.convert(f, 'encrypt', d .. '/plain', d .. '/box.enc', 'pw', o))\n"
				.. "print(Core.convert(f, 'decrypt', d .. '/box.enc', d .. '/back', 'pw', o))\n")
			local interpreter, index = arg[-1], -1
			while arg[index - 1] do index = index - 1 interpreter = arg[index] end
			local printed = output_of(helpers.program(interpreter:match("[^/]*$")) .. " " .. quote(script) .. " 2>&1")
			helpers.assert_eq(printed, "true\tnil\ntrue\tnil\n")
		end)
	end)

	helpers.it("creates the stages beside a destination given without a folder", function()
		local templates = {}
		scratch(function(dir)
			local mktemp = program(dir, "mktemp", "[ \"$1\" = -d ] && exec /usr/bin/mktemp -d\n"
				.. "echo \"$1\" >> " .. quote(dir .. "/.templates") .. "\nexit 1")
			with_programs({ mktemp = mktemp }, function()
				Core.convert(FORMAT, "encrypt", dir .. "/plain", "bare", "pw", "openssl")
			end)
			for line in read(dir .. "/.templates"):gmatch("[^\n]+") do templates[#templates + 1] = line end
		end)
		helpers.assert_eq(templates, { "./.bare.XXXXXX" })
	end)
end)
