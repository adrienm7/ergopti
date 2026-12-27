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
local World = require("tests.support.apps.encryptor_fixture")

local quote, write, read = World.quote, World.write, World.read
local output_of, scratch, program, with_programs = World.output_of, World.scratch, World.program, World.with_programs
local FORMAT = World.cheap_format()

local function encrypt(dir, openssl)
	return Core.convert(FORMAT, "encrypt", dir .. "/plain", dir .. "/out", "pw", openssl or "openssl")
end

local function assert_refused(dir, reason, ok, got, extra)
	helpers.assert_eq(ok, false)
	helpers.assert_eq(got, reason)
	local expected = extra and (extra .. "\nplain\n") or "plain\n"
	helpers.assert_eq(World.listing(dir), expected)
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

local function refusal_cases()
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
				local mktemp = program(dir, "mktemp", "[ \"$1\" = -d ] && exec " .. helpers.program("mktemp") .. " -d\n"
					.. "echo x >> " .. quote(count) .. "\n"
					.. "[ $(" .. helpers.program("wc") .. " -l < " .. quote(count) .. ") -eq " .. failing .. " ] && exit 1\n"
					.. "exec " .. helpers.program("mktemp") .. " \"$@\"")
				with_programs({ mktemp = mktemp }, function()
					local ok, reason = encrypt(dir)
					os.remove(count)
					os.remove(mktemp)
					assert_refused(dir, "open_failed", ok, reason)
				end)
			end)
		end
	end)
end

local function publishing_cases()
	helpers.it("publishes with the permissions of a new file under the umask", function()
		for _, case in ipairs({ { "0022", "644" }, { "0027", "640" }, { "0000", "666" }, { "0077", "600" },
			{ "0777", "0" }, { "0111", "666" } }) do
			scratch(function(dir)
				with_umask(case[1], function() helpers.assert_true((encrypt(dir))) end)
				helpers.assert_eq(output_of(helpers.program("stat") .. " -c %a " .. quote(dir .. "/out")), case[2] .. "\n", case[1])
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
			local real = World.openssl_path()
			local late = program(dir, "openssl", "printf keep > " .. quote(dir .. "/old") .. "\nexec " .. quote(real) .. " \"$@\"")
			local ok, reason = Core.convert(FORMAT, "decrypt", dir .. "/old.enc", dir .. "/old", "pw", late)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "legacy_keeps_destination")
			helpers.assert_eq(read(dir .. "/old"), "keep")
			helpers.assert_eq(World.listing(dir), ".openssl\nold\nold.enc\nplain\n")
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
end

local function system_cases()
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

	helpers.it("creates the stages beside a destination given without a folder", function()
		local templates = {}
		scratch(function(dir)
			local mktemp = program(dir, "mktemp", "[ \"$1\" = -d ] && exec " .. helpers.program("mktemp") .. " -d\n"
				.. "echo \"$1\" >> " .. quote(dir .. "/.templates") .. "\nexit 1")
			with_programs({ mktemp = mktemp }, function()
				Core.convert(FORMAT, "encrypt", dir .. "/plain", "bare", "pw", "openssl")
			end)
			for line in read(dir .. "/.templates"):gmatch("[^\n]+") do templates[#templates + 1] = line end
		end)
		helpers.assert_eq(templates, { "./.bare.XXXXXX" })
	end)
end

--- Encrypts « plain » then decrypts it in a new process, and returns all it printed.
--- @param dir string Scratch folder.
--- @param openssl string The openssl program.
--- @param mktemp string The mktemp program.
--- @param shell string|nil Shell run before the process.
local function child_round_trip(dir, openssl, mktemp, shell)
	local paths = { string.format("mktemp = %q", mktemp) }
	for _, name in ipairs({ "cat", "head", "tail", "chmod", "mv" }) do
		paths[#paths + 1] = string.format("%s = %q", name, helpers.program(name))
	end
	return World.child_output("local paths = { " .. table.concat(paths, ", ") .. " }\n"
		.. "require('core.process.engine.system_commands').path = function(n) return paths[n] end\n"
		.. "local Core = require('apps.encryptor_core')\n"
		.. "local f = Core.load_format() f.iterations = 1000\n"
		.. string.format("local d, o = %q, %q\n", dir, openssl)
		.. "print(Core.convert(f, 'encrypt', d .. '/plain', d .. '/box.enc', 'pw', o))\n"
		.. "print(Core.convert(f, 'decrypt', d .. '/box.enc', d .. '/back', 'pw', o))\n", shell)
end

local ROUND_TRIP = "true\tnil\ntrue\tnil\nstatus 0\n"

local function child_cases()
	-- The app's output reaches the desktop's journal: a program's complaint there
	-- would name the user's files.
	helpers.it("lets no program write on its error output", function()
		scratch(function(dir)
			local noisy = program(dir, "openssl", "echo openssl-noise >&2\nexec " .. quote(World.openssl_path()) .. " \"$@\"")
			local mktemp = program(dir, "mktemp", "echo mktemp-noise >&2\nexec " .. helpers.program("mktemp") .. " \"$@\"")
			helpers.assert_eq(child_round_trip(dir, noisy, mktemp), ROUND_TRIP)
		end)
	end)

	-- Without its own umask, mktemp would make a private folder nothing can enter.
	helpers.it("converts under a umask that masks the execute bits", function()
		scratch(function(dir)
			local printed = child_round_trip(dir, World.openssl_path(), helpers.program("mktemp"), "umask 0111; ")
			helpers.assert_eq(printed, ROUND_TRIP)
			helpers.assert_eq(read(dir .. "/back"), "secret")
		end)
	end)
end

helpers.describe("Linux Encryptor publication (encryptor-publication)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end
	refusal_cases()
	publishing_cases()
	system_cases()
	child_cases()
end)
