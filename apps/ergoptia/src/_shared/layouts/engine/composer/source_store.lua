--- _shared/layouts/engine/composer/source_store.lua

--- ==============================================================================
--- MODULE: Layout Source Store
--- DESCRIPTION:
--- Keeps the files the unified layout editor saves from inside ErgoptiPlus:
--- the Ergopti layout source (TOML) and the exports the page produced from it
--- (.keylayout, layers.toml), in one folder of the configuration folder. The
--- page validates the source through the format owner before it saves; this
--- store bounds what reaches the disk (plain file name, allowed extension,
--- UTF-8 text, size) and reopens the last saved source. Shared by the macOS and
--- Linux drivers through their layout registries (../manager_bridge.lua routes
--- the page's source_open and source_save messages here).
---
--- FEATURES & RATIONALE:
--- 1. No path from the page: a file name is one plain name of an allowed
---    extension, so the page cannot write outside the store's folder.
--- 2. Fail fast: a refused or failed write reports a stable code and detail;
---    nothing is truncated or rewritten silently. The codes, the folder, the
---    navigation export's name and the bounds come from the shared layout
---    defaults, which Windows' source_store.ahk reads too.
--- 4. Reopening is bounded like opening: the last source is read through a
---    bounded read and must be UTF-8 text, as a picked file must.
--- 3. Saving never installs or activates anything: the editor's files are the
---    user's; installing a generated layout stays the layout manager's job.
--- 5. The downloads the page builds (XKB archive, KLC, DLL images, macOS bundle)
---    are bytes, sent as base64: export writes them to the user's Downloads
---    folder under the name the page chose, or under « name (2).ext » and so
---    on when that name is taken, so nothing there is ever replaced.
--- 6. A saved source carries what the page compiled from it for this driver's
---    emulation (or that this driver cannot emulate it), kept beside it in its
---    compiled file, so the « Layout to emulate » picker lists every saved
---    source under its own name the next time it opens (saved) and emulates the
---    chosen one through the composer's store (saved_payload), checked there
---    again. A source saved without it has its stale compiled file removed and
---    is listed greyed, never left out.
--- ==============================================================================

local M = {}

local NativePath = require("core.fs.engine.native_path")
local Base64     = require("core.lifecycle.engine.compat.base64")

-- A plain lowercase name ending in one of the editor's file types.
local FILE_NAME = "^[a-z][a-z0-9_]*%.[a-z]+$"
local EXTENSIONS = { toml = true, keylayout = true }
-- A failure code the page receives.
local CODE = "^[a-z_]+$"
-- A download's plain name: no folder, no leading dot.
local EXPORT_NAME = "^[A-Za-z0-9][A-Za-z0-9_.-]*%.([a-z]+)$"





-- ===========================
-- ===========================
-- ======= 1/ Settings =======
-- ===========================
-- ===========================

--- Validates the [source] table of the shared layout defaults.
--- @param layout_defaults table Decoded _shared/layouts/data/defaults.json.
--- @return table|nil settings { folder, last_file, nav_file, compiled_suffix,
---   compiled_format, compiled_version, max_file_bytes, max_name_length,
---   export_extensions = { [extension] = true }, pick_extension_list,
---   pick_extensions = { [extension] = true }, max_export_suffix,
---   failures = { invalid, write, saved } }
--- @return string|nil error
function M.settings(layout_defaults)
	local source = type(layout_defaults) == "table" and layout_defaults.source or nil
	if type(source) ~= "table" then return nil, "the layout defaults have no source table" end
	for _, field in ipairs({ "folder", "last_file", "nav_file" }) do
		if type(source[field]) ~= "string" or not source[field]:match("^[A-Za-z0-9._-]+$") then
			return nil, "the source " .. field .. " is not a plain name"
		end
	end
	if type(source.compiled_suffix) ~= "string" or not source.compiled_suffix:match("^%.[a-z][a-z.]*%.json$") then
		return nil, "the source compiled_suffix is not a .json suffix"
	end
	if type(source.compiled_format) ~= "string" or not source.compiled_format:match("^[a-z][a-z-]*$") then
		return nil, "the source compiled_format is not a format name"
	end
	for _, field in ipairs({ "max_file_bytes", "max_name_length", "max_export_suffix", "compiled_version" }) do
		local value = source[field]
		if type(value) ~= "number" or value <= 0 or value % 1 ~= 0 then
			return nil, "the source " .. field .. " is not a positive integer"
		end
	end
	local extensions = {}
	if type(source.export_extensions) ~= "table" or #source.export_extensions == 0 then
		return nil, "the source export_extensions is not a list of extensions"
	end
	for _, extension in ipairs(source.export_extensions) do
		if type(extension) ~= "string" or not extension:match("^[a-z]+$") then
			return nil, "the source export_extensions holds a value that is not a lowercase extension"
		end
		extensions[extension] = true
	end
	local pick_list, pick_set = {}, {}
	if type(source.pick_extensions) ~= "table" or #source.pick_extensions == 0 then
		return nil, "the source pick_extensions is not a list of extensions"
	end
	for _, extension in ipairs(source.pick_extensions) do
		if type(extension) ~= "string" or not extension:match("^[a-z_]+$") then
			return nil, "the source pick_extensions holds a value that is not a lowercase extension"
		end
		pick_list[#pick_list + 1] = extension
		pick_set[extension] = true
	end
	local failures = source.failures
	for _, code in ipairs({ "invalid", "write", "saved" }) do
		if type(failures) ~= "table" or type(failures[code]) ~= "string" or not failures[code]:match(CODE) then
			return nil, "the source failures name no " .. code .. " code"
		end
	end
	return {
		folder = source.folder,
		last_file = source.last_file,
		-- The page names a source after its identifier; nav_file is the navigation export.
		nav_file = source.nav_file,
		-- The file beside each saved source holding what the page compiled from it.
		compiled_suffix = source.compiled_suffix,
		compiled_format = source.compiled_format,
		compiled_version = source.compiled_version,
		max_file_bytes = source.max_file_bytes,
		max_name_length = source.max_name_length,
		export_extensions = extensions,
		-- The file types the native open panel offers (list) and accepts (set).
		pick_extension_list = pick_list,
		pick_extensions = pick_set,
		max_export_suffix = source.max_export_suffix,
		failures = { invalid = failures.invalid, write = failures.write, saved = failures.saved },
	}, nil
end





-- ===========================
-- ===========================
-- ======= 2/ Checking =======
-- ===========================
-- ===========================

--- Whether a text is well-formed UTF-8 (no overlong form, surrogate or value past U+10FFFF).
--- @param text string
--- @return boolean
function M.is_utf8(text)
	local i, n = 1, #text
	while i <= n do
		local c = text:byte(i)
		local length, low, high = 1, nil, nil
		if c < 0x80 then length = 1
		elseif c >= 0xC2 and c <= 0xDF then length = 2
		elseif c == 0xE0 then length, low = 3, 0xA0
		elseif c == 0xED then length, high = 3, 0x9F
		elseif c >= 0xE1 and c <= 0xEF then length = 3
		elseif c == 0xF0 then length, low = 4, 0x90
		elseif c >= 0xF1 and c <= 0xF3 then length = 4
		elseif c == 0xF4 then length, high = 4, 0x8F
		else return false end
		for k = 1, length - 1 do
			local b = text:byte(i + k)
			if not b then return false end
			local min = (k == 1 and low) or 0x80
			local max = (k == 1 and high) or 0xBF
			if b < min or b > max then return false end
		end
		i = i + length
	end
	return true
end

--- Checks one file the page wants to save.
--- @param settings table From M.settings.
--- @param payload any { filename, text }
--- @return boolean ok
--- @return string|nil detail Why the file is refused.
function M.check(settings, payload)
	if type(payload) ~= "table" then return false, "the save request is not a table" end
	local name, text = payload.filename, payload.text
	if type(name) ~= "string" or #name > settings.max_name_length or not name:match(FILE_NAME) then
		return false, "the file name is not a plain lowercase name"
	end
	if not EXTENSIONS[name:match("%.([a-z]+)$")] then
		return false, "the file type is not one the editor saves"
	end
	if type(text) ~= "string" or text == "" then return false, "the file is empty" end
	if #text > settings.max_file_bytes then return false, "the file is larger than its bound" end
	if not M.is_utf8(text) then return false, "the file is not UTF-8 text" end
	return true, nil
end

--- Reads a file the user picked in a native panel for the editor to open.
--- The name may be any the user chose; the type and size are bounded. An
--- Ergopti source or a .keylayout must be UTF-8 text; another tool's layout
--- file that is not UTF-8 (a UTF-16 KLC, a KbdEdit .kbe) goes to the page as
--- base64 bytes, which its format readers decode or refuse with their reason.
--- @param settings table From M.settings.
--- @param path string The chosen file.
--- @param read function read(path) -> text|nil.
--- @return table { filename, text }, { filename, data } or { code, detail } when refused.
function M.read_picked(settings, path, read)
	local name = type(path) == "string" and NativePath.basename(path) or nil
	local extension = name and name:match("%.([A-Za-z_]+)$")
	if not extension or not settings.pick_extensions[extension:lower()] then
		return { code = settings.failures.invalid, detail = "the file type is not one the editor opens" }
	end
	local text = read(path)
	if type(text) ~= "string" then return { code = settings.failures.invalid, detail = "the file is unreadable" } end
	if #text > settings.max_file_bytes then
		return { code = settings.failures.invalid, detail = "the file is larger than its bound" }
	end
	if M.is_utf8(text) then return { filename = name, text = text } end
	if EXTENSIONS[extension:lower()] then
		return { code = settings.failures.invalid, detail = "the file is not UTF-8 text" }
	end
	return { filename = name, data = Base64.encode(text) }
end

--- Checks one download the page wants written and decodes its bytes.
--- @param settings table From M.settings.
--- @param payload any { filename, data } with data the file's bytes as base64.
--- @return string|nil bytes
--- @return string|nil detail Why the download is refused.
function M.check_export(settings, payload)
	if type(payload) ~= "table" then return nil, "the download request is not a table" end
	local name, data = payload.filename, payload.data
	local extension = type(name) == "string" and #name <= settings.max_name_length and name:match(EXPORT_NAME)
	if not extension or name:find("..", 1, true) then return nil, "the download name is not a plain file name" end
	if not settings.export_extensions[extension] then return nil, "the download type is not one the editor writes" end
	-- Bounded before decoding: base64 carries three bytes in four characters.
	if type(data) ~= "string" or data == "" or #data > math.ceil(settings.max_file_bytes / 3) * 4 then
		return nil, "the download is empty or larger than its bound"
	end
	local bytes = Base64.decode(data)
	if type(bytes) ~= "string" then return nil, "the download is not base64" end
	if #bytes > settings.max_file_bytes then return nil, "the download is larger than its bound" end
	return bytes, nil
end

--- The first free path of a download in a folder: the name itself, then
--- « stem (2).ext » up to max_suffix.
--- @param folder string With a trailing separator.
--- @param name string A name M.check_export accepted.
--- @param exists function exists(path) -> boolean
--- @param max_suffix integer The settings' max_export_suffix.
--- @return string|nil path
function M.free_export_path(folder, name, exists, max_suffix)
	if not exists(folder .. name) then return folder .. name end
	local stem, extension = name:match("^(.-)(%.[a-z]+)$")
	for n = 2, max_suffix do
		local candidate = folder .. stem .. " (" .. n .. ")" .. extension
		if not exists(candidate) then return candidate end
	end
	return nil
end

--- Whether a saved file is a layout source the editor reopens.
--- @param settings table From M.settings.
--- @param name string
--- @return boolean
function M.is_source(settings, name)
	return name ~= settings.nav_file and name:match("%.toml$") ~= nil
end

--- Checks what the page compiled from a saved source for this driver's
--- emulation: { keylayout [, emulation] } as text, or { refused = true }.
--- @param settings table From M.settings.
--- @param compiled any
--- @return boolean ok
--- @return string|nil detail Why it is refused.
function M.check_compiled(settings, compiled)
	if type(compiled) ~= "table" then return false, "the compiled form is not a table" end
	if compiled.refused ~= nil then
		if compiled.refused ~= true or compiled.keylayout ~= nil or compiled.emulation ~= nil then
			return false, "a refused compiled form carries refused = true alone"
		end
		return true, nil
	end
	for _, field in ipairs({ "keylayout", "emulation" }) do
		local text = compiled[field]
		if (field == "keylayout" or text ~= nil) and (type(text) ~= "string" or text == ""
			or #text > settings.max_file_bytes or not M.is_utf8(text)) then
			return false, "the compiled " .. field .. " is not UTF-8 text within its bound"
		end
	end
	return true, nil
end

--- The name of a saved source's compiled file.
--- @param settings table From M.settings.
--- @param name string A source name (M.is_source).
--- @return string
function M.compiled_name(settings, name)
	return (name:gsub("%.toml$", "")) .. settings.compiled_suffix
end





-- ================================
-- ================================
-- ======= 3/ Operations ==========
-- ================================
-- ================================

--- Creates the open, save and export operations over a driver's ports.
--- env: settings (M.settings), config_dir (with a trailing slash), read(path),
---   read_bounded(path, max_bytes) -> text|nil, status (`ok`, `absent`,
---   `too_large` or `error`), detail, write(path, text) -> ok, err (creating
---   the folder), exists(path), log(level, message, ...), and for export
---   downloads_dir() -> folder|nil, reason (the user's Downloads folder,
---   which export never creates); for the saved sources the emulation picker
---   lists, delete(path) -> ok, encode_json(value), decode_json(text),
---   decode_toml(text) and list_names(folder) -> names|nil, err (nil, nil when
---   the folder does not exist).
--- @param env table
--- @return table { open, save, export, saved, saved_text, saved_payload, folder }
function M.new(env)
	local settings = env.settings
	if type(env.read_bounded) ~= "function" then error("source_store.new: env.read_bounded is required", 2) end
	local operations = {}

	local function folder()
		return env.config_dir .. settings.folder .. "/"
	end
	operations.folder = folder
	-- The code the page words when a saved source, or their folder, cannot be read.
	operations.saved_failure = settings.failures.saved

	--- Sends the page the last saved source, or none.
	--- @param on_done function on_done({ text, filename, folder })
	function operations.open(on_done)
		local data = { folder = folder() }
		local pointer = folder() .. settings.last_file
		if env.exists(pointer) then
			local name = env.read(pointer)
			name = type(name) == "string" and name:gsub("%s+$", "") or nil
			local ok = name and M.check(settings, { filename = name, text = "x" }) and M.is_source(settings, name)
			local text, status = nil, "invalid_name"
			if ok then text, status = env.read_bounded(folder() .. name, settings.max_file_bytes) end
			if type(text) == "string" and status == "ok" and M.is_utf8(text) then
				data.text, data.filename = text, name
			else
				env.log("error", "The last layout source named by %s is unreadable (%s).", pointer,
					type(text) == "string" and status == "ok" and "not UTF-8 text" or tostring(status))
			end
		end
		on_done(data)
	end

	--- Stores one file of the editor.
	--- @param payload table { filename, text }
	--- @param on_done function on_done(ok, code, detail, filename)
	function operations.save(payload, on_done)
		local ok, detail = M.check(settings, payload)
		if not ok then
			env.log("warn", "Refused a layout editor file: %s.", detail)
			on_done(false, settings.failures.invalid, detail, nil)
			return
		end
		local is_source = M.is_source(settings, payload.filename)
		if payload.compiled ~= nil then
			local compiled_ok, compiled_detail = M.check_compiled(settings, payload.compiled)
			if not is_source then compiled_ok, compiled_detail = false, "only a layout source carries a compiled form" end
			if not compiled_ok then
				env.log("warn", "Refused a layout editor file: %s.", compiled_detail)
				on_done(false, settings.failures.invalid, compiled_detail, nil)
				return
			end
		end
		local path = folder() .. payload.filename
		local written, write_err = env.write(path, payload.text)
		if not written then
			env.log("error", "The layout editor file %s could not be written: %s.", path, tostring(write_err))
			on_done(false, settings.failures.write, tostring(write_err), payload.filename)
			return
		end
		if is_source then
			-- What the page compiled belongs to this text: an older one is removed,
			-- so the picker never emulates another version of the source.
			local compiled_path = folder() .. M.compiled_name(settings, payload.filename)
			local kept, keep_err = true, nil
			if payload.compiled ~= nil then
				local compiled = { format = settings.compiled_format, version = settings.compiled_version,
					refused = payload.compiled.refused, keylayout = payload.compiled.keylayout,
					emulation = payload.compiled.emulation }
				kept, keep_err = env.write(compiled_path, env.encode_json(compiled))
			elseif env.exists(compiled_path) then
				kept, keep_err = env.delete(compiled_path), "cannot delete " .. compiled_path
			end
			if not kept then
				env.log("error", "The compiled form of %s could not be kept: %s.", path, tostring(keep_err))
				on_done(false, settings.failures.write, tostring(keep_err), payload.filename)
				return
			end
			local pointed, pointer_err = env.write(folder() .. settings.last_file, payload.filename .. "\n")
			if not pointed then
				env.log("error", "The last layout source could not be recorded: %s.", tostring(pointer_err))
				on_done(false, settings.failures.write, tostring(pointer_err), payload.filename)
				return
			end
		end
		env.log("info", "Layout editor file saved: %s.", path)
		on_done(true, nil, path, payload.filename)
	end

	--- Writes one download of the editor to the Downloads folder.
	--- @param payload table { filename, data }
	--- @param on_done function on_done(ok, code, detail, path)
	function operations.export(payload, on_done)
		local bytes, detail = M.check_export(settings, payload)
		if not bytes then
			env.log("warn", "Refused a layout editor download: %s.", detail)
			on_done(false, settings.failures.invalid, detail, nil)
			return
		end
		local downloads, reason = nil, "the driver names no Downloads folder"
		if type(env.downloads_dir) == "function" then downloads, reason = env.downloads_dir() end
		if type(downloads) ~= "string" or not env.exists(downloads) then
			detail = type(downloads) == "string" and (downloads .. " does not exist") or tostring(reason)
			env.log("error", "The layout editor download has no destination: %s.", detail)
			on_done(false, settings.failures.write, detail, nil)
			return
		end
		local path = M.free_export_path(downloads:gsub("/+$", "") .. "/", payload.filename, env.exists,
			settings.max_export_suffix)
		if not path then
			detail = "every name for " .. payload.filename .. " is taken in " .. downloads
			env.log("error", "The layout editor download was not written: %s.", detail)
			on_done(false, settings.failures.write, detail, nil)
			return
		end
		local written, write_err = env.write(path, bytes)
		if not written then
			env.log("error", "The layout editor download %s could not be written: %s.", path, tostring(write_err))
			on_done(false, settings.failures.write, tostring(write_err), nil)
			return
		end
		env.log("info", "Layout editor download written: %s.", path)
		on_done(true, nil, nil, path)
	end

	--- Reads one saved source's compiled file.
	--- @param name string The source's file name.
	--- @return table|nil compiled { refused } or { keylayout [, emulation] }; nil when absent.
	--- @return string|nil detail Why a present file is unusable.
	local function read_compiled(name)
		local path = folder() .. M.compiled_name(settings, name)
		if not env.exists(path) then return nil, nil end
		-- The two compiled texts, each within the file bound, and their JSON escapes.
		local text, status = env.read_bounded(path, settings.max_file_bytes * 4)
		if type(text) ~= "string" or status ~= "ok" then return nil, "unreadable (" .. tostring(status) .. ")" end
		local decoded_ok, compiled = pcall(env.decode_json, text)
		if not decoded_ok or type(compiled) ~= "table" or compiled.format ~= settings.compiled_format
			or compiled.version ~= settings.compiled_version then
			return nil, "not a compiled form of version " .. settings.compiled_version
		end
		local ok, detail = M.check_compiled(settings, { refused = compiled.refused,
			keylayout = compiled.keylayout, emulation = compiled.emulation })
		if not ok then return nil, detail end
		return compiled, nil
	end

	--- Every saved source, for the « Layout to emulate » picker: its name (the
	--- source's layout.name, else its file name when it cannot be read) and
	--- whether this driver can emulate it, else why not.
	--- @param composed_text string|nil The source stored in the composer's slot,
	---   which the emulation types while the composed layout is the emulated one.
	--- @return table entries Array of { file, name, emulable, reason = nil |
	---   "not_compiled" | "refused" | "unreadable", composed = whether it is that source }.
	function operations.saved(composed_text)
		for _, port in ipairs({ "list_names", "decode_toml", "decode_json" }) do
			if type(env[port]) ~= "function" then error("source_store.saved: env." .. port .. " is required", 2) end
		end
		local names, list_err = env.list_names(folder())
		if names == nil and list_err ~= nil then
			env.log("error", "The saved layout sources could not be listed: %s.", tostring(list_err))
			error("the saved layout sources could not be listed: " .. tostring(list_err), 0)
		end
		local entries = {}
		for _, name in ipairs(names or {}) do
			if M.is_source(settings, name) and M.check(settings, { filename = name, text = "x" }) then
				local entry = { file = name, name = name, emulable = false, composed = false }
				local text, status = env.read_bounded(folder() .. name, settings.max_file_bytes)
				local decoded_ok, document = false, nil
				if type(text) == "string" and status == "ok" then decoded_ok, document = pcall(env.decode_toml, text) end
				local layout = decoded_ok and type(document) == "table" and document.layout or nil
				if type(layout) ~= "table" or type(layout.name) ~= "string" or not layout.name:match("%S") then
					entry.reason = "unreadable"
					env.log("warn", "The saved layout source %s is unreadable or has no name.", name)
				else
					entry.name = layout.name
					entry.composed = text == composed_text
					local compiled, detail = read_compiled(name)
					if compiled == nil then
						entry.reason = "not_compiled"
						if detail then env.log("warn", "The compiled form of %s is unusable: %s.", name, detail) end
					elseif compiled.refused == true then
						entry.reason = "refused"
					else
						entry.emulable = true
					end
				end
				entries[#entries + 1] = entry
			end
		end
		return entries
	end

	--- The text of one saved source, for the editor to open again.
	--- @param name string The source's file name, as saved() lists it.
	--- @return string|nil text
	--- @return string|nil detail Why it cannot be read.
	function operations.saved_text(name)
		if type(name) ~= "string" or not M.check(settings, { filename = name, text = "x" })
			or not M.is_source(settings, name) then
			return nil, "not a saved layout source name"
		end
		local text, status = env.read_bounded(folder() .. name, settings.max_file_bytes)
		if type(text) ~= "string" or status ~= "ok" or not M.is_utf8(text) then
			return nil, "the saved layout source " .. name .. " is unreadable (" .. tostring(status) .. ")"
		end
		return text, nil
	end

	--- What the composer's store needs to emulate one saved source.
	--- @param name string The source's file name, as saved() lists it.
	--- @return table|nil payload { source, keylayout [, emulation] }
	--- @return string|nil detail Why it cannot be emulated.
	function operations.saved_payload(name)
		local text, unreadable = operations.saved_text(name)
		if text == nil then return nil, unreadable end
		local compiled, detail = read_compiled(name)
		if compiled == nil then return nil, detail or ("the saved layout source " .. name .. " has no compiled form") end
		if compiled.refused == true then return nil, "this driver cannot emulate " .. name end
		return { source = text, keylayout = compiled.keylayout, emulation = compiled.emulation }, nil
	end

	return operations
end

return M
