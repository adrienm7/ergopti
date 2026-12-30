--- clipboard/adapters/history_files.lua

--- ==============================================================================
--- MODULE: Clipboard History Files (macOS)
--- DESCRIPTION:
--- The files of the clipboard history: its encrypted lines and its encrypted
--- pictures, in a folder only the user can open. It lies in the application's
--- support folder, outside the configuration folder that is saved, exported and
--- synchronized, and outside the logs a report gathers.
---
--- FEATURES & RATIONALE:
--- 1. A picture is encrypted by the system's openssl in a process of its own: in
---    Lua, sixteen megabytes would hold the keyboard for seconds.
--- 2. The key goes to that process on its standard input, then to openssl through
---    a pipe of the shell, never in an argument nor in the environment, which any
---    process of the user reads.
--- 3. Encrypt, then authenticate: this module signs what openssl wrote, with the
---    picture's number, and checks the signature before anything is decrypted. A
---    changed or swapped file does not open.
--- 4. The picture itself never touches the disk: it enters and leaves as base64
---    through pipes (hs.task turns what a child says into text).
--- 5. Works with the LibreSSL of macOS 11, which has no -pbkdf2: the key is 32
---    random bytes, so nothing has to be made harder to guess.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local Dir = require("core.fs.engine.dir")
local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.logger")
local ShellRunner = require("core.process.adapters.shell_runner")
local TextUtils = require("core.text.engine.utils_core")
local WholeFile = require("core.fs.engine.whole_file")

local LOG = "clipboard.history"

local BASH = "/bin/bash"
local PICTURE_NAME = "^(%d+)%.sealed$"
local PICTURE_SUFFIX, PART_SUFFIX = ".sealed", ".part"
local MODES = { folder = "rwx------" }
local SIGNATURE_BYTES = require("metrics.engine.privacy.vault_data").envelope.mac_bytes
-- What openssl writes before the first block: "Salted__" and the salt.
local SALT_BYTES, BLOCK_BYTES = 16, 16

-- The first line of the input is the key, the rest the picture. $1 is the file.
local SEAL = [[set -o pipefail; umask 077; IFS= read -r key || exit 1
/usr/bin/base64 -D | /usr/bin/openssl enc -aes-256-cbc -md sha256 -salt -pass fd:3 -out "$1" 3< <(printf '%s\n' "$key")]]

-- $1 is the file and $2 its length without the signature. The last line tells how
-- each program ended, and the child waits to be heard: hs.task may announce the
-- end of a child before the last of what it said.
local OPEN = [[IFS= read -r key || exit 1
/usr/bin/head -c "$2" "$1" | /usr/bin/openssl enc -d -aes-256-cbc -md sha256 -pass fd:3 3< <(printf '%s\n' "$key") | /usr/bin/base64
printf '\n<%s>\n' "${PIPESTATUS[*]}"; IFS= read -r key]]
local OPENED = "^(.*)\n<([%d ]+)>\n$"

--- Deletes a file; one already gone is deleted.
--- @param path string
--- @return boolean gone
local function remove(path)
	local removed, _, code = os.remove(path)
	return removed == true or WholeFile.is_absent(code)
end

