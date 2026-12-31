--- apps/encryptor_core.lua

--- ==============================================================================
--- MODULE: Encryptor Core (Linux)
--- DESCRIPTION:
--- The Linux Encryptor's conversion and its per-file flow, the port of the macOS
--- Encryptor.app (Scripts/main.applescript and encryptor_convert.sh). The file
--- container is common/apps/data/encryptor/format.json
--- (docs/security/encryptor_format.md): a header, OpenSSL's enc envelope and an
--- HMAC-SHA256 tag, so a file encrypted here opens on macOS and Windows and the
--- other way round.
---
--- FEATURES & RATIONALE:
--- 1. The private runtime's openssl does the work (settings/engine/preferences/owned_programs.lua),
---    with every format constant read from the shared format file rather than
---    repeated here.
--- 2. The password reaches OpenSSL through a file in a private folder
---    (`-pass file:`), never a command argument: arguments are readable by any
---    local process through the process table. The key OpenSSL derives comes
---    back through that folder too, and the HMAC pads are written there.
--- 3. OpenSSL writes into a stage next to the destination, which replaces it
---    only once the conversion succeeded and, for a decryption, the tag matched.
---    The CBC padding alone let about one wrong password in 256 through, and the
---    garbage it decoded replaced the user's file. A file in the former, untagged
---    container still decrypts, but never replaces an existing file.
--- 4. The flow takes its dialogs and strings as ports, so the whole sequence the
---    user sees runs under test against the real openssl.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local TextUtils = require("core.text.engine.utils_core")
local SystemCommands = require("core.process.engine.system_commands")

local quote = TextUtils.shell_quote

-- The byte counts of a SHA-256 digest and of its HMAC block.
local HMAC_BYTES = 32
local HMAC_BLOCK_BYTES = 64




-- ==============================
-- ==============================
-- ======= 1/ Format ============
-- ==============================
-- ==============================

--- Reads the shared container format.
--- @param path string|nil Absolute path of format.json; the shared tree's by default.
--- @return table format
function M.load_format(path)
	path = path or require("core.fs.engine.paths").shared("apps/data/encryptor/format.json")
	assert(type(path) == "string", "the shared Encryptor format is unavailable")
	local file = assert(io.open(path, "rb"), "cannot read " .. path)
	local raw = file:read("*a")
	file:close()
	local format = Json.decode(raw)
	assert(type(format) == "table" and type(format.magic) == "string" and type(format.envelope_magic) == "string"
		and type(format.version) == "number" and type(format.kdf_id) == "number"
		and type(format.iterations) == "number" and type(format.salt_bytes) == "number"
		and type(format.iv_bytes) == "number" and format.mac == "hmac-sha256" and format.mac_bytes == HMAC_BYTES
		and type(format.mac_key_info) == "string"
		and type(format.cipher) == "string" and type(format.kdf_digest) == "string"
		and type(format.encrypted_extension) == "string" and type(format.decrypted_fallback_suffix) == "string"
		and type(format.mime_type) == "string" and format.mime_type:match("^application/[%w.+-]+$") ~= nil,
		"the shared Encryptor format is malformed")
	return format
end

