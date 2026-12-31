--- common/updater/engine/config_backup/core.lua

--- ==============================================================================
--- MODULE: Configuration Backup (Shared)
--- DESCRIPTION:
--- Owns the timestamped backup of the whole user configuration that a release
--- install from the Versions window makes before anything is downloaded, and
--- the restore of such a backup. The rules (which files, where, what name) are
--- the `config_backup` block of common/updater/data/defaults.json; the
--- macOS and Linux drivers supply the folders and the file I/O.
---
--- FEATURES & RATIONALE:
--- 1. The whole configuration: every file of the configuration folder whose
---    extension the rules list (config.toml, the tap-hold and layer files, the
---    personal hotstrings and shortcuts, the JSON settings), in every subfolder
---    but the excluded top-level ones (the backups themselves, the metrics
---    data). A driver adds the files that live outside that folder as file
---    roots (the Linux settings store).
--- 2. Verified and complete, or nothing: every copy is written create-only and
---    read back; the manifest is written last, so a folder without one is an
---    interrupted backup that latest() and restore() never use.
--- 3. Restore backs up first: the configuration it replaces becomes a
---    pre-restore backup, then every file is checked present before the first
---    one is written back.
--- 4. Paths are relative to named roots, never absolute, and a path climbing
---    out of its root is refused, so a manifest cannot write outside the
---    configuration.
--- 5. Pure Lua: no driver require, no io, no os.
--- ==============================================================================

local M = {}
local NativePath = require("core.fs.engine.native_path")
local PersonalCode = require("updater.engine.config_backup.personal_code")

M.SCHEMA_VERSION = 1

-- A backup id is a folder name; a release tag inside it keeps only these bytes.
local TAG_SAFE = "[^%w%._%-]"
local STAMP_PATTERN = "^%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d$"
local ISO_PATTERN = "^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$"
local ROOT_ID_PATTERN = "^[a-z][a-z_]*$"

--- A backup timestamp is a real UTC civil time, not merely sortable text.
local function valid_iso(value)
	if type(value) ~= "string" or not value:match(ISO_PATTERN) then return false end
	local year, month, day, hour, minute, second = value:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)Z$")
	year, month, day = tonumber(year), tonumber(month), tonumber(day)
	hour, minute, second = tonumber(hour), tonumber(minute), tonumber(second)
	if year < 1 or month < 1 or month > 12 or hour > 23 or minute > 59 or second > 60 then return false end
	local days = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
	if month == 2 and (year % 400 == 0 or (year % 4 == 0 and year % 100 ~= 0)) then days[2] = 29 end
	return day >= 1 and day <= days[month]
end





-- ===================================
-- ===================================
-- ======= 1/ Rules and Paths ========
-- ===================================
-- ===================================