--- The whole of a file, or nil.
local function read_bytes(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local bytes = file:read("*a")
	file:close()
	return bytes
end





-- ==========================
-- ==========================
-- ======= 1/ Folders =======
-- ==========================
-- ==========================

--- Whether a folder is there, for the user alone.
local function is_private(folder)
	local attributes = hs.fs.attributes(folder)
	return type(attributes) == "table" and attributes.permissions == MODES.folder
end

--- Makes both folders, for the user alone.
--- @return boolean ready
local function prepare(store)
	if store.prepared then return true end
	local folder, pictures = TextUtils.shell_quote(store.folder), TextUtils.shell_quote(store.pictures_folder)
	-- The pictures are kept inside: one mkdir makes both. chmod too: -m only sets
	-- the mode of a folder mkdir makes.
	local made = ShellRunner.exec_checked(
		"/bin/mkdir -p " .. pictures .. " && /bin/chmod 700 " .. folder .. " && /bin/chmod 700 " .. pictures)
	store.prepared = made ~= nil and is_private(store.folder) and is_private(store.pictures_folder)
	if not store.prepared then Logger.error(LOG, "The folder of the history could not be made private.") end
	return store.prepared
end

--- What a file holds: { status = "ok", content } or { status = "absent" }.
local function source(store, name)
	local path = store.folder .. "/" .. name
	if not FileSystem.exists(path) then return { status = "absent" } end
	local content, status = FileSystem.read_with_status(path)
	-- Raised, not answered: a history taken for empty would be written over.
	if status ~= "ok" then error("the clipboard history could not be read (" .. tostring(status) .. ")", 0) end
	return { status = "ok", content = content }
end





-- ===========================
-- ===========================
-- ======= 2/ Pictures =======
-- ===========================
-- ===========================

local function path_of(store, id, suffix)
	return store.pictures_folder .. "/" .. string.format("%d", id) .. suffix
end

--- The signature of an encrypted picture: its number is signed with it.
local function signature(store, id, key, sealed)
	return Codec.hmac_sha256(Codec.mac_key(key, store.digest), string.format("picture:%d:", id) .. sealed, store.digest)
end

--- Starts a child of its own and gives it the key.
--- @param input string Its first input.
--- @param on_done function
--- @param on_chunk function|nil
--- @return table|nil handle Nil when it did not start.
local function run(script, arguments, input, on_done, on_chunk)
	local handle = ShellRunner.spawn(BASH, { "-c", script, "clipboard-history", table.unpack(arguments) },
		on_done, on_chunk, nil, true)
	-- An input given before the start is written whole, then closed.
	if not on_chunk and not handle.set_input(input) then return nil end
	if handle.start() ~= true then return nil end
	if on_chunk and not handle.set_input(input) then
		handle.terminate()
		return nil
	end
	return handle
end

--- The numbers of the pictures on the disk.
--- @return table ids
local function list_pictures(store)
	local ids = {}
	if hs.fs.attributes(store.pictures_folder, "mode") ~= "directory" then return ids end
	for _, name in ipairs(Dir.entries(store.pictures_folder)) do
		local id = name:match(PICTURE_NAME)
		if id then ids[#ids + 1] = math.tointeger(tonumber(id)) end
		-- What a stop cut in the middle of a write; a write in progress has its name back at its end.
		if store.sealing == 0 and name:sub(-#PART_SUFFIX) == PART_SUFFIX then
			remove(store.pictures_folder .. "/" .. name)
		end
	end
	return ids
end

--- Encrypts a picture to its file.
--- @param id number
--- @param bytes string
--- @param key string 32 raw bytes.
--- @param done function Receives whether it is written.
local function seal_picture(store, id, bytes, key, done)
	if not prepare(store) then return done(false) end
	local part = path_of(store, id, PART_SUFFIX)
	store.sealing = store.sealing + 1
	local function finish(ok)
		store.sealing = store.sealing - 1
		if not ok then remove(part) end
		done(ok)
	end
	local handle = run(SEAL, { part }, Codec.to_hex(key) .. "\n" .. hs.base64.encode(bytes) .. "\n", function(code)
		local sealed = code == 0 and read_bytes(part) or nil
		if not sealed then return finish(false) end
		local file = io.open(part, "ab")
		local signed = file ~= nil and file:write(signature(store, id, key, sealed)) ~= nil
		if file then signed = file:close() == true and signed end
		finish(signed and os.rename(part, path_of(store, id, PICTURE_SUFFIX)) == true)
	end)
	if not handle then finish(false) end
end

--- Gives a picture back.
--- @param id number
--- @param key string 32 raw bytes.
--- @param done function Receives its bytes, or nil.
local function open_picture(store, id, key, done)
	local path = path_of(store, id, PICTURE_SUFFIX)
	local whole = read_bytes(path)
	local length = whole and #whole - SIGNATURE_BYTES or 0
	if length <= SALT_BYTES then return done(nil) end
	if signature(store, id, key, whole:sub(1, length)) ~= whole:sub(length + 1) then
		Logger.warn(LOG, "A picture of the history was changed on the disk: it is not opened.")
		return done(nil)
	end
	local said, heard, handle = {}, false, nil
	handle = run(OPEN, { path, string.format("%d", length) }, Codec.to_hex(key) .. "\n", function()
		-- The child ended before its last line: nothing whole came.
		if not heard then done(nil) end
	end, function(_, chunk)
		if heard or type(chunk) ~= "string" then return true end
		said[#said + 1] = chunk
		if not chunk:find(">", 1, true) then return true end
		local encoded, ends = table.concat(said):match(OPENED)
		if not encoded then return true end
		heard = true
		handle.close_input()
		local bytes = ends == "0 0 0" and hs.base64.decode((encoded:gsub("%s+", ""))) or nil
		local clear = length - SALT_BYTES
		done(type(bytes) == "string" and #bytes < clear and #bytes >= clear - BLOCK_BYTES and bytes or nil)
		return true
	end)
	if not handle then done(nil) end
end





-- ==========================
-- ==========================
-- ======= 3/ Opening =======
-- ==========================
-- ==========================

--- Opens the files of a history. Nothing is created before the first write.
--- @param opts table { folder = absolute path, pictures = name of the folder of
---   pictures, digest(bytes) -> 32 raw bytes }
--- @return table files { read, write, delete, pictures = { list, seal, open, delete } }
function M.new(opts)
	local store = { folder = opts.folder, pictures_folder = opts.folder .. "/" .. opts.pictures, digest = opts.digest,
		prepared = false, sealing = 0 }
	local files = {}

	--- @param name string
	--- @return string|nil text Nil when there is no such file.
	function files.read(name)
		return source(store, name).content
	end

	--- Replaces a file whole.
	--- @return boolean written
	function files.write(name, text)
		if not prepare(store) then return false end
		local written, _, cleanup = FileSystem.write_private_if_unchanged(store.folder .. "/" .. name, text, source(store, name))
		if type(cleanup) == "function" and cleanup() ~= true then
			Logger.warn(LOG, "A temporary file of the history is still to be removed.")
		end
		return written == true
	end

	--- @return boolean gone
	function files.delete(name)
		return remove(store.folder .. "/" .. name)
	end

	files.pictures = {
		list = function() return list_pictures(store) end,
		seal = function(id, bytes, key, done) return seal_picture(store, id, bytes, key, done) end,
		open = function(id, key, done) return open_picture(store, id, key, done) end,
		delete = function(id) return remove(path_of(store, id, PICTURE_SUFFIX)) end,
	}
	return files
end

return M