--- The conversion a source path gets and where its result goes, as
--- main.applescript decides it: a name ending in the extension (in any case)
--- is decrypted to the name without it; any other is encrypted to name + ext.
--- @param format table
--- @param source string
--- @return string mode "encrypt" or "decrypt"
--- @return string destination
function M.destination(format, source)
	local ext = format.encrypted_extension
	if source:sub(-#ext):lower() ~= ext:lower() then return "encrypt", source .. ext end
	local stripped = source:sub(1, -#ext - 1)
	if stripped == "" or stripped:sub(-1) == "/" then
		return "decrypt", source .. format.decrypted_fallback_suffix
	end
	return "decrypt", stripped
end

--- The header that starts a current container: the magic, the version, the
--- KDF identifier and the iteration count as 4 big-endian bytes.
--- @param format table
--- @return string bytes
function M.header(format)
	local iterations, bytes = format.iterations, {}
	for index = 4, 1, -1 do
		bytes[index] = string.char(iterations % 256)
		iterations = math.floor(iterations / 256)
	end
	return format.magic .. string.char(format.version, format.kdf_id) .. table.concat(bytes)
end

--- Which container some leading bytes start.
--- @param format table
--- @param head string The file's first bytes (at least the header's length when it has them).
--- @return string kind "current", "legacy" (the former bare OpenSSL envelope) or "foreign"
function M.kind(format, head)
	local header = M.header(format)
	if head:sub(1, #header) == header then return "current" end
	if head:sub(1, #format.envelope_magic) == format.envelope_magic then return "legacy" end
	return "foreign"
end

--- The openssl arguments of one conversion, before the program word. `-p`
--- prints the derived key and IV, which the tag is keyed from.
--- @param format table
--- @param mode string "encrypt" or "decrypt"
--- @param input string|nil Source path; standard input when nil.
--- @param output string
--- @param password_file string
--- @return table words
function M.openssl_words(format, mode, input, output, password_file)
	assert(mode == "encrypt" or mode == "decrypt", "unknown Encryptor mode: " .. tostring(mode))
	local words = { "enc", mode == "encrypt" and "-e" or "-d", "-" .. format.cipher, "-" .. format.kdf,
		"-iter", string.format("%d", format.iterations), "-md", format.kdf_digest, "-p" }
	if input then
		words[#words + 1] = "-in"
		words[#words + 1] = input
	end
	for _, word in ipairs({ "-out", output, "-pass", "file:" .. password_file }) do words[#words + 1] = word end
	return words
end




-- ==============================
-- ==============================
-- ======= 2/ Conversion ========
-- ==============================
-- ==============================

--- Runs a command and returns whether it exited 0, on LuaJIT and Lua 5.2+.
local function succeeded(command)
	local status = os.execute(command)
	return require("core.ui.ui.native_dialog").exit_code(status) == 0
end

--- Reads all a command prints, the last line break aside. A file or folder name
--- may hold one, and mktemp's first line alone would name another of the user's files.
local function read_output(command)
	local pipe = io.popen(command, "r")
	if not pipe then return nil end
	local printed = pipe:read("*a") or ""
	pipe:close()
	return (printed:gsub("\n$", ""))
end

--- Reads a whole file, or count bytes from offset; nil when it cannot be opened.
local function read_bytes(path, offset, count)
	local file = io.open(path, "rb")
	if not file then return nil end
	local size = file:seek("end")
	file:seek("set", offset or 0)
	local bytes = file:read(count or size) or ""
	file:close()
	return bytes, size
end

--- Writes bytes into a file of the private folder. A small write to a full disk
--- succeeds and only the close reports it, so both results are required.
local function write_bytes(path, bytes, mode)
	local file = assert(io.open(path, mode or "wb"), "cannot write " .. path)
	local written, write_error = file:write(bytes)
	local closed, close_error = file:close()
	assert(written and closed, "cannot write " .. path .. ": " .. tostring(write_error or close_error))
end

--- a XOR b for two bytes, spelt arithmetically: LuaJIT has no bitwise operators.
local function xor_byte(a, b)
	local result, bit = 0, 1
	for _ = 1, 8 do
		local x, y = a % 2, b % 2
		if x ~= y then result = result + bit end
		a, b, bit = (a - x) / 2, (b - y) / 2, bit * 2
	end
	return result
end

--- The bytes a hex string spells.
local function from_hex(hex)
	return (hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- Reads the key and IV OpenSSL's `-p` printed into a file.
--- @return string|nil secret key || iv, the HMAC key material
local function read_secret(path)
	local printed = read_bytes(path) or ""
	local key = printed:match("key=(%x+)")
	local iv = printed:match("iv%s*=(%x+)")
	if not key or #key ~= 64 or not iv or #iv ~= 32 then return nil end
	return from_hex(key .. iv)
end

--- One HMAC-SHA256 computation through openssl's digest, with the keyed pads
--- written into the private folder rather than any command line.
--- @param context table { openssl, private }
--- @param key string At most one HMAC block of key bytes.
--- @param producer string A shell command writing the message to stdout.
--- @return string|nil tag The 32 raw bytes; nil when a step failed.
local function hmac(context, key, producer)
	local pad_path, digest_path, failed_path = context.private .. "/pad", context.private .. "/digest",
		context.private .. "/failed"
	local function digest(source)
		os.remove(digest_path)
		os.remove(failed_path)
		-- dash has no pipefail: a failing producer leaves a flag instead
		local line = "{ " .. source .. "; } || : > " .. quote(failed_path)
		if not succeeded("( " .. line .. " ) | " .. quote(context.openssl) .. " dgst -sha256 -binary > "
			.. quote(digest_path) .. " 2>/dev/null") then return nil end
		if read_bytes(failed_path) then return nil end
		local bytes = read_bytes(digest_path)
		if not bytes or #bytes ~= HMAC_BYTES then return nil end
		return bytes
	end
	local function pad(value)
		local bytes = {}
		for index = 1, HMAC_BLOCK_BYTES do bytes[index] = string.char(xor_byte(key:byte(index) or 0, value)) end
		return table.concat(bytes)
	end
	write_bytes(pad_path, pad(0x36))
	local inner = digest(SystemCommands.path("cat") .. " " .. quote(pad_path) .. " && " .. producer)
	if not inner then return nil end
	write_bytes(pad_path, pad(0x5c) .. inner)
	return digest(SystemCommands.path("cat") .. " " .. quote(pad_path))
end

--- The tag key: HKDF-Expand-SHA256 of key || iv with the format's info.
local function mac_key(context, format, secret)
	local info_path = context.private .. "/info"
	write_bytes(info_path, format.mac_key_info .. "\1")
	return hmac(context, secret, SystemCommands.path("cat") .. " " .. quote(info_path))
end

--- The HMAC of a file's first `count` bytes.
local function tag_of(context, key, path, count)
	return hmac(context, key, SystemCommands.path("head") .. " -c " .. string.format("%d", count) .. " " .. quote(path))
end

--- Encrypts input into stage: the header, OpenSSL's envelope, then the tag.
--- @return string|nil reason Why it failed.
local function seal(context, format, input, stage, envelope)
	local params = context.private .. "/params"
	local line = quote(context.openssl)
	for _, word in ipairs(M.openssl_words(format, "encrypt", input, envelope, context.password_file)) do
		line = line .. " " .. quote(word)
	end
	if not succeeded(line .. " > " .. quote(params) .. " 2>/dev/null") then return "command_exited_nonzero" end
	local secret = read_secret(params)
	os.remove(params)
	if not secret then return "command_exited_nonzero" end
	local key = mac_key(context, format, secret)
	if not key then return "command_exited_nonzero" end
	local header = context.private .. "/header"
	write_bytes(header, M.header(format))
	if not succeeded(SystemCommands.path("cat") .. " " .. quote(header) .. " " .. quote(envelope) .. " > " .. quote(stage)) then
		return "open_failed"
	end
	local _, signed = read_bytes(stage, 0, 0)
	local tag = tag_of(context, key, stage, signed)
	if not tag then return "command_exited_nonzero" end
	write_bytes(stage, tag, "ab")
	-- The file just written must verify, or no Encryptor could ever open it.
	local _, size = read_bytes(stage, 0, 0)
	if size ~= signed + format.mac_bytes or tag_of(context, key, stage, signed) ~= read_bytes(stage, signed, format.mac_bytes) then
		return "open_failed"
	end
	return nil
end

--- Decrypts input into stage; the stage holds a plaintext only once its tag matched.
--- @return string|nil reason Why it failed.
local function unseal(context, format, input, stage, kind)
	local params = context.private .. "/params"
	local _, size = read_bytes(input, 0, 0)
	local line
	if kind == "current" then
		local header_bytes = #M.header(format)
		local body = size - header_bytes - format.mac_bytes
		local cipher_bytes = body - #format.envelope_magic - format.salt_bytes
		if cipher_bytes < format.iv_bytes or cipher_bytes % format.iv_bytes ~= 0 then return "command_exited_nonzero" end
		line = SystemCommands.path("tail") .. " -c +" .. string.format("%d", header_bytes + 1) .. " " .. quote(input) .. " | " .. SystemCommands.path("head") .. " -c "
			.. string.format("%d", body) .. " | " .. quote(context.openssl)
		for _, word in ipairs(M.openssl_words(format, "decrypt", nil, stage, context.password_file)) do
			line = line .. " " .. quote(word)
		end
	else
		line = quote(context.openssl)
		for _, word in ipairs(M.openssl_words(format, "decrypt", input, stage, context.password_file)) do
			line = line .. " " .. quote(word)
		end
	end
	if not succeeded(line .. " > " .. quote(params) .. " 2>/dev/null") then return "command_exited_nonzero" end
	local secret = read_secret(params)
	os.remove(params)
	if not secret then return "command_exited_nonzero" end
	if kind == "legacy" then return nil end
	local key = mac_key(context, format, secret)
	local signed = size - format.mac_bytes
	if not key or tag_of(context, key, input, signed) ~= read_bytes(input, signed, format.mac_bytes) then
		return "command_exited_nonzero"
	end
	return nil
end

--- Starts the shell that erases what a conversion leaves: the private folder, and
--- each file named to it afterwards. It acts once this program lets go of the pipe,
--- which the system does for one that is killed; the signals of a log-out do not
--- end it. A running openssl holds the pipe too, so nothing is written after it.
--- @param private string The private folder.
--- @return file*|nil guard A pipe: write names with guard_file, then close.
local function start_guard(private)
	return io.popen("trap '' HUP INT TERM; named=$(" .. SystemCommands.path("cat") .. "); eval \"$named\"; "
		.. SystemCommands.path("rm") .. " -rf -- " .. quote(private), "w")
end

--- Names one more file to the guard.
local function guard_file(guard, path)
	guard:write(SystemCommands.path("rm"), " -f -- ", quote(path), "\n")
	guard:flush()
end

--- Converts one file.
--- @param format table
--- @param mode string "encrypt" or "decrypt"
--- @param input string Source path.
--- @param output string Destination path; replaced only on success.
--- @param password string
--- @param openssl string The openssl program to run.
--- @return boolean ok
--- @return string|nil reason Why the conversion failed: password_line_break, private_folder_not_created,
---   destination_is_folder, legacy_keeps_destination (a former container never replaces a file),
---   open_failed (the stage), command_exited_nonzero (a wrong password, a corrupted or foreign file),
---   unreadable (the umask) or rename_failed; an error's text otherwise.
function M.convert(format, mode, input, output, password, openssl)
	assert(type(password) == "string" and password ~= "", "an Encryptor password is required")
	assert(mode == "encrypt" or mode == "decrypt", "unknown Encryptor mode: " .. tostring(mode))
	-- OpenSSL's -pass file: reads the first line only; a line break would make
	-- the key differ from the Windows driver's, which reads the whole password.
	if password:find("[\r\n]") then return false, "password_line_break" end
	local private = read_output("umask 077; " .. SystemCommands.path("mktemp") .. " -d 2>/dev/null")
	if not private or private:sub(1, 1) ~= "/" then return false, "private_folder_not_created" end
	local context = { openssl = openssl, private = private, password_file = private .. "/password" }
	local guard = start_guard(private)
	if not guard then os.remove(private) return false, "private_folder_not_created" end
	local ok, reason = false, nil
	local success, err = pcall(function()
		local previous = read_output("umask")
		write_bytes(context.password_file, password)
		-- mv -f moves the stage into a folder named like the output and returns 0,
		-- so a folder destination would be reported as converted; Windows'
		-- MoveFileExW refuses to replace one (BAP-001).
		if succeeded("test -d " .. quote(output)) then reason = "destination_is_folder" return end
		local kind
		if mode == "decrypt" then
			kind = M.kind(format, read_bytes(input, 0, #M.header(format)) or "")
			if kind == "foreign" then reason = "command_exited_nonzero" return end
			if kind == "legacy" and succeeded("test -e " .. quote(output)) then reason = "legacy_keeps_destination" return end
		end
		local folder = output:match("^(.*)/[^/]*$") or "."
		local base = output:match("([^/]*)$")
		local template = quote((folder == "" and "/" or folder) .. "/." .. base .. ".XXXXXX")
		local stage = read_output(SystemCommands.path("mktemp") .. " " .. template .. " 2>/dev/null")
		if not stage or stage == "" then reason = "open_failed" return end
		guard_file(guard, stage)
		if mode == "encrypt" then
			local envelope = read_output(SystemCommands.path("mktemp") .. " " .. template .. " 2>/dev/null")
			if not envelope or envelope == "" then reason = "open_failed" return end
			guard_file(guard, envelope)
			reason = seal(context, format, input, stage, envelope)
		else
			reason = unseal(context, format, input, stage, kind)
		end
		if reason then return end
		-- mktemp creates the stage 0600; give the output the mode a new file gets.
		-- 0666 & ~umask, spelt arithmetically: LuaJIT has no bitwise operators.
		local mask = tonumber(previous or "", 8)
		if not mask then reason = "unreadable" return end
		local bits = 0
		for bit = 8, 0, -1 do
			local value = 2 ^ bit
			if math.floor(438 / value) % 2 == 1 and math.floor(mask / value) % 2 == 0 then bits = bits + value end
		end
		-- Checked again right before the move: nothing proves a former container's password.
		if kind == "legacy" and succeeded("test -e " .. quote(output)) then reason = "legacy_keeps_destination" return end
		if not succeeded(SystemCommands.path("chmod") .. " " .. string.format("%o", bits) .. " " .. quote(stage))
			or not succeeded(SystemCommands.path("mv") .. " -f " .. quote(stage) .. " " .. quote(output)) then
			reason = "rename_failed"
			return
		end
		ok = true
	end)
	-- Waits for the guard: a published stage has left the name it erases.
	guard:close()
	if not success then return false, tostring(err) end
	return ok, reason
end




-- ==============================
-- ==============================
-- ======= 3/ Flow ==============
-- ==============================
-- ==============================

-- The failure dialog's reason for each convert refusal the system caused.
local FAILURE_REASONS = {
	destination_is_folder = "apps.encryptor.reason_destination_folder",
	open_failed           = "apps.encryptor.reason_cannot_write",
	rename_failed         = "apps.encryptor.reason_cannot_write",
	unreadable            = "apps.encryptor.reason_cannot_write",
}

--- Whether a path names an existing regular file.
local function is_file(path)
	return succeeded("test -f " .. quote(path))
end

--- Whether anything exists at a path.
local function exists(path)
	return succeeded("test -e " .. quote(path))
end

--- Processes one file the way main.applescript's process_file does.
--- @param path string Source file.
--- @param ports table { dialogs, t, format, openssl, reveal, is_file, exists }
--- @return string outcome "done", "cancelled" or "failed"
function M.process_file(path, ports)
	local dialogs, t, format = ports.dialogs, ports.t, ports.format
	local file_test, exists_test = ports.is_file or is_file, ports.exists or exists
	if not file_test(path) then
		dialogs.message("error", t("apps.encryptor.title_encrypt"), t("apps.encryptor.err_file_missing") .. "\n\n" .. path)
		return "failed"
	end
	local mode, destination = M.destination(format, path)
	local encrypting = mode == "encrypt"
	local title = t(encrypting and "apps.encryptor.title_encrypt" or "apps.encryptor.title_decrypt")
	if exists_test(destination) then
		if not dialogs.question(title, t("apps.encryptor.warn_overwrite") .. "\n\n" .. destination,
			t("apps.encryptor.btn_overwrite"), t("button.cancel")) then return "cancelled" end
	end
	local password
	while true do
		password = dialogs.entry(title, t("apps.encryptor.prompt_password"),
			{ hidden = true, ok = t(encrypting and "button.encrypt" or "button.decrypt"), cancel = t("button.cancel") })
		if password == nil then return "cancelled" end
		if password == "" then
			dialogs.message("warning", title, t("apps.encryptor.err_empty_password"))
		elseif encrypting then
			local confirmed = dialogs.entry(title, t("apps.encryptor.prompt_confirm"),
				{ hidden = true, ok = t("button.encrypt"), cancel = t("button.cancel") })
			if confirmed == nil then return "cancelled" end
			if confirmed == password then break end
			dialogs.message("warning", title, t("apps.encryptor.err_password_mismatch"))
		else
			break
		end
	end
	local ok, reason = M.convert(format, mode, path, destination, password, ports.openssl)
	if not ok and reason == "legacy_keeps_destination" then
		-- Not a failure message: the password may well be right.
		dialogs.message("error", title, t("apps.encryptor.err_legacy_keeps_destination") .. "\n\n" .. destination)
		return "failed"
	end
	if not ok then
		local failure = t(encrypting and "apps.encryptor.err_encrypt_failed" or "apps.encryptor.err_decrypt_failed")
		-- A refused write carries its reason, as Windows appends the system's
		-- (BAP-007); OpenSSL's own refusal is the wrong password or a corrupted
		-- file the message already names.
		local reason_key = FAILURE_REASONS[reason]
		if reason_key == nil and reason ~= "command_exited_nonzero" then reason_key = "apps.encryptor.reason_cannot_write" end
		if reason_key then failure = failure .. "\n\n" .. t(reason_key) end
		dialogs.message("error", title, failure)
		return "failed"
	end
	local summary = t(encrypting and "apps.encryptor.success_encrypted" or "apps.encryptor.success_decrypted")
		.. "\n" .. destination
	if dialogs.question(title, summary, t("apps.encryptor.btn_reveal_folder"), t("common.close")) then
		ports.reveal(destination)
	end
	return "done"
end

--- Runs the app over dropped files, or asks for one when none was given.
--- @param files table Paths handed on the command line.
--- @param ports table As process_file, plus nothing else.
--- @return table outcomes One outcome per processed file.
function M.run(files, ports)
	local outcomes = {}
	if #files == 0 then
		local chosen = ports.dialogs.file(ports.t("apps.encryptor.lbl_file"))
		if not chosen then return outcomes end
		files = { chosen }
	end
	for _, path in ipairs(files) do outcomes[#outcomes + 1] = M.process_file(path, ports) end
	return outcomes
end

return M