--- Validates the `config_backup` block of the shared updater defaults.
--- @param defaults table Decoded defaults.json.
--- @return table|nil rules { folder, manifest, kinds, extensions, excluded, device_files, personal_code }
--- @return string|nil error Why the block is unusable.
function M.rules(defaults)
	local block = type(defaults) == "table" and defaults.config_backup or nil
	if type(block) ~= "table" then return nil, "updater defaults declare no config_backup block" end
	local function name(value)
		return type(value) == "string" and value ~= "" and not value:find("[/\\]") and value ~= "."
			and value ~= ".."
	end
	if not name(block.folder) or not name(block.manifest) then
		return nil, "config_backup needs a folder and a manifest name"
	end
	local kinds = block.kinds
	if type(kinds) ~= "table" or not name(kinds.pre_install) or not name(kinds.pre_restore)
		or kinds.pre_install == kinds.pre_restore then
		return nil, "config_backup needs two distinct kind prefixes"
	end
	if type(block.include_extensions) ~= "table" or #block.include_extensions == 0 then
		return nil, "config_backup lists no extension"
	end
	local extensions = {}
	for _, extension in ipairs(block.include_extensions) do
		if type(extension) ~= "string" or not extension:match("^%.[%w]+$") then
			return nil, "config_backup has an invalid extension"
		end
		extensions[#extensions + 1] = extension:lower()
	end
	local excluded = {}
	for _, dir in ipairs(type(block.exclude_dirs) == "table" and block.exclude_dirs or {}) do
		if not name(dir) then return nil, "config_backup has an invalid excluded folder" end
		excluded[dir] = true
	end
	-- Backing the backups up would copy every earlier backup into each new one.
	if not excluded[block.folder] then
		return nil, "config_backup must exclude its own folder"
	end
	local device_files = {}
	for _, file in ipairs(type(block.device_files) == "table" and block.device_files or {}) do
		if not name(file) then return nil, "config_backup has an invalid device file" end
		device_files[file] = true
	end
	local code, unsaid = PersonalCode.rules(block.personal_code, extensions, name)
	if not code then return nil, unsaid end
	return {
		folder = block.folder,
		manifest = block.manifest,
		kinds = { pre_install = kinds.pre_install, pre_restore = kinds.pre_restore },
		extensions = extensions,
		excluded = excluded,
		device_files = device_files,
		personal_code = code,
	}, nil
end

--- Joins a directory and a relative path with exactly one slash.
--- @param dir string
--- @param relative string
--- @return string
local function join(dir, relative)
	return (dir:gsub("/+$", "")) .. "/" .. relative
end

--- The parent directory of a path.
--- @param path string
--- @return string
local function parent(path)
	return NativePath.dirname(path) or path
end

--- Whether a relative path stays inside its root: no absolute path, no empty,
--- "." or ".." segment.
--- @param relative any
--- @return boolean
local function contained(relative)
	if type(relative) ~= "string" or relative == "" or relative:sub(1, 1) == "/"
		or relative:find("\\", 1, true) or relative:find("\0", 1, true) then
		return false
	end
	for segment in (relative .. "/"):gmatch("([^/]*)/") do
		if segment == "" or segment == "." or segment == ".." then return false end
	end
	return true
end

M._contained = contained

--- Only compare identities represented exactly on every supported Lua runtime.
local function valid_identity(identity)
	local function component(value)
		return type(value) == "number" and value >= 0 and value < 9007199254740992 and value % 1 == 0
	end
	return type(identity) == "table" and component(identity.dev) and component(identity.ino)
end





-- ===================================
-- ===================================
-- ======= 2/ The Owner ==============
-- ===================================
-- ===================================

--- Creates the backup owner of one driver.
--- @param options table {
---   rules = M.rules() result,
---   roots = array of { id, dir } (the first holds the backups), { id, file }, or
---           { id, name, port = { read() -> content|nil, status ("absent" or an
---           error), replace(content) -> true|nil, err } } for settings a driver
---           keeps in a native store rather than a file (the macOS API entries),
---   io = { list(dir) -> entries|nil, err (entries: { name, kind = "file"|"dir"|"other" }),
---          directory_status(path) -> "present"|"absent"|"error", detail,
---          directory_identity(path) -> { dev, ino }|nil, err,
---          read(path) -> content|nil, status ("absent" or an error),
---          make_dir(path) -> true|nil, err, create(path, content) -> true|nil, err
---          (create-only), replace(path, content) -> true|nil, err (atomic) },
---   json = { encode(value) -> string, decode(text) -> value|nil, err },
---   clock = function() -> { stamp = "YYYYMMDD-HHMMSS", iso = "YYYY-MM-DDTHH:MM:SSZ" },
---   logger, log }
--- @return table owner { create, latest, restore, copy_out, holds_code, bring_in, folder }
function M.new(options)
	assert(type(options) == "table" and type(options.rules) == "table", "config_backup needs its rules")
	assert(type(options.roots) == "table" and #options.roots > 0, "config_backup needs its roots")
	local io_port, json, clock = options.io, options.json, options.clock
	assert(type(io_port) == "table" and type(io_port.list) == "function" and type(io_port.read) == "function"
		and type(io_port.make_dir) == "function" and type(io_port.make_dir_exclusive) == "function" and type(io_port.create) == "function"
		and type(io_port.directory_status) == "function"
		and type(io_port.directory_identity) == "function"
		and type(io_port.replace) == "function", "config_backup needs its file ports")
	assert(type(json) == "table" and type(json.encode) == "function" and type(json.decode) == "function",
		"config_backup needs a JSON codec")
	assert(type(clock) == "function", "config_backup needs a clock")
	local Logger, LOG = options.logger, options.log or "config_backup"
	assert(type(Logger) == "table", "config_backup needs a logger")
	local rules = options.rules

	local roots, by_id = {}, {}
	for index, root in ipairs(options.roots) do
		assert(type(root) == "table" and type(root.id) == "string" and root.id:match(ROOT_ID_PATTERN)
			and not by_id[root.id], "config_backup roots need distinct ids")
		local is_port = type(root.port) == "table"
		assert((type(root.dir) == "string" and root.dir:sub(1, 1) == "/")
			or (type(root.file) == "string" and root.file:sub(1, 1) == "/")
			or (is_port and type(root.port.read) == "function" and type(root.port.replace) == "function"
				and type(root.name) == "string" and contained(root.name) and not root.name:find("/", 1, true)),
			"config_backup roots are absolute folders or files, or named native ports")
		assert(index > 1 or root.dir ~= nil, "the first config_backup root is the configuration folder")
		local dir = root.dir and (root.dir:gsub("/+$", "")) or nil
		if dir == "" then dir = "/" end
		local entry = { id = root.id, dir = dir, file = root.file,
			name = is_port and root.name or nil, port = is_port and root.port or nil }
		roots[#roots + 1] = entry
		by_id[root.id] = entry
	end
	local folder = join(roots[1].dir, rules.folder)
	local owner = { folder = folder }

	--- Collects every file of a folder root the rules include.
	--- @param root table
	--- @return table|nil files { { root, path } }
	--- @return string|nil error
	--- @return table skipped Relative paths neither file nor folder (a link to a folder).
	local function walk(root)
		local files, skipped = {}, {}
		local pending = { "" }
		while #pending > 0 do
			local relative = table.remove(pending, 1)
			local dir = relative == "" and root.dir or join(root.dir, relative)
			local entries, err = io_port.list(dir)
			if entries == nil then
				-- An absent configuration folder has nothing to back up.
				if relative == "" and err == "absent" then return files, nil, skipped end
				return nil, "cannot list " .. dir .. ": " .. tostring(err), skipped
			end
			local present = {}
			if relative == "" then
				for _, entry in ipairs(entries) do
					if type(entry.name) == "string" then present[entry.name] = true end
				end
			end
			table.sort(entries, function(a, b) return a.name < b.name end)
			for _, entry in ipairs(entries) do
				local name = entry.name
				local path = relative == "" and name or (relative .. "/" .. name)
				if type(name) ~= "string" or not contained(name) then
					return nil, "unexpected entry name in " .. dir, skipped
				elseif entry.kind == "dir" then
					local excluded = relative == "" and rules.excluded[name] == true
					if relative == "" and not excluded then
						for canonical in pairs(rules.excluded) do
							if not present[canonical] and name:lower() == canonical:lower() then
								local status, detail = io_port.directory_status(join(root.dir, canonical))
								if status == "present" then
									local actual, actual_err = io_port.directory_identity(join(root.dir, name))
									local expected, expected_err = io_port.directory_identity(join(root.dir, canonical))
									if not valid_identity(actual) or not valid_identity(expected) then
										return nil, "cannot establish excluded folder identity: "
											.. tostring(actual_err or expected_err), skipped
									end
									if actual.dev == expected.dev and actual.ino == expected.ino then excluded = true; break end
									status = "absent" -- the probed directory is a distinct entry
								end
								if status ~= "absent" then
									return nil, "cannot classify excluded folder " .. canonical .. ": " .. tostring(detail), skipped
								end
							end
						end
					end
					if not excluded then pending[#pending + 1] = path end
				elseif entry.kind == "file" then
					if PersonalCode.ends_with(rules.extensions, name) then files[#files + 1] = { root = root.id, path = path } end
				else
					skipped[#skipped + 1] = path
				end
			end
		end
		return files, nil, skipped
	end

	--- Whether a file root lies inside the configuration folder, where the walk
	--- already copies it.
	--- @param file string
	--- @return boolean
	local function inside_config(file)
		local prefix = NativePath.with_trailing_separator(roots[1].dir)
		return file:sub(1, #prefix) == prefix
	end

	--- Reads the current bytes of every file to back up.
	--- @return table|nil entries { { root, path, source, content } }
	--- @return string|nil error
	--- @return table skipped
	local function snapshot()
		local entries, skipped = {}, {}
		for _, root in ipairs(roots) do
			if root.dir then
				local files, err, root_skipped = walk(root)
				for _, path in ipairs(root_skipped) do skipped[#skipped + 1] = root.id .. "/" .. path end
				if not files then return nil, err, skipped end
				for _, file in ipairs(files) do
					local source = join(root.dir, file.path)
					local content, status = io_port.read(source)
					if content == nil then
						return nil, "cannot read " .. source .. ": " .. tostring(status), skipped
					end
					entries[#entries + 1] = { root = root.id, path = file.path, source = source, content = content }
				end
			elseif root.port then
				local content, status = root.port.read()
				if type(content) == "string" then
					entries[#entries + 1] = { root = root.id, path = root.name, source = root.id, content = content }
				elseif status ~= "absent" then
					return nil, "cannot read " .. root.id .. ": " .. tostring(status), skipped
				end
			elseif not inside_config(root.file) then
				local content, status = io_port.read(root.file)
				if content ~= nil then
					local name = NativePath.basename(root.file)
					entries[#entries + 1] = { root = root.id, path = name, source = root.file, content = content }
				elseif status ~= "absent" then
					return nil, "cannot read " .. root.file .. ": " .. tostring(status), skipped
				end
			end
		end
		return entries, nil, skipped
	end

	--- Where one root's file lives.
	--- @param root_id string
	--- @param path string
	--- @return string|nil
	local function target(root_id, path)
		local root = by_id[root_id]
		if not root or not contained(path) then return nil end
		if root.dir then return join(root.dir, path) end
		if root.port then return root.name == path and root or nil end
		return NativePath.basename(root.file) == path and root.file or nil
	end

	--- Makes one backup of the current configuration.
	--- @param kind string "pre_install" or "pre_restore".
	--- @param meta table|nil { tag, from_version } recorded in the manifest.
	--- @return table|nil record { id, path, kind, created_at, tag, from_version, files }
	--- @return string|nil error
	function owner.create(kind, meta)
		local prefix = rules.kinds[kind]
		assert(prefix ~= nil, "unknown config_backup kind")
		meta = type(meta) == "table" and meta or {}
		Logger.start(LOG, "Backing up the configuration (%s)…", kind)
		local time = clock()
		if type(time) ~= "table" or type(time.stamp) ~= "string" or not time.stamp:match(STAMP_PATTERN)
			or not valid_iso(time.iso) then
			Logger.error(LOG, "Configuration backup refused: the clock gave no usable time.")
			return nil, "clock"
		end
		local entries, err, skipped = snapshot()
		if not entries then
			Logger.error(LOG, "Configuration backup refused: %s.", tostring(err))
			return nil, err
		end
		for _, path in ipairs(skipped) do
			Logger.warn(LOG, "Backup skips '%s': it is neither a file nor a folder of its own.", path)
		end
		local id = prefix .. "-" .. time.stamp
		local tag = type(meta.tag) == "string" and meta.tag:gsub(TAG_SAFE, "") or ""
		if tag ~= "" then id = id .. "-" .. tag end
		local made, make_err = io_port.make_dir(folder)
		if not made then
			Logger.error(LOG, "Configuration backup refused: cannot create %s: %s.", folder, tostring(make_err))
			return nil, "cannot create " .. folder
		end
		-- Keep collision suffixes monotonic even when an older backup was removed.
		local base = id
		local siblings, list_err = io_port.list(folder)
		if not siblings then
			Logger.error(LOG, "Configuration backup refused: cannot list its backup folder.")
			return nil, "cannot list " .. folder .. ": " .. tostring(list_err)
		end
		local highest
		for _, sibling in ipairs(siblings) do
			local name = sibling.name
			local suffix = type(name) == "string" and name:sub(1, #base + 1) == base .. "-"
				and name:sub(#base + 2):match("^[1-9]%d*$") or nil
			if name == base then suffix = "1" end
			if suffix and (not highest or #suffix > #highest or (#suffix == #highest and suffix > highest)) then
				highest = suffix
			end
		end
		if highest then
			local carry, digits = 1, {}
			for index = #highest, 1, -1 do
				local digit = tonumber(highest:sub(index, index)) + carry
				if digit >= 10 then digit, carry = digit - 10, 1 else carry = 0 end
				digits[index] = tostring(digit)
			end
			id = base .. "-" .. (carry == 1 and "1" or "") .. table.concat(digits)
		end
		local path = join(folder, id)
		local path_ok, path_err = io_port.make_dir_exclusive(path)
		if not path_ok then
			Logger.error(LOG, "Configuration backup refused: cannot create %s: %s.", path, tostring(path_err))
			return nil, "cannot create " .. path
		end
		local manifest_files = {}
		for _, entry in ipairs(entries) do
			local copy = join(path, entry.root .. "/" .. entry.path)
			local dir_ok, dir_err = io_port.make_dir(parent(copy))
			local written, write_err = false, dir_err
			if dir_ok then written, write_err = io_port.create(copy, entry.content) end
			if not written then
				Logger.error(LOG, "Configuration backup failed writing %s: %s.", copy, tostring(write_err))
				return nil, "cannot write " .. copy
			end
			local back = io_port.read(copy)
			if back ~= entry.content then
				Logger.error(LOG, "Configuration backup failed: %s does not read back as written.", copy)
				return nil, "verification failed for " .. copy
			end
			manifest_files[#manifest_files + 1] = { root = entry.root, path = entry.path }
		end
		local record = {
			schema_version = M.SCHEMA_VERSION,
			id = id,
			kind = kind,
			created_at = time.iso,
			tag = type(meta.tag) == "string" and meta.tag or "",
			from_version = type(meta.from_version) == "string" and meta.from_version or "",
			files = manifest_files,
		}
		local encoded, encode_err = json.encode(record)
		if type(encoded) ~= "string" then
			Logger.error(LOG, "Configuration backup failed encoding its manifest: %s.", tostring(encode_err))
			return nil, "cannot encode the manifest"
		end
		local manifest_path = join(path, rules.manifest)
		local wrote, manifest_err = io_port.create(manifest_path, encoded)
		if not wrote then
			Logger.error(LOG, "Configuration backup failed writing its manifest: %s.", tostring(manifest_err))
			return nil, "cannot write the manifest"
		end
		if io_port.read(manifest_path) ~= encoded then
			Logger.error(LOG, "Configuration backup failed: its manifest does not read back as written.")
			return nil, "verification failed for the manifest"
		end
		record.path = path
		Logger.success(LOG, "Configuration backed up to %s (%d file(s)).", path, #manifest_files)
		return record, nil
	end

	--- Reads and validates one backup's manifest.
	--- @param id string Backup folder name.
	--- @return table|nil record
	--- @return string|nil error
	local function load(id)
		if type(id) ~= "string" or not contained(id) or id:find("/", 1, true) then return nil, "invalid id" end
		local path = join(folder, id)
		local raw, status = io_port.read(join(path, rules.manifest))
		if raw == nil then return nil, "no manifest (" .. tostring(status) .. ")" end
		local record, decode_err = json.decode(raw)
		if type(record) ~= "table" or decode_err then return nil, "unreadable manifest" end
		if record.schema_version ~= M.SCHEMA_VERSION or record.id ~= id
			or type(record.files) ~= "table" or rules.kinds[record.kind] == nil
			or not valid_iso(record.created_at)
			or type(record.tag) ~= "string" or type(record.from_version) ~= "string" then
			return nil, "unexpected manifest"
		end
		local count = 0
		for index in pairs(record.files) do
			if type(index) ~= "number" or index < 1 or index % 1 ~= 0 then return nil, "unexpected manifest" end
			count = count + 1
		end
		local seen = {}
		for index = 1, count do
			local file = record.files[index]
			if type(file) ~= "table" or not target(file.root, file.path) then
				return nil, "manifest names a file outside the configuration"
			end
			local identity = file.root .. "\0" .. file.path
			if seen[identity] then return nil, "manifest repeats a configuration file" end
			seen[identity] = true
		end
		record.path = path
		return record, nil
	end

	--- Compare collision suffixes as decimal strings, without integer overflow.
	local function newer(left, right)
		if left.created_at ~= right.created_at then return left.created_at > right.created_at end
		if left.tag == right.tag then
			local left_base, left_suffix = left.id:match("^(.*)%-([1-9]%d*)$")
			local right_base, right_suffix = right.id:match("^(.*)%-([1-9]%d*)$")
			if left_base and left_base == right_base then
				if #left_suffix ~= #right_suffix then return #left_suffix > #right_suffix end
				return left_suffix > right_suffix
			end
		end
		return left.id > right.id
	end

	--- The newest complete backup of one kind, or nil when there is none.
	--- @param kind string
	--- @return table|nil record
	function owner.latest(kind)
		local prefix = rules.kinds[kind]
		assert(prefix ~= nil, "unknown config_backup kind")
		local entries = io_port.list(folder)
		if entries == nil then return nil end
		local candidates = {}
		for _, entry in ipairs(entries) do
			local name = entry.name
			if entry.kind == "dir" and type(name) == "string" and name:sub(1, #prefix + 1) == prefix .. "-" then
				local record = load(name)
				if record and record.kind == kind then candidates[#candidates + 1] = record end
			end
		end
		while #candidates > 0 do
			local best = 1
			for index = 2, #candidates do
				if newer(candidates[index], candidates[best]) then best = index end
			end
			local record = table.remove(candidates, best)
			local complete = true
			for _, file in ipairs(record.files) do
				if io_port.read(join(record.path, file.root .. "/" .. file.path)) == nil then
					complete = false
					break
				end
			end
			if complete then return record end
		end
		return nil
	end

	--- Writes the copies of a backup over the current configuration.
	--- @param files table { { root, path } }
	--- @param copies table Their contents, in the same order.
	--- @param pre table The backup of what is replaced, named when a write fails.
	--- @return boolean written
	local function write_back(files, copies, pre)
		for index, file in ipairs(files) do
			local destination = target(file.root, file.path)
			local written, write_err = false, nil
			if type(destination) == "table" then
				-- A native port: written back, and read back, through its owner.
				written, write_err = destination.port.replace(copies[index])
				if written and destination.port.read() ~= copies[index] then
					written, write_err = false, "the native store does not hold the restored value"
				end
				destination = destination.id
			else
				local dir_ok, dir_err = io_port.make_dir(parent(destination))
				write_err = dir_err
				if dir_ok then written, write_err = io_port.replace(destination, copies[index]) end
				-- POSIX renames by name and neither OS denies a same-user process the
				-- staging name, so a swap before the rename cannot be refused. Reading
				-- the file back is what keeps a substituted file from reporting success.
				if written and io_port.read(destination) ~= copies[index] then
					written, write_err = false, "the published file does not hold the restored bytes"
				end
			end
			if not written then
				Logger.error(LOG, "Restore failed writing %s: %s; the replaced configuration is in %s.",
					destination, tostring(write_err), pre.path)
				return false
			end
		end
		return true
	end

	--- Puts a backup back: backs the current configuration up first, checks
	--- every copy is present, then writes each file back.
	--- @param id string Backup folder name.
	--- @return boolean restored
	--- @return string|nil reason "missing", "backup" or "write"
	--- @return table|nil pre_restore The backup of the replaced configuration.
	function owner.restore(id)
		Logger.start(LOG, "Restoring the configuration backup %s…", tostring(id))
		local record, err = load(id)
		if not record then
			Logger.error(LOG, "Restore refused: backup %s is %s.", tostring(id), tostring(err))
			return false, "missing", nil
		end
		local copies = {}
		for index, file in ipairs(record.files) do
			local content = io_port.read(join(record.path, file.root .. "/" .. file.path))
			if content == nil then
				Logger.error(LOG, "Restore refused: %s/%s is missing from the backup.", file.root, file.path)
				return false, "missing", nil
			end
			copies[index] = content
		end
		local pre, pre_err = owner.create("pre_restore", { from_version = record.from_version })
		if not pre then
			Logger.error(LOG, "Restore refused: the current configuration could not be backed up (%s).",
				tostring(pre_err))
			return false, "backup", nil
		end
		if not write_back(record.files, copies, pre) then return false, "write", pre end
		Logger.success(LOG, "Configuration restored from %s (%d file(s)).", record.path, #record.files)
		return true, nil, pre
	end

	--- The files of a configuration folder another computer can use.
	--- @param dir string This computer's configuration folder, or a copy made by copy_out().
	--- @return table|nil files { { root, path } }
	--- @return string|nil error
	local function travelling(dir)
		local files, err, skipped = walk({ id = roots[1].id, dir = dir })
		if not files then return nil, err end
		for _, path in ipairs(skipped) do
			Logger.warn(LOG, "'%s' is left out: it is neither a file nor a folder of its own.", path)
		end
		local kept = {}
		for _, file in ipairs(files) do
			if not rules.device_files[file.path] then kept[#kept + 1] = file end
		end
		return kept, nil
	end

	--- Copies the configuration folder into a new folder, for a file that another computer
	--- will read (common/settings/engine/backup/backup_job.lua).
	--- @param destination string
	--- @return integer|nil count
	--- @return string|nil error
	function owner.copy_out(destination)
		local files, err = travelling(roots[1].dir)
		if not files then return nil, err end
		local made, make_err = io_port.make_dir(destination)
		if not made then return nil, "cannot create " .. destination .. ": " .. tostring(make_err) end
		for _, file in ipairs(files) do
			local content, status = io_port.read(join(roots[1].dir, file.path))
			if content == nil then return nil, "cannot read " .. file.path .. ": " .. tostring(status) end
			local copy = join(destination, file.path)
			local written, write_err = io_port.make_dir(parent(copy))
			if written then written, write_err = io_port.create(copy, content) end
			if not written then return nil, "cannot write " .. copy .. ": " .. tostring(write_err) end
		end
		return #files, nil
	end

	--- A file of the configuration of this computer, as text.
	local function here(path) return (io_port.read(join(roots[1].dir, path))) end

	--- What a configuration to bring in would run and that is not already here.
	--- @param source string
	--- @return table|boolean|nil found As PersonalCode.holds().
	--- @return string|nil error
	function owner.holds_code(source)
		local files, err = travelling(source)
		if not files then return nil, err end
		return PersonalCode.holds(rules.personal_code, files, function(path) return io_port.read(join(source, path)) end, here)
	end

	--- Replaces the configuration by what copy_out() gave, here or on another computer. The
	--- current one is backed up first; a file the copy does not hold stays.
	--- @param source string
	--- @param with_code boolean|nil Whether its personal code comes too. Without an answer,
	---   code that is not already here refuses the whole.
	--- @return boolean restored
	--- @return string|nil reason "missing", "asks-code", "code-switch", "backup" or "write"
	--- @return table|nil pre_restore The backup of the replaced configuration.
	function owner.bring_in(source, with_code)
		Logger.start(LOG, "Bringing in a saved configuration…")
		local files, err = travelling(source)
		local copies = {}
		for index, file in ipairs(files or {}) do
			copies[index], err = io_port.read(join(source, file.path))
			if copies[index] == nil then files = nil; break end
		end
		if not files or #files == 0 then
			Logger.error(LOG, "Saved configuration refused: %s.", tostring(err or "it holds no file"))
			return false, "missing", nil
		end
		local admitted, kept, detail = PersonalCode.admit(rules.personal_code, files, copies, here, with_code)
		if not admitted then
			Logger.error(LOG, "Saved configuration refused: %s.", detail)
			return false, kept, nil
		end
		files, copies = admitted, kept
		local pre, pre_err = owner.create("pre_restore", {})
		if not pre then
			Logger.error(LOG, "Saved configuration refused: the current one could not be backed up (%s).", tostring(pre_err))
			return false, "backup", nil
		end
		if not write_back(files, copies, pre) then return false, "write", pre end
		Logger.success(LOG, "Saved configuration brought in (%d file(s)).", #files)
		return true, nil, pre
	end

	return owner
end

return M
