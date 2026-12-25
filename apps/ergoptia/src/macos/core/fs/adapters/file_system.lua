--- core/fs/adapters/file_system.lua

--- ==============================================================================
--- MODULE: FileSystem Adapter (Hammerspoon)
--- DESCRIPTION:
--- Hammerspoon implementation of the FileSystem port contract defined in
--- apps/ergoptia/src/_shared/core/ports/FileSystem.spec.js. Wraps Lua's io.open and
--- hs.fs behind the five canonical methods (read, write, append, exists, delete)
--- so domain modules perform file I/O without coupling to OS-specific APIs.
---
--- FEATURES & RATIONALE:
--- 1. UTF-8 everywhere: all reads and writes use the "r"/"w"/"a" modes which
---    pass raw bytes through. Hammerspoon on macOS runs in a UTF-8 locale so
---    string content is already UTF-8 by default.
--- 2. Fail-safe returns: read() returns nil on any error; write/append/delete
---    return false. No exceptions propagate to the caller.
--- 3. Defensive pcall: every io.open / hs.fs call is wrapped in pcall because
---    permission errors and locked files can panic the Lua runtime.
--- 4. Classified creation: prepare_parent_for_create() creates only missing
---    directory components on a previously resolved route, then revalidates
---    every observed symlink before a caller may classify the final file.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")
local OperationReporter = require("diagnostics.engine.operation_reporter")
local FsDir  = require("core.fs.engine.dir")
local TextUtils = require("core.text.engine.utils")
local NativePath = require("core.fs.engine.native_path")
local MetadataCommandStats = require("diagnostics.adapters.metadata_command_stats")
local WriteLockPath = require("core.fs.adapters.write_lock_path")

local LOG = "core.fs.adapters.file_system"

local TEMP_INSTANCE_TAG = tostring({}):gsub("[^%w]", "")
local _temp_sequence = 0

local STAGING_LOCK_SUFFIX = ".ergoptiplus-stage-lock"
local STAGING_PAYLOAD_NAME = "payload"
local ENOENT_ERROR_CODE = 2
-- How a read names a folder of its path that does not exist.
local MISSING_PREFIX = "missing path prefix: "
local MAX_SYMLINK_HOPS = 32
local MAX_STAGING_RESERVATION_ATTEMPTS = 64
local COPY_BIN = "/bin/cp"
local LS_BIN = "/bin/ls"

-- Native advisory locks may permit same-process re-entry depending on the
-- primitive Hammerspoon exposes. This registry is therefore authoritative for
-- in-process ownership regardless of kernel re-entry semantics. The handle is
-- retained until explicit release; the stable empty lock file remains in the
-- per-user lock directory.
local _held_write_locks = {}
-- A staging owner whose exact release did not commit remains authoritative
-- across later writes. No successor may reserve another sidecar until this
-- debt settles, which bounds transient cleanup failures to one owned artifact.
local _staging_cleanup_debt = nil
local _conditional_remove_debt = nil
local _publication_receipt_owners = setmetatable({}, { __mode = "k" })
local acquire_cooperative_write_lock
local release_cooperative_write_lock




-- ========================================
-- ========================================
-- ======= 1/ Adapter Methods =============
-- ========================================
-- ========================================

--- Reads the entire contents of a file as a string.
--- @param path string Absolute path to the file.
--- @return string|nil File contents, or nil on any error.
-- Defined after the lstat helpers so both the legacy read() contract and the
-- classified API use the same fail-closed implementation.

--- Returns the parent directory of a slash-separated path.
--- @param path string Filesystem path.
--- @return string|nil parent Parent directory, when present.
local function parent_dir(path)
	return path:match("^(.+)/[^/]+$")
end

--- Lexically removes `.` and `..` segments without requiring the path to exist.
--- This is required for a dangling symlink whose relative target cannot be
--- canonicalized by hs.fs.pathToAbsolute().
--- @param path string Slash-separated path.
--- @return string normalized_path
local function normalize_path(path)
	local drive = path:match("^(%a:)/")
	local absolute = path:sub(1, 1) == "/" or drive ~= nil
	local prefix = drive and (drive .. "/") or (absolute and "/" or "")
	local body = drive and path:sub(4) or (path:sub(1, 1) == "/" and path:sub(2) or path)
	local parts = {}
	for part in body:gmatch("[^/]+") do
		if part == ".." then
			if #parts > 0 and parts[#parts] ~= ".." then
				table.remove(parts)
			elseif not absolute then
				parts[#parts + 1] = part
			end
		elseif part ~= "." and part ~= "" then
			parts[#parts + 1] = part
		end
	end
	local joined = table.concat(parts, "/")
	if joined == "" then return prefix ~= "" and prefix or "." end
	return prefix .. joined
end

--- Derives the one lexical identity used for both the native lock pathname and
--- the authoritative same-process registry. Destination operations retain their
--- resolved spelling; only ownership collapses equivalent `.`/`..` spellings.
--- The pathname sits in the per-user lock directory (adapters/write_lock_path),
--- so every cooperating writer derives the same inode.
--- @param resolved_path string Symlink-resolved destination spelling.
--- @return string|nil lock_path Canonical cooperative lock pathname.
--- @return string|nil error_message Why no lock pathname can be derived.
local function cooperative_write_lock_path(resolved_path)
	return WriteLockPath.for_canonical(normalize_path(resolved_path), os.getenv("HOME"))
end

--- Runs one fixed local metadata command and preserves the complete native
--- completion contract. These commands operate only on the private staging
--- inode while write_atomic() owns the adjacent cooperative lock.
--- @param command string Fully quoted POSIX command.
--- @param operation string Diagnostic operation name.
--- @return string|nil stdout
--- @return string|nil error_message
local function run_metadata_command(command, operation)
	if not hs or type(hs.execute) ~= "function" then
		return nil, "hs.execute is unavailable for " .. operation
	end
	local started = MetadataCommandStats.clock()
	local call_ok, output, status, exit_type, rc = pcall(hs.execute, command, false)
	MetadataCommandStats.record(started)
	if not call_ok then return nil, tostring(output) end
	if status ~= true or exit_type ~= "exit" or rc ~= 0 then
		return nil, string.format(
			"%s failed (status=%s, type=%s, rc=%s)",
			operation,
			tostring(status),
			tostring(exit_type),
			tostring(rc)
		)
	end
	if type(output) ~= "string" then
		return nil, operation .. " returned non-string output"
	end
	return output
end

--- Builds the listing whose lines after the pathname-bearing first one are the
--- extended ACL entries. LC_ALL=C keeps the representation stable across locales.
--- @param path string Regular-file pathname.
--- @return string command
local function acl_inspection_command(path)
	return "LC_ALL=C " .. LS_BIN .. " -led " .. TextUtils.shell_quote(path)
end

--- Keeps the ACL entries of one `ls -led` listing, dropping its first line.
--- @param output string Listing of one file.
--- @return string fingerprint
local function acl_from_listing(output)
	local newline = output:find("\n", 1, true)
	if newline == nil then return "" end
	return output:sub(newline + 1)
end

--- Captures the extended ACL entries of one file in its own command.
--- @param path string Regular-file pathname.
--- @return string|nil fingerprint
--- @return string|nil error_message
local function read_acl_fingerprint(path)
	local output, command_err = run_metadata_command(acl_inspection_command(path), "ACL inspection")
	if output == nil then return nil, command_err end
	return acl_from_listing(output)
end

--- Captures every extended attribute as raw bytes through Hammerspoon's
--- canonical xattr API. Publication fails closed if that proof boundary is not
--- available; trusting cp's exit status alone would miss partial metadata loss.
--- @param path string Regular-file pathname.
--- @return table|nil snapshot
--- @return string|nil error_message
local function read_xattr_snapshot(path)
	local xattr = hs and hs.fs and hs.fs.xattr
	if type(xattr) ~= "table"
		or type(xattr.list) ~= "function"
		or type(xattr.get) ~= "function" then
		return nil, "hs.fs.xattr inspection is unavailable"
	end

	local list_ok, names = pcall(xattr.list, path)
	if not list_ok or type(names) ~= "table" then
		return nil, tostring(list_ok and names or names or "xattr list failed")
	end
	local ordered = {}
	local seen = {}
	for _, name in ipairs(names) do
		if type(name) ~= "string" or name == "" then
			return nil, "xattr list returned an invalid name"
		end
		if seen[name] then return nil, "xattr list returned a duplicate name" end
		seen[name] = true
		ordered[#ordered + 1] = name
	end
	table.sort(ordered)

	local values = {}
	for _, name in ipairs(ordered) do
		local get_ok, value = pcall(xattr.get, path, name)
		if not get_ok then return nil, tostring(value) end
		if value == nil then
			return nil, "xattr disappeared while capturing metadata"
		end
		if type(value) ~= "string" and value ~= true then
			return nil, "xattr returned an invalid value"
		end
		values[name] = value
	end
	return { values = values }
end

--- Captures security-relevant metadata for a regular file. Identity fields are
--- used only while rechecking the source; a staged replacement necessarily has
--- a different inode.
--- @param path string Regular-file pathname.
--- @param acl string|nil ACL fingerprint already listed by the caller's own
---   command; nil lists it here.
--- @return table|nil snapshot
--- @return string|nil error_message
local function capture_security_metadata(path, acl)
	if not hs or not hs.fs or type(hs.fs.attributes) ~= "function" then
		return nil, "hs.fs.attributes is unavailable"
	end
	local call_ok, attributes, attributes_err = pcall(hs.fs.attributes, path)
	if not call_ok then return nil, tostring(attributes) end
	if type(attributes) ~= "table" or attributes.mode ~= "file" then
		return nil, tostring(attributes_err or "metadata source is not a regular file")
	end

	if acl == nil then
		local acl_err
		acl, acl_err = read_acl_fingerprint(path)
		if acl == nil then return nil, acl_err end
	end
	local xattrs, xattr_err = read_xattr_snapshot(path)
	if xattrs == nil then return nil, xattr_err end
	return {
		dev = attributes.dev,
		ino = attributes.ino,
		permissions = attributes.permissions,
		uid = attributes.uid,
		gid = attributes.gid,
		acl = acl,
		xattrs = xattrs,
	}
end

--- Extended attributes owned by macOS itself. No process can copy or set them,
--- so a staged replacement can never carry the destination's value and they
--- are left out of the equality proof. com.apple.provenance (macOS 13+) is
--- stamped by the kernel on every file written by an app that carries a
--- provenance tag, such as one installed from a download or through Homebrew,
--- and its value names the writing app; com.apple.macl is the TCC access label.
local OS_OWNED_XATTRS = {
	["com.apple.provenance"] = true,
	["com.apple.macl"] = true,
}

--- Compares security metadata, optionally including source inode identity.
--- @param expected table Previously captured metadata.
--- @param actual table Newly captured metadata.
--- @param include_identity boolean Whether dev/ino must remain stable.
--- @return boolean equal
--- @return string|nil error_message
local function security_metadata_equal(expected, actual, include_identity)
	local fields = { "permissions", "uid", "gid", "acl" }
	if include_identity then
		fields[#fields + 1] = "dev"
		fields[#fields + 1] = "ino"
	end
	for _, field in ipairs(fields) do
		if expected[field] ~= nil and actual[field] ~= expected[field] then
			return false, "file metadata field changed: " .. field
		end
	end

	local expected_xattrs = expected.xattrs
	local actual_xattrs = actual.xattrs
	if type(expected_xattrs) ~= "table" or type(actual_xattrs) ~= "table" then
		return false, "extended-attribute metadata is unavailable"
	end
	for name, value in pairs(expected_xattrs.values) do
		if not OS_OWNED_XATTRS[name] and actual_xattrs.values[name] ~= value then
			return false, "extended attribute changed: " .. name
		end
	end
	for name in pairs(actual_xattrs.values) do
		if not OS_OWNED_XATTRS[name] and expected_xattrs.values[name] == nil then
			return false, "unexpected extended attribute appeared: " .. name
		end
	end
	return true
end

--- Seeds a private staging inode with the destination's complete macOS
--- metadata before its content is replaced. cp -p preserves mode, ownership,
--- flags, ACLs, and xattrs; explicit snapshots catch its documented best-effort
--- ownership behavior and any partial metadata copy before publication.
---
--- The source's ACL listing before the copy, the copy and the listing after it
--- run in ONE command: each command is a fork the main thread waits for, and the
--- Mac field log showed a preferences save spending 600 to 800 ms in four of
--- them (ledger L17). The in-process attribute and xattr reads still bracket
--- the command, so every "before" read precedes the copy and every "after" read
--- follows it. A NUL, which no listing can contain, separates the two listings.
--- @param source_path string Existing resolved destination.
--- @param staging_path string Absent private payload pathname.
--- @return table|nil expected_metadata
--- @return string|nil error_message
local function seed_staging_metadata(source_path, staging_path)
	local command = acl_inspection_command(source_path)
		.. " && printf '\\000' && " .. COPY_BIN .. " -p "
		.. TextUtils.shell_quote(source_path) .. " "
		.. TextUtils.shell_quote(staging_path)
		.. " && " .. acl_inspection_command(source_path)
	local before, before_err = capture_security_metadata(source_path, "")
	if before == nil then return nil, before_err end
	local output, copy_err = run_metadata_command(command, "metadata-preserving copy")
	if output == nil then return nil, copy_err end
	local separator = output:find("\0", 1, true)
	if separator == nil or output:find("\0", separator + 1, true) ~= nil then
		return nil, "metadata-preserving copy returned malformed ACL listings"
	end
	local expected = before
	expected.acl = acl_from_listing(output:sub(1, separator - 1))

	local current, current_err = capture_security_metadata(source_path, acl_from_listing(output:sub(separator + 1)))
	if current == nil then return nil, current_err end
	local unchanged, compare_err = security_metadata_equal(expected, current, true)
	if not unchanged then return nil, "metadata source changed during copy: " .. tostring(compare_err) end
	return expected
end

--- Resolves one symlink target, accepting relative values defensively even
--- though current Hammerspoon documents `target` as absolute.
--- @param link_path string Pathname containing the link.
--- @param target string Target returned by hs.fs.symlinkAttributes().
--- @return string absolute_target
local function resolve_link_target(link_path, target)
	if target:sub(1, 1) == "/" or target:match("^%a:/") then
		return normalize_path(target)
	end
	local parent = parent_dir(link_path) or "."
	return normalize_path(parent .. "/" .. target)
end

--- Reads lstat-style attributes without following the final symlink.
--- @param path string Filesystem path.
--- @return table|nil attributes
--- @return string|nil error_message
local function symlink_attributes(path)
	if not hs or not hs.fs or type(hs.fs.symlinkAttributes) ~= "function" then
		return nil, "hs.fs.symlinkAttributes is unavailable"
	end
	local call_ok, attributes, attributes_err = pcall(hs.fs.symlinkAttributes, path)
	if not call_ok then return nil, tostring(attributes) end
	return attributes, attributes_err
end

--- Proves that one pathname is absent without parsing localized lstat errors.
--- Hammerspoon's symlinkAttributes() exposes `nil, error` but no errno. A
--- successful parent listing that excludes the basename is therefore the only
--- portable absence proof. The iterator is exhausted even after a match so its
--- directory handle is not left open until garbage collection.
--- @param path string Pathname whose lstat returned nil.
--- @param known_parent string|nil Parent already established by a component walk.
--- @param known_basename string|nil Basename already established by a component walk.
--- @return boolean absent
--- @return string|nil error_message
local function parent_listing_proves_absence(path, known_parent, known_basename)
	if type(FsDir) ~= "table" or type(FsDir.try_entries) ~= "function" then
		return false, "infra.fs_dir.try_entries is unavailable"
	end
	local basename = known_basename or NativePath.basename(path)
	if type(basename) ~= "string" or basename == "" then
		return false, "pathname has no basename"
	end
	local parent = known_parent or parent_dir(path)
	if parent == nil then parent = path:sub(1, 1) == "/" and "/" or "." end
	if parent:match("^%a:$") then parent = parent .. "/" end

	-- A parent that is itself proven absent proves the child absent: listing a
	-- missing parent would only fail and log an ERROR for a folder that is simply
	-- not created yet (field report 2026-12-18: RemapRuntime/<version> before its
	-- first download). An existing but unlistable parent still fails below.
	if parent ~= path and parent ~= "/" and parent ~= "." and not parent:match("^%a:/$") then
		local parent_attributes = symlink_attributes(parent)
		if parent_attributes == nil and parent_listing_proves_absence(parent) then return true end
	end

	local entries, listed, list_err = FsDir.try_entries(parent)
	if listed ~= true or type(entries) ~= "table" then
		return false, "cannot list parent '" .. parent .. "': " .. tostring(list_err)
	end
	local found = false
	for _, entry in ipairs(entries) do
		if entry == basename then found = true end
	end
	if found then
		return false, "parent lists '" .. basename .. "' but lstat failed"
	end
	return true
end

--- Returns attributes, a proven-absent nil, or an error for an unknown path.
--- @param path string Pathname to inspect.
--- @param known_parent string|nil Parent already established by a component walk.
--- @param known_basename string|nil Basename already established by a component walk.
--- @return table|nil attributes
--- @return string|nil error_message
local function inspect_path(path, known_parent, known_basename)
	local attributes, attributes_err = symlink_attributes(path)
	if type(attributes) == "table" then
		if attributes_err ~= nil then
			return nil, "lstat returned attributes and an error for '" .. path .. "': " .. tostring(attributes_err)
		end
		return attributes
	end
	if attributes ~= nil then
		return nil, "lstat returned an unexpected value for '" .. path .. "'"
	end
	local absent, absence_err = parent_listing_proves_absence(path, known_parent, known_basename)
	if absent then return nil end
	local details = tostring(absence_err)
	if attributes_err ~= nil then details = details .. "; lstat: " .. tostring(attributes_err) end
	return nil, "cannot inspect '" .. path .. "': " .. details
end

--- Classifies one existing filesystem entry without treating an access failure
--- as absence. Intended for optional input roots before spawning a process.
--- @param path string Absolute pathname to inspect.
--- @return string status `present`, `absent`, or `error`.
--- @return table|string|nil detail Attributes on present, diagnostic on error.
function M.path_status(path)
	if type(path) ~= "string" or path == "" then
		return "error", "path must be a non-empty string"
	end
	local attributes, inspect_err = inspect_path(path)
	if inspect_err ~= nil then return "error", inspect_err end
	if attributes == nil then return "absent" end
	return "present", attributes
end

--- Classifies a directory input root, following a final symbolic link.
--- Only a proven missing entry is optional; an unreadable link target is not.
--- @param path string Absolute pathname to inspect.
--- @return string status `present`, `absent`, or `error`.
--- @return table|string|nil detail Directory attributes or failure diagnostic.
function M.directory_status(path)
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" then
		return "error", "directory root must be an absolute pathname"
	end
	local status, attributes = M.path_status(path)
	if status ~= "present" then return status, attributes end
	if attributes.mode == "link" then
		if not hs or not hs.fs or type(hs.fs.attributes) ~= "function" then
			return "error", "hs.fs.attributes is unavailable"
		end
		local ok, followed, follow_err = pcall(hs.fs.attributes, path)
		if not ok then return "error", tostring(followed) end
		if type(followed) ~= "table" or follow_err ~= nil then
			return "error", tostring(follow_err or "cannot inspect directory link target")
		end
		attributes = followed
	end
	if attributes.mode ~= "directory" then return "error", "input root is not a directory" end
	return "present", attributes
end

--- Mode of what a path leads to, a symbolic link followed, without opening it
--- (a FIFO or a device node would block an open).
--- @param path string Absolute pathname to inspect.
--- @return string status `present`, `absent` (nothing at the end of a dangling
---   link) or `error`.
--- @return string|nil detail The followed mode ("file", "directory", "named pipe",
---   "socket", "char device", "block device", ...) on present, a diagnostic otherwise.
function M.followed_mode(path)
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" then
		return "error", "path must be an absolute pathname"
	end
	if not hs or not hs.fs or type(hs.fs.attributes) ~= "function" then
		return "error", "hs.fs.attributes is unavailable"
	end
	local ok, followed, follow_err, errno = pcall(hs.fs.attributes, path)
	if not ok then return "error", tostring(followed) end
	if type(followed) == "table" then return "present", followed.mode end
	-- hs.fs.attributes includes the filename in its error text. Match only the
	-- terminal native reason, otherwise a filename containing that phrase can
	-- turn a permission error into a false proof of absence.
	local missing = "No such file or directory"
	if errno == 2 or (errno == nil and type(follow_err) == "string"
		and (follow_err == missing or follow_err:sub(-(#missing + 2)) == ": " .. missing)) then
		return "absent"
	end
	return "error", tostring(follow_err or "cannot inspect the link target")
end

--- Splits a slash-separated path into its root and ordered components.
--- Dot segments are deliberately preserved until preceding symlinks resolve.
--- @param path string Filesystem path.
--- @return string root Empty, `/`, or a Windows drive root used by tests.
--- @return table components Ordered path components.
local function split_path(path)
	local drive = path:match("^(%a:)/")
	local root = drive and (drive .. "/") or (path:sub(1, 1) == "/" and "/" or "")
	local body = drive and path:sub(4) or (root == "/" and path:sub(2) or path)
	local components = {}
	for component in body:gmatch("[^/]+") do components[#components + 1] = component end
	return root, components
end

--- Appends one component to a root or partial path.
--- @param prefix string Root or already-built prefix.
--- @param component string Next path component.
--- @return string path Combined path.
local function append_component(prefix, component)
	if prefix == "" then return component end
	if prefix:sub(-1) == "/" then return prefix .. component end
	return prefix .. "/" .. component
end

--- Resolves a destination through Unix symlinks in every path component,
--- including a final link whose target exists. Resolving only the final pathname is not
--- sufficient: Karabiner officially supports symlinking its configuration
--- directory, and pathToAbsolute returns nil while the final JSON is absent.
--- The returned chain is later revalidated before and after publication.
--- @param path string Requested destination.
--- @return string|nil real_path Resolved target or nil on an unsafe lookup.
--- @return table chain Symlink path/target observations.
--- @return string|nil error_message
local function resolve_write_path(path)
	-- POSIX resolves components from left to right: in `link/../file`, `..`
	-- applies to the link target, not to the directory containing the link.
	-- Keep the caller's initial component order and normalize only after a
	-- symlink substitution has made that ordering explicit.
	local current = path
	local chain = {}
	local visited_links = {}
	local hop_count = 0

	while true do
		local root, components = split_path(current)
		local prefix = root
		local replaced = false

		for index, component in ipairs(components) do
			local component_parent = prefix == "" and "." or prefix
			prefix = append_component(prefix, component)
			local attributes, attributes_err = inspect_path(prefix, component_parent, component)
			if attributes_err ~= nil then return nil, chain, attributes_err end
			if type(attributes) == "table" and attributes.mode == "link" then
				hop_count = hop_count + 1
				if hop_count > MAX_SYMLINK_HOPS then
					return nil, chain, "symlink chain exceeds " .. tostring(MAX_SYMLINK_HOPS) .. " hops"
				end
				if visited_links[prefix] then
					return nil, chain, "symlink cycle detected at " .. prefix
				end
				visited_links[prefix] = true
				if type(attributes.target) ~= "string" or attributes.target == "" then
					return nil, chain, "symlink target is unavailable for " .. prefix
				end

				local target = resolve_link_target(prefix, attributes.target)
				chain[#chain + 1] = {
					path = prefix,
					target = target,
					dev = attributes.dev,
					ino = attributes.ino,
				}
				for remainder = index + 1, #components do
					target = append_component(target, components[remainder])
				end
				current = normalize_path(target)
				replaced = true
				break
			end

			if attributes == nil then
				-- The parent was listed successfully and excluded this component.
				-- No descendant can exist yet, so keep the complete destination for
				-- strict parent creation instead of probing an unlistable missing child.
				return current, chain
			end
			if index < #components and attributes.mode ~= "directory" then
				return nil, chain, "non-directory path component: " .. prefix
			end
		end

		if not replaced then return current, chain end
	end
end

--- Confirms that every observed symlink still has the same identity and target.
--- @param requested_path string Original destination.
--- @param expected_path string Previously resolved target.
--- @param chain table Previously observed symlink chain.
--- @return boolean unchanged
--- @return string|nil error_message
local function revalidate_write_path(requested_path, expected_path, chain)
	for _, observed in ipairs(chain) do
		local attributes, attributes_err = inspect_path(observed.path)
		if attributes_err ~= nil then
			return false, "symlink revalidation failed: " .. tostring(attributes_err)
		end
		if type(attributes) ~= "table" or attributes.mode ~= "link" then
			return false, "symlink disappeared or changed type: " .. observed.path
		end
		if type(attributes.target) ~= "string"
			or resolve_link_target(observed.path, attributes.target) ~= observed.target then
			return false, "symlink target changed: " .. observed.path
		end
		if observed.dev ~= nil and observed.ino ~= nil
			and (attributes.dev ~= observed.dev or attributes.ino ~= observed.ino) then
			return false, "symlink identity changed: " .. observed.path
		end
	end

	local current_path, _, resolve_err = resolve_write_path(requested_path)
	if not current_path then return false, resolve_err end
	if normalize_path(current_path) ~= normalize_path(expected_path) then
		return false, "resolved target changed before publication"
	end
	return true
end

--- Resolves a pathname for reading while preserving the distinction between a
--- proven missing final entry and every unsafe lookup failure. A missing path
--- prefix and a dangling final symlink are errors: neither authorizes creation.
--- @param path string Requested pathname.
--- @return string|nil resolved_path
--- @return string status `present`, `absent`, or `error`.
--- @return string|nil detail
--- @return table chain Observed symlinks for post-read revalidation.
--- @return table|nil final_identity Final regular-file lstat observation.
local function classify_read_path(path)
	local current = path
	local chain = {}
	local visited_links = {}
	local hop_count = 0
	local final_link_requires_target = false

	while true do
		local root, components = split_path(current)
		if #components == 0 then return nil, "error", "pathname has no final component", chain end
		local prefix = root
		local replaced = false

		for index, component in ipairs(components) do
			local component_parent = prefix == "" and "." or prefix
			prefix = append_component(prefix, component)
			local attributes, attributes_err = inspect_path(prefix, component_parent, component)
			if attributes_err ~= nil then return nil, "error", attributes_err, chain end
			if attributes == nil then
				if index < #components then
					return nil, "error", MISSING_PREFIX .. prefix, chain
				end
				if final_link_requires_target then
					return nil, "error", "dangling final symlink resolves to: " .. prefix, chain
				end
				return normalize_path(prefix), "absent", nil, chain
			end

			if attributes.mode == "link" then
				hop_count = hop_count + 1
				if hop_count > MAX_SYMLINK_HOPS then
					return nil, "error", "symlink chain exceeds " .. tostring(MAX_SYMLINK_HOPS) .. " hops", chain
				end
				if visited_links[prefix] then
					return nil, "error", "symlink cycle detected at " .. prefix, chain
				end
				visited_links[prefix] = true
				if type(attributes.target) ~= "string" or attributes.target == "" then
					return nil, "error", "symlink target is unavailable for " .. prefix, chain
				end

				local target = resolve_link_target(prefix, attributes.target)
				chain[#chain + 1] = {
					path = prefix,
					target = target,
					dev = attributes.dev,
					ino = attributes.ino,
				}
				if index == #components then final_link_requires_target = true end
				for remainder = index + 1, #components do
					target = append_component(target, components[remainder])
				end
				current = normalize_path(target)
				replaced = true
				break
			end

			if index < #components and attributes.mode ~= "directory" then
				return nil, "error", "non-directory path component: " .. prefix, chain
			end
			if index == #components then
				if attributes.mode ~= "file" then
					return nil, "error", "pathname is not a regular file: " .. prefix, chain
				end
				return normalize_path(prefix), "present", nil, chain, {
					path = normalize_path(prefix),
					mode = attributes.mode,
					dev = attributes.dev,
					ino = attributes.ino,
					size = attributes.size,
					modification = attributes.modification,
					change = attributes.change,
				}
			end
		end

		if not replaced then return nil, "error", "pathname resolution did not terminate", chain end
	end
end

--- Revalidates the final regular-file identity after the stream is closed.
--- Every lstat attribute captured before open is compared when available.
--- The stream length is also checked against the pre-open size so a truncate
--- and restore between the two metadata probes cannot publish partial bytes.
--- @param expected table Final lstat observation captured before open.
--- @param content string Bytes read from the closed stream.
--- @return boolean unchanged
--- @return string|nil error_message
local function revalidate_read_identity(expected, content)
	if type(expected) ~= "table" or type(expected.path) ~= "string" then
		return false, "final file identity was not captured"
	end
	local current, inspect_err = inspect_path(expected.path)
	if inspect_err ~= nil then return false, inspect_err end
	if type(current) ~= "table" or current.mode ~= "file" then
		return false, "final regular file disappeared or changed type: " .. expected.path
	end
	if expected.dev ~= nil and expected.ino ~= nil
			and (current.dev ~= expected.dev or current.ino ~= expected.ino) then
		return false, "final regular file identity changed: " .. expected.path
	end
	for _, field in ipairs({ "size", "modification", "change" }) do
		if expected[field] ~= nil and current[field] ~= expected[field] then
			return false, "final regular file " .. field .. " changed: " .. expected.path
		end
	end
	if type(expected.size) == "number" and #content ~= expected.size then
		return false, string.format(
			"read byte length %d does not match captured size %d: %s",
			#content,
			expected.size,
			expected.path
		)
	end
	return true
end

--- Reads a regular file without turning lookup or stream failures into absence.
--- @param path string Absolute path to the file.
--- @param on_error function|nil Optional diagnostic owner receiving only a fixed failure category.
--- @param max_bytes integer|nil Maximum bytes admitted; reads at most one byte more to detect overflow.
--- @return string|nil content
--- @return string status `ok`, `absent`, `too_large` (bounded reads), or `error`.
--- @return string|nil detail
function M.read_with_status(path, on_error, max_bytes)
	if on_error ~= nil and type(on_error) ~= "function" then
		Logger.error(LOG, "read_with_status(): diagnostic owner must be a function.")
		return nil, "error", "diagnostic owner must be a function"
	end
	if max_bytes ~= nil and (type(max_bytes) ~= "number" or max_bytes % 1 ~= 0
		or max_bytes < 0 or max_bytes >= math.maxinteger) then
		return nil, "error", "max_bytes must be a non-negative integer"
	end
	local function report(category, message, ...)
		if on_error then
			-- UI owners control privacy and repeat suppression without duplicating I/O
			local reported = pcall(on_error, category)
			if not reported then Logger.error(LOG, "read_with_status(): diagnostic callback failed.") end
		else
			Logger.error(LOG, message, ...)
		end
	end
	if type(path) ~= "string" or path == "" then
		if on_error then report("validation") end
		return nil, "error", "path must be a non-empty string"
	end

	-- Preserve the caller's component order until every preceding symlink has
	-- resolved. POSIX applies `..` to the link target in `link/../file`; lexical
	-- normalization here would silently inspect a different pathname.
	local requested_path = path
	local resolved_path, classification, detail, chain, final_identity = classify_read_path(requested_path)
	if classification == "absent" then return nil, "absent", detail end
	if classification ~= "present" then
		report("inspect", "read_with_status(): cannot inspect '%s' safely — %s", path, tostring(detail))
		return nil, "error", detail
	end

	local open_ok, fh, open_err = pcall(io.open, resolved_path, "r")
	if not open_ok or not fh then
		detail = tostring((open_ok and open_err) or fh or "open failed")
		report("open", "read_with_status(): cannot open '%s' — %s", path, detail)
		return nil, "error", detail
	end
	local read_ok, content, read_err = pcall(fh.read, fh, max_bytes and (max_bytes + 1) or "*a")
	local close_ok, closed, close_err = pcall(fh.close, fh)
	if max_bytes ~= nil and read_ok and content == nil and read_err == nil then content = "" end
	if not read_ok or type(content) ~= "string" then
		detail = tostring((read_ok and read_err) or content or "read failed")
		report("read", "read_with_status(): read failed for '%s' — %s", path, detail)
		return nil, "error", detail
	end
	if not close_ok or closed ~= true then
		detail = tostring((close_ok and close_err) or closed or "close failed")
		report("close", "read_with_status(): close failed for '%s' — %s", path, detail)
		return nil, "error", detail
	end
	if max_bytes ~= nil and #content > max_bytes then return nil, "too_large" end

	local unchanged, revalidate_err = revalidate_write_path(requested_path, resolved_path, chain)
	if not unchanged then
		report("path_changed", "read_with_status(): pathname changed while reading '%s' — %s",
			path, tostring(revalidate_err))
		return nil, "error", revalidate_err
	end
	unchanged, revalidate_err = revalidate_read_identity(final_identity, content)
	if not unchanged then
		report("identity_changed", "read_with_status(): file identity changed while reading '%s' — %s",
			path, tostring(revalidate_err))
		return nil, "error", revalidate_err
	end
	return content, "ok"
end

--- Reads a file that another program may never have written: a missing folder
--- proves it absent, as a missing file does. read_with_status() keeps the two
--- apart for a caller that goes on to create the file, and logs the first as an
--- error. Every other failure is logged here.
--- @param path string Absolute path to the file.
--- @return string|nil content
--- @return string status `ok`, `absent`, or `error`.
--- @return string|nil detail
function M.read_optional(path)
	local failed_step = nil
	local content, status, detail = M.read_with_status(path, function(step) failed_step = step end)
	if status ~= "error" then return content, status, detail end
	if type(detail) == "string" and detail:find(MISSING_PREFIX, 1, true) == 1 then return nil, "absent" end
	Logger.error(LOG, "read_optional(): cannot read '%s' (%s) — %s", tostring(path), tostring(failed_step),
		tostring(detail))
	return nil, "error", detail
end

--- Reads at most max_bytes from a regular file without trusting an earlier stat.
--- @param path string Absolute path to the file.
--- @param max_bytes integer Maximum accepted byte length.
--- @return string|nil content
--- @return string status `ok`, `absent`, `too_large`, or `error`.
--- @return string|nil detail
function M.read_bounded(path, max_bytes)
	if max_bytes == nil then return nil, "error", "max_bytes is required" end
	return M.read_with_status(path, nil, max_bytes)
end

--- Reads the entire contents of a file as a string.
--- @param path string Absolute path to the file.
--- @return string|nil File contents, or nil on absence/error.
function M.read(path)
	local content, status, detail = M.read_with_status(path)
	if status == "absent" then
		Logger.debug(LOG, "read(): '%s' is absent.", tostring(path))
	elseif status == "error" then
		Logger.debug(LOG, "read(): '%s' failed — %s", tostring(path), tostring(detail))
	end
	return content
end

--- Creates every missing component of one already-resolved directory route.
--- Existing symlinks are rejected here: resolve_write_path() must have replaced
--- them with their observed targets before this helper receives the route.
--- @param dir string Symlink-resolved directory path.
--- @return boolean prepared
--- @return string|nil error_message
local function create_directory_chain(dir)
	if not hs or not hs.fs or type(hs.fs.mkdir) ~= "function" then
		return false, "hs.fs.mkdir is unavailable"
	end

	local root, components = split_path(dir)
	local prefix = root
	if #components == 0 then
		local attributes, inspect_err = inspect_path(dir)
		if inspect_err ~= nil then return false, inspect_err end
		if type(attributes) ~= "table" or attributes.mode ~= "directory" then
			return false, "parent route is not a directory: " .. tostring(dir)
		end
		return true
	end

	for _, component in ipairs(components) do
		local component_parent = prefix == "" and "." or prefix
		prefix = append_component(prefix, component)
		local attributes, inspect_err = inspect_path(prefix, component_parent, component)
		if inspect_err ~= nil then return false, inspect_err end
		if attributes == nil then
			local mkdir_ok, created, mkdir_err = pcall(hs.fs.mkdir, prefix)
			local mkdir_detail = tostring(mkdir_ok and (mkdir_err or created) or created)
			attributes, inspect_err = inspect_path(prefix, component_parent, component)
			if inspect_err ~= nil then return false, inspect_err end
			if (not mkdir_ok or created ~= true or mkdir_err ~= nil) and attributes == nil then
				return false, string.format(
					"cannot create parent directory '%s': %s",
					prefix,
					mkdir_detail
				)
			end
			if attributes == nil then
				return false, "mkdir reported success but the directory is absent: " .. prefix
			end
		end
		if attributes.mode ~= "directory" then
			return false, "parent route component is not a directory: " .. prefix
		end
	end

	return true
end

--- Prepares the parent of a destination before a classified read/create flow.
--- The requested route is resolved first, every observed symlink is revalidated
--- before and after directory creation, and permission or lookup ambiguity fails
--- closed. This method never shells out and always returns a literal boolean.
--- @param path string Absolute destination path.
--- @return boolean prepared
--- @return string|nil error_message
function M.prepare_parent_for_create(path)
	if type(path) ~= "string" or path == "" then
		return false, "path must be a non-empty string"
	end

	local call_ok, prepared, detail = pcall(function()
		local resolved_path, chain, resolve_err = resolve_write_path(path)
		if not resolved_path then return false, resolve_err or "path resolution failed" end

		local unchanged, revalidate_err = revalidate_write_path(path, resolved_path, chain)
		if not unchanged then return false, revalidate_err end

		local dir = parent_dir(resolved_path)
		if dir == nil then dir = resolved_path:sub(1, 1) == "/" and "/" or "." end
		local created, create_err = create_directory_chain(dir)
		if created ~= true then return false, create_err end

		unchanged, revalidate_err = revalidate_write_path(path, resolved_path, chain)
		if not unchanged then return false, revalidate_err end
		return true
	end)

	if not call_ok then
		detail = tostring(prepared)
		Logger.error(LOG, "prepare_parent_for_create(): unexpected error for '%s' — %s", path, detail)
		return false, detail
	end
	if prepared ~= true then
		detail = tostring(detail or "parent preparation failed")
		Logger.error(LOG, "prepare_parent_for_create(): refused '%s' — %s", path, detail)
		return false, detail
	end
	return true
end

--- Builds a staging candidate beside the destination for POSIX rename.
--- The tag and sequence reduce collisions, but do not prove uniqueness across
--- processes. reserve_staging_area() supplies that proof with an atomic mkdir.
--- @param real_path string Resolved destination.
--- @return string tmp_path Unique adjacent staging path.
local function next_staging_path(real_path)
	_temp_sequence = _temp_sequence + 1
	return string.format("%s.tmp.%s.%d", real_path, TEMP_INSTANCE_TAG, _temp_sequence)
end

--- Pins lstat identities once, at the owned mkdir/open boundary. Hammerspoon
--- exposes pathname attributes rather than fstat/openat. These checks fence
--- cooperative path mutations; they are not a compare-and-unlink syscall.
local function staging_identity(attributes, mode)
	if type(attributes) ~= "table" or attributes.mode ~= mode
		or type(attributes.dev) ~= "number" or type(attributes.ino) ~= "number"
		or attributes.dev % 1 ~= 0 or attributes.ino % 1 ~= 0 then return nil end
	return { mode = mode, dev = attributes.dev, ino = attributes.ino }
end

local function staging_identity_matches(path, identity)
	if type(identity) ~= "table" then return false end
	local attributes, err = symlink_attributes(path)
	return err == nil and type(attributes) == "table"
		and attributes.mode == identity.mode
		and attributes.dev == identity.dev and attributes.ino == identity.ino
end

local function staging_directory_matches(area)
	return type(area) == "table" and staging_identity_matches(area.lock_path, area.directory_identity)
end

--- Called only at a payload creation boundary, never to relearn a retry path.
local function capture_staging_payload(area)
	if not staging_directory_matches(area) then return false, "staging directory identity changed" end
	if area.payload_identity ~= nil then
		return staging_identity_matches(area.payload_path, area.payload_identity), "staging payload identity changed"
	end
	local attributes, err = symlink_attributes(area.payload_path)
	if err == nil then area.payload_identity = staging_identity(attributes, "file") end
	return area.payload_identity ~= nil, "staging payload identity is unavailable"
end

--- Atomically reserves a private adjacent staging pathname.
--- hs.fs.mkdir has create-only semantics on macOS: exactly one process can own
--- a candidate lock directory. The payload lives inside that newly-created
--- directory. Its initial native identity is retained before any payload work.
--- No later retry can adopt a replacement directory or payload inode.
--- The directory remains adjacent to the destination, keeping publication on
--- one filesystem.
--- @param real_path string Resolved destination.
--- @return table|nil area Owned { payload_path, lock_path } pair.
--- @return string|nil error_message
local function reserve_staging_area(real_path)
	if not hs or not hs.fs or type(hs.fs.mkdir) ~= "function" then
		return nil, "hs.fs.mkdir is unavailable; exclusive staging is unsupported"
	end

	local last_err = nil
	for _ = 1, MAX_STAGING_RESERVATION_ATTEMPTS do
		local lock_path = next_staging_path(real_path) .. STAGING_LOCK_SUFFIX
		local payload_path = lock_path .. "/" .. STAGING_PAYLOAD_NAME
		local call_ok, created, mkdir_err = pcall(hs.fs.mkdir, lock_path)
		if call_ok and created == true then
			local attributes, err = symlink_attributes(lock_path)
			return { payload_path = payload_path, lock_path = lock_path,
				directory_identity = err == nil and staging_identity(attributes, "directory") or nil }
		elseif not call_ok then
			last_err = tostring(created)
		else
			-- A unique next candidate is cheaper and safer than trying to classify
			-- whether this refusal was a collision, permission error, or transient
			-- filesystem failure.
			last_err = tostring(mkdir_err or created)
		end
	end

	return nil, string.format(
		"cannot reserve a private staging path after %d attempts: %s",
		MAX_STAGING_RESERVATION_ATTEMPTS,
		tostring(last_err)
	)
end

--- Removes a pathname or accepts authoritative absence after a concurrent delete.
--- @param path string Pathname to remove.
--- @return boolean removed_or_absent
--- @return string|nil error_message
local function remove_path_or_absent(path)
	local call_ok, removed, remove_err, remove_code = pcall(os.remove, path)
	if call_ok and removed == true then return true end
	if call_ok and remove_code == ENOENT_ERROR_CODE then return true end
	return false, string.format(
		"%s (errno=%s)",
		tostring(call_ok and remove_err or removed),
		tostring(remove_code)
	)
end

--- Releases one staging area owned through its exclusive lock directory.
--- An unpublished payload is removed before its lock. A published payload is
--- never touched: rename consumed our file, so that pathname may already belong
--- to another owner by the time cleanup runs.
--- @param area table Owned { payload_path, lock_path } pair.
--- @param payload_published boolean Whether rename already consumed the payload.
--- @return boolean released
--- @return string|nil error_message
local function release_staging_area(area, payload_published)
	if type(area) ~= "table" then return true end
	if not staging_directory_matches(area) then return false, "staging directory identity changed" end
	if payload_published ~= true and area.payload_removed ~= true then
		if area.payload_identity ~= nil then
			if not staging_identity_matches(area.payload_path, area.payload_identity) then
				return false, "staging payload identity changed"
			end
			-- Do not turn ENOENT after a successful identity probe into ownership
			-- proof: the original payload may have been renamed elsewhere.
			local call_ok, removed, remove_err = pcall(os.remove, area.payload_path)
			if not call_ok or removed ~= true then
				return false, tostring(call_ok and remove_err or removed)
			end
			area.payload_removed = true
		else
			if area.payload_claimed == true then return false, "staging payload identity is unavailable" end
			local attributes, err = inspect_path(area.payload_path)
			if attributes ~= nil or err ~= nil then return false, "unowned staging payload remains" end
		end
	end
	-- A callback inside unlink must not redirect the subsequent rmdir.
	if not staging_directory_matches(area) then return false, "staging directory identity changed" end
	if not hs or not hs.fs or type(hs.fs.rmdir) ~= "function" then
		return false, "hs.fs.rmdir is unavailable; staging lock retained at " .. tostring(area.lock_path)
	end
	local call_ok, removed, rmdir_err = pcall(hs.fs.rmdir, area.lock_path)
	if not call_ok or removed ~= true then
		return false, tostring(call_ok and rmdir_err or removed)
	end
	return true
end

--- Builds the exact cleanup owner transferred by a staging transaction.
--- @param operation string Public operation label.
--- @param requested_path string Caller-visible destination.
--- @param resolved_path string Symlink-resolved destination.
--- @param route_chain table Observed symlink route.
--- @param area table Owned staging area.
--- @param payload_published boolean Whether publication consumed the payload.
--- @return table owner
local function new_staging_cleanup_owner(
	operation,
	requested_path,
	resolved_path,
	route_chain,
	area,
	payload_published,
	on_error
)
	return {
		operation = operation,
		requested_path = requested_path,
		resolved_path = resolved_path,
		route_chain = route_chain,
		area = area,
		payload_published = payload_published == true,
		on_error = on_error,
	}
end

--- Retains one exact staging owner after its release could not commit.
--- @param owner table Cleanup owner.
--- @param context string Failure phase.
--- @param reason string|nil Concrete release refusal.
--- @return boolean false
--- @return string detail Stable fail-closed result.
local function retain_staging_cleanup_debt(owner, context, reason)
	if type(owner) ~= "table" or type(owner.area) ~= "table" then
		return false, "prior staging cleanup remains pending: invalid cleanup owner"
	end
	if _staging_cleanup_debt ~= nil and _staging_cleanup_debt ~= owner then
		return false, "prior staging cleanup remains pending: another cleanup owner is retained"
	end
	owner.context = tostring(context or "release failure")
	owner.reason = tostring(reason or "release refused")
	_staging_cleanup_debt = owner
	OperationReporter.new(owner.on_error, Logger, LOG)("cleanup", "warn",
		"%s(): retaining staging cleanup debt for '%s' after %s — %s.",
		tostring(owner.operation or "write"),
		tostring(owner.area.lock_path),
		owner.context,
		owner.reason
	)
	return false, "prior staging cleanup remains pending: " .. owner.reason
end

--- Releases one exact staging owner while its destination lock is held.
--- Route revalidation prevents a later symlink retarget from redirecting cleanup.
--- @param owner table Cleanup owner.
--- @param context string Release phase.
--- @return boolean released
--- @return string|nil detail
local function release_staging_owner(owner, context)
	local unchanged, revalidate_err = revalidate_write_path(
		owner.requested_path,
		owner.resolved_path,
		owner.route_chain
	)
	if not unchanged then
		return retain_staging_cleanup_debt(owner, context, revalidate_err)
	end
	local released, release_err = release_staging_area(
		owner.area,
		owner.payload_published == true
	)
	if not released then
		return retain_staging_cleanup_debt(owner, context, release_err)
	end
	owner.released = true
	if _staging_cleanup_debt == owner then _staging_cleanup_debt = nil end
	return true
end

--- Retries the exact retained cleanup owner before any successor write.
--- @return boolean settled
--- @return string|nil detail
local function settle_staging_cleanup_debt()
	local owner = _staging_cleanup_debt
	if owner == nil then return true end

	local write_lock, lock_err = acquire_cooperative_write_lock(owner.resolved_path)
	if not write_lock then
		local detail = "prior staging cleanup remains pending: "
			.. tostring(lock_err or "cooperative write lock refused")
		OperationReporter.new(owner.on_error, Logger, LOG)("cleanup", "error", "%s(): %s.", tostring(owner.operation or "write"), detail)
		return false, detail
	end

	local released, release_err = release_staging_owner(owner, "retry")
	local lock_released, lock_release_err = release_cooperative_write_lock(write_lock)
	if not lock_released then
		local prefix = _staging_cleanup_debt == owner
			and "prior staging cleanup remains pending: "
			or "prior staging cleanup settled but its cooperative lock release failed: "
		local detail = prefix .. tostring(lock_release_err or "cooperative write lock release failed")
		OperationReporter.new(owner.on_error, Logger, LOG)("cleanup", "error", "%s(): %s.", tostring(owner.operation or "write"), detail)
		return false, detail
	end
	if not released then return false, release_err end
	if lock_release_err ~= nil then
		OperationReporter.new(owner.on_error, Logger, LOG)("cleanup", "warn",
			"%s(): prior staging cleanup lock release was partial — %s.",
			tostring(owner.operation or "write"),
			tostring(lock_release_err)
		)
	end
	Logger.info(
		LOG,
		"%s(): prior staging cleanup settled for '%s'.",
		tostring(owner.operation or "write"),
		tostring(owner.area.lock_path)
	)
	return true
end

--- Creates a regular file only when its final directory entry is proven absent.
--- Publication uses hard-link create semantics, so a concurrent winner can
--- never be overwritten between the absence probe and publication. The whole
--- compare/link transaction shares the adjacent advisory mutex used by
--- replacement writers, closing the cooperating create-vs-replace gap.
--- @param path string Absolute destination path.
--- @param content string UTF-8 content.
--- @return boolean created True only when this call published the file.
--- @return string status `created`, `exists`, or `error`.
--- @return string|nil detail
function M.create_if_absent(path, content)
	if type(path) ~= "string" or path == "" then
		return false, "error", "path must be a non-empty string"
	end
	content = type(content) == "string" and content or ""
	local debt_settled, debt_err = settle_staging_cleanup_debt()
	if not debt_settled then return false, "error", debt_err end
	-- Keep `.`/`..` components intact until classify_read_path() has resolved
	-- every preceding symlink, matching resolve_write_path() and kernel ordering.
	local requested_path = path
	local resolved_path = nil
	local route_chain = nil
	local staging_area = nil
	local write_lock = nil

	local function cleanup_staging()
		if staging_area == nil then return true end
		local owner = new_staging_cleanup_owner(
			"create_if_absent",
			requested_path,
			resolved_path,
			route_chain,
			staging_area,
			false
		)
		local released, release_err = release_staging_owner(owner, "transaction cleanup")
		staging_area = nil
		return released, release_err
	end

	local call_ok, created, status, result_detail
	call_ok, created, status, result_detail = pcall(function()
		local _, read_status, read_detail = M.read_with_status(requested_path)
		if read_status == "ok" then return false, "exists" end
		if read_status ~= "absent" then return false, "error", read_detail end

		local classification, classification_detail
		resolved_path, classification, classification_detail, route_chain = classify_read_path(requested_path)
		if classification ~= "absent" then
			if classification == "present" then return false, "exists" end
			return false, "error", classification_detail
		end

		local lock_err = nil
		write_lock, lock_err = acquire_cooperative_write_lock(resolved_path)
		if not write_lock then
			return false, "error", tostring(lock_err or "cooperative write lock failed")
		end

		local unchanged, revalidate_err = revalidate_write_path(requested_path, resolved_path, route_chain)
		if not unchanged then return false, "error", revalidate_err end

		-- The first absence proof happened before lock acquisition. Repeat it while
		-- owning the shared writer mutex so every cooperating mutation is ordered.
		local locked_path, locked_classification, locked_detail, locked_chain =
			classify_read_path(requested_path)
		if locked_classification ~= "absent" then
			if locked_classification == "present" then return false, "exists" end
			return false, "error", locked_detail
		end
		if locked_path ~= resolved_path then
			return false, "error", locked_detail or "destination changed while acquiring write lock"
		end
		unchanged, revalidate_err = revalidate_write_path(requested_path, locked_path, locked_chain)
		if not unchanged then return false, "error", revalidate_err end
		route_chain = locked_chain

		local reserve_err = nil
		staging_area, reserve_err = reserve_staging_area(resolved_path)
		if not staging_area then return false, "error", reserve_err end

		if not staging_directory_matches(staging_area) then return false, "error", "staging directory identity changed" end
		local open_ok, fh, open_err = pcall(io.open, staging_area.payload_path, "w")
		if not open_ok or not fh then
			return false, "error", tostring((open_ok and open_err) or fh or "open failed")
		end
		staging_area.payload_claimed = true
		local identity_ok, identity_err = capture_staging_payload(staging_area)
		if not identity_ok then pcall(fh.close, fh); return false, "error", identity_err end
		local write_ok, written, write_err = pcall(fh.write, fh, content)
		local close_ok, closed, close_err = pcall(fh.close, fh)
		if not write_ok or written == nil or written == false then
			return false, "error", tostring((write_ok and write_err) or written or "write failed")
		end
		if not close_ok or closed ~= true then
			return false, "error", tostring((close_ok and close_err) or closed or "close failed")
		end

		local current_path, current_classification, current_detail, current_chain =
			classify_read_path(requested_path)
		if current_classification ~= "absent" or current_path ~= resolved_path then
			if current_classification == "present" then return false, "exists" end
			return false, "error", current_detail or "destination changed before publication"
		end
		unchanged, revalidate_err = revalidate_write_path(requested_path, resolved_path, route_chain)
		if not unchanged then return false, "error", revalidate_err end
		-- Keep both observations explicit: a symlink introduced after the second
		-- classification must not inherit an earlier empty chain.
		unchanged, revalidate_err = revalidate_write_path(requested_path, current_path, current_chain)
		if not unchanged then return false, "error", revalidate_err end

		if not hs or not hs.fs or type(hs.fs.link) ~= "function" then
			return false, "error", "hs.fs.link is unavailable; create-only publication is unsupported"
		end
		if not staging_directory_matches(staging_area)
			or not staging_identity_matches(staging_area.payload_path, staging_area.payload_identity) then
			return false, "error", "staging identity changed before publication"
		end
		local link_ok, linked, link_err = pcall(
			hs.fs.link,
			staging_area.payload_path,
			resolved_path,
			false
		)
		if not link_ok or linked ~= true then
			local _, winner_status, winner_detail = M.read_with_status(requested_path)
			if winner_status == "ok" then return false, "exists" end
			return false, "error", winner_detail or tostring(link_ok and link_err or linked)
		end
		return true, "created"
	end)

	local cleanup_ok, cleanup_completed, cleanup_err = pcall(cleanup_staging)
	if not cleanup_ok then
		local unexpected_err = tostring(cleanup_completed)
		cleanup_completed = false
		if staging_area ~= nil then
			local owner = new_staging_cleanup_owner(
				"create_if_absent",
				requested_path,
				resolved_path,
				route_chain,
				staging_area,
				false
			)
			staging_area = nil
			local _, retained_err = retain_staging_cleanup_debt(
				owner,
				"unexpected cleanup error",
				unexpected_err
			)
			cleanup_err = retained_err
		else
			cleanup_err = unexpected_err
		end
		Logger.error(LOG, "create_if_absent(): unexpected staging cleanup error for '%s' — %s.",
			path, unexpected_err)
	end
	if cleanup_completed ~= true then
		result_detail = cleanup_err or "prior staging cleanup remains pending"
		if not call_ok then
			-- The raised error is the answer; the retained stage only completes it.
			created = tostring(created) .. "; " .. result_detail
		elseif created ~= true or status ~= "created" then
			created = false
			status = "error"
		end
	end
	local lock_released, lock_release_err = release_cooperative_write_lock(write_lock)
	write_lock = nil
	if not lock_released then
		Logger.error(LOG, "create_if_absent(): cooperative publication lock for '%s' was not released — %s",
			tostring(resolved_path or path), tostring(lock_release_err))
	elseif lock_release_err ~= nil then
		Logger.warn(LOG, "create_if_absent(): cooperative publication lock cleanup for '%s' was partial — %s",
			tostring(resolved_path or path), tostring(lock_release_err))
	end

	if not call_ok then
		Logger.error(LOG, "create_if_absent(): unexpected error on '%s' — %s", path, tostring(created))
		return false, "error", tostring(created)
	end
	if not lock_released then
		return false, "error", tostring(lock_release_err or "cooperative write lock release failed")
	end
	return created, status, result_detail
end

--- Acquires the stable native advisory mutex used by all cooperating writers.
--- The lock pathname is never removed: unlink/recreate would split contenders
--- across different inodes. The same-process registry remains authoritative
--- even if the current native primitive would re-grant an existing owner.
--- This serializes cooperating Ergopti writers only; it cannot constrain an
--- arbitrary editor that ignores advisory locks.
--- @param resolved_path string Symlink-resolved destination path.
--- @return table|nil owner Retained `{ path, handle }` lock owner.
--- @return string|nil error_message
acquire_cooperative_write_lock = function(resolved_path)
	if not hs or not hs.fs or type(hs.fs.lock) ~= "function"
		or type(hs.fs.unlock) ~= "function" then
		return nil, "hs.fs.lock/unlock are unavailable; cooperative publication is unsupported"
	end

	local lock_path, path_err = cooperative_write_lock_path(resolved_path)
	if lock_path == nil then return nil, path_err end
	if _held_write_locks[lock_path] ~= nil then
		return nil, "cooperative write lock is already held by this Hammerspoon process"
	end

	-- prepare_parent_for_create() resolves a symlinked home or Application
	-- Support before it creates the missing lock directory components.
	if M.directory_status(parent_dir(lock_path)) ~= "present" then
		local directory_ready, directory_err = M.prepare_parent_for_create(lock_path)
		if directory_ready ~= true then
			return nil, "cooperative write-lock directory unavailable: " .. tostring(directory_err)
		end
	end
	local before, inspect_err = inspect_path(lock_path)
	if inspect_err ~= nil then return nil, inspect_err end
	if before ~= nil and before.mode ~= "file" then
		return nil, "cooperative write lock pathname is not a regular file: " .. lock_path
	end

	-- a+ creates the stable empty inode when absent and never truncates an
	-- existing one. The preceding lstat rejects an existing symlink or directory.
	-- A non-cooperating process can still replace a pathname after this check;
	-- advisory serialization deliberately makes no guarantee about that actor.
	local open_ok, handle, open_err = pcall(io.open, lock_path, "a+")
	if not open_ok or handle == nil then
		return nil, tostring((open_ok and open_err) or handle or "lock open failed")
	end

	local function close_unowned_handle()
		if type(handle.close) == "function" then pcall(handle.close, handle) end
	end

	local call_ok, locked, lock_err = pcall(hs.fs.lock, handle, "w")
	if not call_ok or locked ~= true then
		close_unowned_handle()
		return nil, tostring((call_ok and lock_err) or locked or "write lock refused")
	end

	local owner = { path = lock_path, handle = handle }
	_held_write_locks[lock_path] = owner
	return owner
end

--- Releases one cooperative writer mutex exactly once.
--- Either a successful unlock or a successful close proves the kernel lock no
--- longer belongs to this process. If both fail, retain the owner and fail all
--- same-process re-entry closed instead of pretending the mutex was released.
--- @param owner table|nil Owner returned by acquire_cooperative_write_lock().
--- @return boolean released
--- @return string|nil error_message
release_cooperative_write_lock = function(owner)
	if owner == nil then return true end
	if type(owner) ~= "table" or type(owner.path) ~= "string" or owner.handle == nil then
		return false, "invalid cooperative write-lock owner"
	end
	if _held_write_locks[owner.path] ~= owner then
		return false, "cooperative write-lock ownership changed before release"
	end

	local unlock_ok, unlocked, unlock_err = pcall(hs.fs.unlock, owner.handle)
	local close_ok, closed, close_err = false, nil, nil
	if type(owner.handle.close) == "function" then
		close_ok, closed, close_err = pcall(owner.handle.close, owner.handle)
	end
	local unlocked_exactly = unlock_ok and unlocked == true
	local closed_exactly = close_ok and closed == true
	if unlocked_exactly or closed_exactly then
		_held_write_locks[owner.path] = nil
		if unlocked_exactly and closed_exactly then return true end
		return true, tostring(unlocked_exactly
			and (close_err or closed or "lock handle close failed")
			or (unlock_err or unlocked or "explicit unlock failed"))
	end

	return false, string.format(
		"unlock failed (%s); close failed (%s)",
		tostring(unlock_ok and (unlock_err or unlocked) or unlocked),
		tostring(close_ok and (close_err or closed) or closed)
	)
end

--- Classifies one final pathname without following a symbolic link.
--- Unlike read_with_status(), this returns inode identity needed by an owned
--- hard-link move and distinguishes proven absence from an unreadable path.
--- @param path string Filesystem path.
--- @return table|nil attributes lstat-style attributes for a present path.
--- @return string status `ok`, `absent`, or `error`.
--- @return string|nil detail Concrete classification failure.
function M.classify_no_follow(path)
	if type(path) ~= "string" or path == "" then
		return nil, "error", "path must be a non-empty string"
	end
	local attributes, inspect_err = inspect_path(path)
	if type(attributes) == "table" then return attributes, "ok" end
	if inspect_err ~= nil then return nil, "error", tostring(inspect_err) end
	return nil, "absent"
end

--- Allocates one process-unique temporary regular file through Lua's POSIX
--- os.tmpname() boundary. On macOS Lua creates the file while choosing the name,
--- so another user cannot pre-create a symlink in the selection/open gap.
--- Callers own the returned pathname and must remove it explicitly.
--- @return string|nil path Owned regular-file pathname.
--- @return string|nil detail Concrete allocation or classification failure.
--- @return table|nil identity Device and inode observed without following links.
function M.create_secure_temp_file()
	local call_ok, path = pcall(os.tmpname)
	if not call_ok or type(path) ~= "string" or path == "" then
		return nil, tostring(path or "os.tmpname returned no pathname")
	end
	local attributes, status, detail = M.classify_no_follow(path)
	if status ~= "ok" or type(attributes) ~= "table" or attributes.mode ~= "file" then
		return nil, tostring(detail or "os.tmpname did not create a regular file")
	end
	return path, nil, { dev = attributes.dev, ino = attributes.ino }
end

--- Acquires the stable adjacent writer locks for several paths in canonical
--- logical-lock order. Ordering prevents two cooperating multi-path writers
--- from deadlocking each other. The returned group is also returned on partial
--- acquisition when cleanup itself remains unsettled, so callers never lose the
--- only exact lock capability.
--- @param paths table Array of requested paths.
--- @return table|nil group Retained ordered lock capability.
--- @return boolean committed True only when every path is locked and revalidated.
--- @return string|nil detail Failure detail.
function M.acquire_write_locks(paths)
	if type(paths) ~= "table" or #paths == 0 then
		return nil, false, "paths must be a non-empty array"
	end

	local routes = {}
	local lock_seen = {}
	for index, requested_path in ipairs(paths) do
		if type(requested_path) ~= "string" or requested_path == "" then
			return nil, false, "path " .. tostring(index) .. " is invalid"
		end
		local resolved_path, chain, resolve_err = resolve_write_path(requested_path)
		if type(resolved_path) ~= "string" or resolved_path == "" then
			return nil, false, tostring(resolve_err or "path resolution failed")
		end
		local lock_path, lock_path_err = cooperative_write_lock_path(resolved_path)
		if lock_path == nil then return nil, false, tostring(lock_path_err) end
		if lock_seen[lock_path] then
			return nil, false,
				"multiple requested paths share cooperative write lock '" .. lock_path .. "'"
		end
		lock_seen[lock_path] = true
		routes[#routes + 1] = {
			requested = requested_path,
			resolved = resolved_path,
			chain = chain,
			lock_path = lock_path,
		}
	end
	table.sort(routes, function(left, right) return left.lock_path < right.lock_path end)

	local group = {
		routes = routes,
		locks = {},
		resolved_paths = {},
		committed = false,
		released = false,
	}
	local acquisition_ok, acquired, acquisition_detail = xpcall(function()
		for _, route in ipairs(routes) do
			group.resolved_paths[route.requested] = route.resolved
			local lock, lock_err = acquire_cooperative_write_lock(route.resolved)
			if not lock then
				return false, tostring(lock_err or "cooperative write lock failed")
			end
			group.locks[#group.locks + 1] = { route = route, owner = lock }
		end

		for _, route in ipairs(routes) do
			local unchanged, revalidate_err = revalidate_write_path(
				route.requested, route.resolved, route.chain)
			if not unchanged then
				return false, tostring(revalidate_err or "path changed while acquiring locks")
			end
		end
		return true
	end, debug.traceback)
	if not acquisition_ok or acquired ~= true then
		local released, release_err = M.release_write_locks(group)
		local detail = tostring(acquisition_ok and acquisition_detail or acquired)
		if released then return nil, false, detail end
		return group, false, detail .. "; cleanup retained: " .. tostring(release_err)
	end

	group.committed = true
	return group, true
end

--- Releases an ordered writer-lock group in reverse acquisition order.
--- Successfully released members are cleared individually; a retry therefore
--- targets only the exact unresolved lock owners.
--- @param group table|nil Group returned by acquire_write_locks().
--- @return boolean released True only when every retained lock settled.
--- @return string|nil detail First unresolved release detail.
function M.release_write_locks(group)
	if group == nil then return true end
	if type(group) ~= "table" or type(group.locks) ~= "table" then
		return false, "invalid cooperative write-lock group"
	end
	if group.released == true then return true end

	local first_error = nil
	for index = #group.locks, 1, -1 do
		local item = group.locks[index]
		if type(item) == "table" and item.owner ~= nil then
			local released, release_err = release_cooperative_write_lock(item.owner)
			if released then
				item.owner = nil
			elseif first_error == nil then
				first_error = tostring(release_err or "write-lock release refused")
			end
		end
	end

	for _, item in ipairs(group.locks) do
		if type(item) == "table" and item.owner ~= nil then
			return false, first_error or "write-lock release remains pending"
		end
	end
	group.committed = false
	group.released = true
	return true
end

--- Creates one hard link at an absent exact pathname.
--- The kernel link operation is create-only: an existing file, symlink, or
--- directory at destination is never interpreted as a container or replaced.
--- @param source string Existing regular-file pathname.
--- @param destination string Exact absent pathname to create.
--- @return boolean linked Literal native success.
--- @return string|nil detail Failure detail.
function M.hard_link_create_only(source, destination)
	if type(source) ~= "string" or source == ""
		or type(destination) ~= "string" or destination == "" then
		return false, "source and destination must be non-empty strings"
	end
	if not hs or not hs.fs or type(hs.fs.link) ~= "function" then
		return false, "hs.fs.link is unavailable"
	end
	local call_ok, linked, link_err = pcall(hs.fs.link, source, destination, false)
	if not call_ok then return false, tostring(linked) end
	if linked ~= true then return false, tostring(link_err or linked or "hard link refused") end
	return true
end

--- Removes one exact pathname and preserves the native literal-true contract.
--- @param path string Pathname to unlink.
--- @return boolean removed Literal native success.
--- @return string|nil detail Failure detail.
function M.remove_exact(path)
	if type(path) ~= "string" or path == "" then
		return false, "path must be a non-empty string"
	end
	local call_ok, removed, remove_err = pcall(os.remove, path)
	if not call_ok then return false, tostring(removed) end
	if removed ~= true then return false, tostring(remove_err or removed or "remove refused") end
	return true
end

--- Removes only an exact regular source under the replacement writer mutex.
--- Parent symlinks retain their observed route. A final symlink is refused:
--- absence compensation must not remove a newly introduced alias or its target.
--- A post-unlink release failure returns an exact physical inverse receipt;
--- retry only releases its retained lock and never unlinks a recreated file.
--- @param path string Caller-visible source pathname.
--- @param expected_source table Exact prior classified regular-file bytes.
--- @param on_error function|nil Per-operation fixed-category diagnostic owner.
--- @param admission function|nil Pure final logical admission; true only to unlink.
--- @return boolean removed Whether unlink and native release both committed.
--- @return string|nil detail
--- @return table|nil receipt Retained physical inverse and release owner.
--- @return function|nil retry_cleanup Exact release-only owner; never retries unlink.
function M.remove_if_unchanged(path, expected_source, on_error, admission)
	local report = OperationReporter.new(on_error, Logger, LOG)
	if type(path) ~= "string" or path == "" or type(expected_source) ~= "table"
		or expected_source.status ~= "ok" or type(expected_source.content) ~= "string" then
		return false, "conditional removal requires an exact regular source"
	end
	if admission ~= nil and type(admission) ~= "function" then return false, "removal admission must be a function" end
	local pending = _conditional_remove_debt
	if pending then
		if pending.path ~= path or pending.expected.content ~= expected_source.content then return false, "conditional removal owner changed" end
		local settled, detail = pending.retry()
		if not settled or pending.removed then return settled, detail, pending, pending.retry_cleanup end
	end
	local final, inspect_err = inspect_path(path)
	if inspect_err ~= nil or final == nil or final.mode ~= "file" then
		return false, "conditional removal requires a regular final entry"
	end
	local resolved, chain, resolve_err = resolve_write_path(path)
	if not resolved then return false, resolve_err end
	local lock, lock_err = acquire_cooperative_write_lock(resolved)
	if not lock then
		report("removal", "error", "Conditional removal lock refused: %s.", tostring(lock_err))
		return false, lock_err
	end
	local receipt = { path = path, expected = { status = "ok", content = expected_source.content }, removed = false }
	local settled, removed_by_owner = false, false
	local function exact_route_and_source()
		local unchanged, detail = revalidate_write_path(path, resolved, chain)
		if not unchanged then return false, detail end
		local entry, entry_err = inspect_path(path)
		if entry_err ~= nil or (entry ~= nil and entry.mode ~= "file") then return false, "conditional removal final entry changed" end
		local bytes, status, read_err = M.read_with_status(path, on_error)
		local same_route, route_detail = revalidate_write_path(path, resolved, chain)
		if not same_route then return false, route_detail end
		if receipt.removed then return status == "absent", "conditional removal source was recreated" end
		if status ~= "ok" and type(on_error) ~= "function" then
			return false, "source changed before removal: " .. tostring(read_err or status)
		end
		return status == "ok" and bytes == receipt.expected.content, "conditional removal source changed"
	end
	function receipt.matches_source() return exact_route_and_source() end
	function receipt.is_settled() return settled end
	local function retry_cleanup()
		if settled then return true, nil, removed_by_owner end
		local released, release_err = release_cooperative_write_lock(lock)
		if not released then
			report("cleanup", "error", "Conditional removal release remains pending: %s.", tostring(release_err))
			return false, release_err, removed_by_owner
		end
		settled = true
		if _conditional_remove_debt == receipt then _conditional_remove_debt = nil end
		if release_err ~= nil then report("cleanup", "warn", "Conditional removal release was partial: %s.", tostring(release_err)) end
		return true, release_err, removed_by_owner
	end
	receipt.retry_cleanup = retry_cleanup
	function receipt.retry()
		local exact, detail = exact_route_and_source()
		if not exact then return false, detail end
		if settled then return true end
		local released, release_err = retry_cleanup()
		if not released then return false, release_err end
		return true
	end
	local called, removed, detail = pcall(function()
		local exact, reason = exact_route_and_source()
		if not exact then return false, reason end
		if admission ~= nil then
			local accepted, allowed = pcall(admission)
			if not accepted or allowed ~= true then return false, "removal admission refused" end
		end
		local unlinked, unlink_err = M.remove_exact(resolved)
		if unlinked ~= true then return false, unlink_err end
		removed_by_owner, receipt.removed = true, true
		return exact_route_and_source()
	end)
	-- The exact native lock remains discoverable even when unlink already ran.
	local released, release_err = release_cooperative_write_lock(lock)
	if released then settled = true else _conditional_remove_debt = receipt end
	if not released or release_err ~= nil then
		report("cleanup", released and "warn" or "error", "Conditional removal release failed: %s.", tostring(release_err))
	end
	if not called or removed ~= true then
		report("removal", "error", "Conditional removal refused: %s.", tostring(called and detail or removed))
		return false, called and detail or tostring(removed), receipt, retry_cleanup
	end
	return released == true, release_err, receipt, retry_cleanup
end

--- Removes an exact source only while a pure final logical owner admits unlink.
--- Release-only cleanup of a retained native receipt never repeats admission or unlink.
--- @param path string Caller-visible source pathname.
--- @param expected_source table Exact classified regular-file bytes.
--- @param on_error function|nil Receives fixed diagnostic categories.
--- @param admission function Pure final logical admission, true only to unlink.
--- @return boolean removed
--- @return string|nil detail
--- @return table|nil receipt Existing retained physical inverse and release owner.
--- @return function|nil retry_cleanup Existing release-only owner.
function M.remove_if_unchanged_admitted(path, expected_source, on_error, admission)
	if type(expected_source) ~= "table" or getmetatable(expected_source) ~= nil or type(admission) ~= "function" then
		return false, "classified source and removal admission required"
	end
	local status, content = rawget(expected_source, "status"), rawget(expected_source, "content")
	if status ~= "ok" or type(content) ~= "string" then return false, "exact regular source required" end
	local captured = { status = status, content = content }
	return M.remove_if_unchanged(path, captured, on_error, admission)
end

--- Issues an opaque capability for one actual private native writer owner.
--- Ownership derives from this invocation's acquired mutex/rename, never from
--- finding equal bytes later. No native lock handle or mutable owner is exposed.
local function private_publication_receipt(path, resolved, chain, expected, candidate,
		published, lock, staging_owner, on_error, source_identity, unchanged, prior_identity, prior_verified)
	local source = published and { status = "ok", content = candidate }
		or { status = expected.status, content = expected.content }
	local owner = { path = path, resolved = resolved, chain = chain,
		expected = { status = expected.status, content = expected.content },
		candidate = candidate, source = source, published = published, unchanged = unchanged == true,
		lock = lock, staging = staging_owner, on_error = on_error,
		source_identity = source_identity, prior_identity = prior_identity, prior_verified = prior_verified == true }
	local methods = {}
	local receipt = setmetatable({}, {
		__index = methods,
		__newindex = function() error("native publication capabilities are immutable", 2) end,
		__metatable = false,
	})
	local report = OperationReporter.new(on_error, Logger, LOG)
	function methods.matches_source()
		if revalidate_write_path(path, resolved, chain) ~= true then return false end
		if source.status == "ok" and revalidate_read_identity(owner.source_identity, source.content) ~= true then return false end
		local content, status = M.read_with_status(path, on_error)
		return status == source.status and (status ~= "ok" or content == source.content)
			and (status ~= "ok" or revalidate_read_identity(owner.source_identity, source.content) == true)
			and revalidate_write_path(path, resolved, chain) == true
	end
	function methods.is_settled()
		return owner.lock == nil and (owner.staging == nil or owner.staging.released == true)
	end
	function methods.retry()
		if receipt.is_settled() then return true end
		if receipt.matches_source() ~= true then return false end
		if owner.lock == nil then
			local acquired, detail = acquire_cooperative_write_lock(resolved)
			if not acquired then
				report("cleanup", "error", "Private publication cleanup lock refused: %s.", tostring(detail))
				return false
			end
			owner.lock = acquired
		end
		if receipt.matches_source() ~= true then return false end
		local cleanup = true
		if owner.staging and owner.staging.released ~= true then
			cleanup = release_staging_owner(owner.staging, "private publication retry") == true
		end
		local released, detail = release_cooperative_write_lock(owner.lock)
		if released then owner.lock = nil end
		if not released or detail ~= nil then
			report("cleanup", released and "warn" or "error", "Private publication release refused: %s.", tostring(detail))
		end
		return cleanup and released and receipt.is_settled()
	end
	owner.matches_source = methods.matches_source
	_publication_receipt_owners[receipt] = owner
	return receipt
end

--- Verifies a capability against this exact native invocation and private owner.
--- Returned metadata are detached; caller mutation cannot alter the native owner.
--- @param receipt table Opaque native capability.
--- @param path string Exact requested publication path.
--- @param expected table Classified source supplied to that invocation.
--- @param candidate string Prepared candidate supplied to that invocation.
--- @param on_error function Exact per-operation diagnostic owner.
--- @return table|nil view Verified physical source and actual publication status.
function M.publication_receipt_view(receipt, path, expected, candidate, on_error)
	local owner = type(receipt) == "table" and _publication_receipt_owners[receipt]
	if not owner or type(on_error) ~= "function" or owner.on_error ~= on_error
		or owner.path ~= path or owner.candidate ~= candidate or type(expected) ~= "table"
		or owner.expected.status ~= expected.status
		or (expected.status == "ok" and owner.expected.content ~= expected.content) then return nil end
	local view = { published = owner.published,
		source = { status = owner.source.status, content = owner.source.content } }
	if owner.unchanged == true then view.unchanged = true end
	return view
end

--- Continues an original receipt only through this issuer's exact rename inverse.
--- Equal bytes or a newly inspected inode can never substitute for the native chain.
--- @param previous table Original private publication capability.
--- @param forward table Genuine successor whose locked preimage was previous's inode.
--- @param inverse table Genuine inverse whose locked preimage was forward's inode.
--- @return boolean linked Actual issuer lineage and current inverse remain verified.
function M.publication_receipt_chain_restore(previous, forward, inverse)
	local first = type(previous) == "table" and _publication_receipt_owners[previous]
	local next_owner = type(forward) == "table" and _publication_receipt_owners[forward]
	local restored = type(inverse) == "table" and _publication_receipt_owners[inverse]
	if not first or not next_owner or not restored or first == next_owner
		or first == restored or next_owner == restored or restored.chain_consumed
		or first.chaining or next_owner.chaining or restored.chaining then return false end
	local function identity(left, right)
		return type(left) == "table" and type(right) == "table"
			and left.path == right.path and left.dev == right.dev and left.ino == right.ino
	end
	local function settled(owner)
		return owner.lock == nil and (owner.staging == nil or owner.staging.released == true)
	end
	local function verified()
		return first.path == next_owner.path and first.path == restored.path
			and first.resolved == next_owner.resolved and first.resolved == restored.resolved
			and first.source.status == "ok" and next_owner.source.status == "ok"
			and restored.source.status == "ok"
			and next_owner.expected.status == "ok" and restored.expected.status == "ok"
			and next_owner.expected.content == first.source.content
			and restored.expected.content == next_owner.source.content
			and restored.source.content == first.source.content
			and (next_owner.published == true or next_owner.unchanged == true)
			and (restored.published == true or restored.unchanged == true)
			and next_owner.prior_verified == true and restored.prior_verified == true
			and identity(next_owner.prior_identity, first.source_identity)
			and identity(restored.prior_identity, next_owner.source_identity)
			and settled(first) and settled(next_owner) and settled(restored)
	end
	if not verified() then return false end
	first.chaining, next_owner.chaining, restored.chaining = true, true, true
	local old_identity = first.source_identity
	local called, linked = pcall(function()
		if restored.matches_source() ~= true or not verified() then return false end
		-- This identity was minted by the actual inverse writer under its lock.
		-- No post-mutation lstat/caller metadata is used to renew the old owner.
		first.source_identity = restored.source_identity
		if first.matches_source() ~= true or restored.matches_source() ~= true
			or not settled(first) or not settled(next_owner) or not settled(restored) then return false end
		return true
	end)
	if not called or linked ~= true then first.source_identity = old_identity end
	if called and linked == true then restored.chain_consumed = true end
	first.chaining, next_owner.chaining, restored.chaining = nil, nil, nil
	return called and linked == true
end

--- Writes content to a file atomically (temp file + rename), overwriting any
--- existing content. Creates parent directories when they do not exist.
--- A crash or process kill mid-write can never leave a torn/truncated file at
--- `path` — a reader (e.g. Karabiner-Elements' own FSEvents watcher on
--- karabiner.json) either sees the old complete content or the new complete
--- content, never a partial write (filesystem-adapter-nonatomic-write).
--- Pre-existing symlink components are resolved before staging, so an ordinary
--- write through an observed link lands on its resolved target instead of
--- replacing that link with a plain file. The observed chain is revalidated
--- around publication; this is not a claim of compare-and-swap semantics for
--- a final pathname that was absent during resolution. Replacement writers in
--- Ergopti processes are serialized by one stable adjacent advisory fcntl lock;
--- external writers that ignore that lock remain outside the guarantee.
--- @param path    string Absolute path to the file.
--- @param content string UTF-8 content to write.
--- @return boolean true on success, false on any error.
--- @return string|nil error_message Concrete failure reason when available.
local function write_atomic(path, content, expected_source, on_error, admission, carry_metadata)
	local report = OperationReporter.new(on_error, Logger, LOG)
	if admission ~= nil and type(admission) ~= "function" then
		return false, "publication admission must be a function"
	end
	local function admitted()
		if admission == nil then return true end
		local called, allowed = pcall(admission)
		return called and allowed == true
	end
	if type(path) ~= "string" or path == "" then
		report("publication", "error", "write(): path must be a non-empty string.")
		return false, "path must be a non-empty string"
	end
	content = type(content) == "string" and content or ""
	local debt_settled, debt_err = settle_staging_cleanup_debt()
	if not debt_settled then return false, debt_err end

	local staging_area = nil
	local resolved_path = nil
	local symlink_chain = nil
	local payload_published = false
	local write_lock = nil
	local expected_metadata = nil
	local source_identity, prior_identity, prior_verified = nil, nil, false
	local unchanged_acknowledged = false
	local private = type(on_error) == "function" and type(expected_source) == "table"
	local function capture_identity(attributes, source_path)
		if type(attributes) ~= "table" or attributes.mode ~= "file"
			or type(attributes.dev) ~= "number" or type(attributes.ino) ~= "number"
			or attributes.dev % 1 ~= 0 or attributes.ino % 1 ~= 0 then return nil end
		return { path = source_path, dev = attributes.dev, ino = attributes.ino }
	end
	local owned_staging_cleanup = nil

	local function preserve_staging_area(context, reason)
		if not staging_area then return false end
		local owner = new_staging_cleanup_owner(
			"write",
			path,
			resolved_path,
			symlink_chain,
			staging_area,
			payload_published,
			on_error
		)
		owned_staging_cleanup = owner
		staging_area = nil
		return retain_staging_cleanup_debt(owner, context, reason)
	end

	local function cleanup_staging_if_safe(context)
		if not staging_area then return true end
		local owner = new_staging_cleanup_owner(
			"write",
			path,
			resolved_path,
			symlink_chain,
			staging_area,
			payload_published,
			on_error
		)
		owned_staging_cleanup = owner
		local released, release_err = release_staging_owner(owner, context)
		staging_area = nil
		return released, release_err
	end

	local function fail_after_cleanup(context, reason)
		local cleaned, cleanup_err = cleanup_staging_if_safe(context)
		if cleaned then return false, reason end
		return false, tostring(reason) .. "; "
			.. tostring(cleanup_err or "prior staging cleanup remains pending")
	end

	local ok, result, result_err = pcall(function()
		-- Resolve every existing component before creating any missing parent.
		-- A dangling final link has no safe target in Hammerspoon and fails closed.
		local resolve_err = nil
		resolved_path, symlink_chain, resolve_err = resolve_write_path(path)
		if not resolved_path then
			report("publication", "error", "write(): cannot resolve '%s' safely — %s", path, tostring(resolve_err))
			return false, tostring(resolve_err or "path resolution failed")
		end

		local dir = parent_dir(resolved_path)
		if dir then
			local parent_ready, parent_err = create_directory_chain(dir)
			if parent_ready ~= true then
				local reason = string.format(
					"cannot prepare parent directory '%s': %s",
					dir,
					tostring(parent_err or "directory creation failed")
				)
				report("publication", "error", "write(): %s.", reason)
				return false, reason
			end
		end

		write_lock, resolve_err = acquire_cooperative_write_lock(resolved_path)
		if not write_lock then
			report("publication", "error",
				"write(): cannot acquire cooperative publication lock for '%s' — %s",
				resolved_path,
				tostring(resolve_err)
			)
			return false, tostring(resolve_err or "cooperative write lock failed")
		end
		local route_unchanged, route_err = revalidate_write_path(path, resolved_path, symlink_chain)
		if not route_unchanged then
			report("publication", "error", "write(): destination changed while acquiring its lock — %s",
				tostring(route_err))
			return false, tostring(route_err or "destination changed while acquiring write lock")
		end
		local destination_attributes, inspect_err = inspect_path(resolved_path)
		if inspect_err ~= nil then
			report("publication", "error", "write(): cannot inspect destination metadata — %s.", tostring(inspect_err))
			return false, inspect_err
		end
		if destination_attributes ~= nil and destination_attributes.mode ~= "file" then
			local reason = "destination is not a regular file"
			report("publication", "error", "write(): cannot preserve metadata for '%s' — %s.", resolved_path, reason)
			return false, reason
		end
		if private and destination_attributes ~= nil then
			source_identity = capture_identity(destination_attributes, resolved_path)
			prior_identity = source_identity -- Original locked preimage, never reacquired after mutation.
			if source_identity == nil then
				report("publication", "error", "write(): private source identity is unavailable.")
				return false, "private source identity is unavailable"
			end
		end

		-- A no-op still acquires the same native owner and revalidates its route
		-- and exact source. It must not bypass a sibling writer's lock or allocate
		-- a staging payload merely to replace an already identical inode.
		if type(expected_source) == "table" and expected_source.status == "ok"
			and expected_source.content == content then
			local current, status, detail = M.read_with_status(path, on_error)
			if status ~= "ok" or current ~= content then
				local reason = "source changed before unchanged acknowledgement: " .. tostring(detail or status)
				report("publication", "error", "write(): %s.", reason)
				return false, reason
			end
			local same_route, route_detail = revalidate_write_path(path, resolved_path, symlink_chain)
			if not same_route then
				report("publication", "error", "write(): no-op destination changed under its lock — %s.", tostring(route_detail))
				return false, route_detail
			end
			if not admitted() then
				report("publication", "error", "write(): publication admission refused.")
				return false, "publication admission refused"
			end
			if private and prior_identity ~= nil then
				if revalidate_read_identity(prior_identity, expected_source.content) ~= true then
					return false, "private unchanged preimage identity changed"
				end
				prior_verified = true
			end
			unchanged_acknowledged = private
			return true
		end

		staging_area, resolve_err = reserve_staging_area(resolved_path)
		if not staging_area then
			report("publication", "error",
				"write(): cannot reserve private staging for '%s' — %s",
				resolved_path,
				tostring(resolve_err)
			)
			return false, tostring(resolve_err or "staging reservation failed")
		end

		-- Stage beside the resolved target so publication stays on one filesystem.
		local tmp_path = staging_area.payload_path
		if not staging_directory_matches(staging_area) then
			return fail_after_cleanup("staging identity failure", "staging directory identity changed")
		end
		if destination_attributes ~= nil and carry_metadata ~= false then
			expected_metadata, resolve_err = seed_staging_metadata(resolved_path, tmp_path)
			-- The copy may leave a partial regular file even when metadata checks fail.
			local seeded = symlink_attributes(tmp_path)
			if seeded ~= nil then
				staging_area.payload_claimed = true
				local seeded_identity_ok, seeded_identity_err = capture_staging_payload(staging_area)
				if not seeded_identity_ok then
					return fail_after_cleanup("staging identity failure", seeded_identity_err)
				end
			end
			if expected_metadata == nil then
				local reason = tostring(resolve_err or "metadata-preserving copy failed")
				report("publication", "error",
					"write(): cannot seed private staging metadata for '%s' — %s.",
					resolved_path,
					reason
				)
				return fail_after_cleanup("metadata seed failure", reason)
			end
		end
		if not staging_directory_matches(staging_area)
			or (staging_area.payload_identity ~= nil
				and not staging_identity_matches(tmp_path, staging_area.payload_identity)) then
			return fail_after_cleanup("staging identity failure", "staging identity changed before open")
		end
		local fh, err  = io.open(tmp_path, "w")
		if not fh then
			local reason = tostring(err or "open failed")
			report("publication", "error", "write(): cannot open '%s' for writing — %s", tmp_path, reason)
			return fail_after_cleanup("open failure", reason)
		end
		staging_area.payload_claimed = true
		local identity_ok, identity_err = capture_staging_payload(staging_area)
		if not identity_ok then
			pcall(function() return fh:close() end)
			return fail_after_cleanup("staging identity failure", identity_err)
		end
		local write_ok, write_result, write_err = pcall(function() return fh:write(content) end)
		local close_ok, close_result, close_err = pcall(function() return fh:close() end)
		if not write_ok or write_result == nil or write_result == false then
			local reason = tostring((write_ok and write_err) or write_result or "write failed")
			report("publication", "error",
				"write(): write failed for '%s' — %s",
				tmp_path,
				reason
			)
			return fail_after_cleanup("write failure", reason)
		end
		if not close_ok or close_result == nil or close_result == false then
			local reason = tostring((close_ok and close_err) or close_result or "close failed")
			report("publication", "error",
				"write(): close failed for '%s' — %s",
				tmp_path,
				reason
			)
			return fail_after_cleanup("close failure", reason)
		end
		if expected_metadata ~= nil then
			local staged_metadata, metadata_err = capture_security_metadata(tmp_path)
			if staged_metadata == nil then
				local reason = tostring(metadata_err or "staged metadata inspection failed")
				report("publication", "error", "write(): cannot verify private staging metadata — %s.", reason)
				return fail_after_cleanup("metadata verification failure", reason)
			end
			local metadata_matches, compare_err = security_metadata_equal(
				expected_metadata,
				staged_metadata,
				false
			)
			if not metadata_matches then
				local reason = tostring(compare_err or "staged metadata changed")
				report("publication", "error", "write(): private staging metadata is incomplete — %s.", reason)
				return fail_after_cleanup("metadata verification failure", reason)
			end
		end

		local unchanged, revalidate_err = revalidate_write_path(path, resolved_path, symlink_chain)
		if not unchanged then
			report("publication", "error", "write(): destination changed before publication — %s", tostring(revalidate_err))
			local reason = tostring(revalidate_err or "destination changed before publication")
			local _, cleanup_err = preserve_staging_area(
				"pre-publication revalidation failure",
				revalidate_err
			)
			return false, reason .. "; "
				.. tostring(cleanup_err or "prior staging cleanup remains pending")
		end

		if type(expected_source) == "table" then
			local current, current_status, current_detail = M.read_with_status(path, on_error)
			-- Two failed reads are equal states but prove nothing: replacing the file
			-- then would lose bytes nobody has seen.
			local source_unchanged = current_status == expected_source.status
				and (current_status == "absent" or current_status == "ok" and current == expected_source.content)
			if not source_unchanged then
				local reason = tostring(current_detail or current_status or "source changed before publication")
				report("publication", "error",
					"write(): source changed before publication — %s",
					reason
				)
				return fail_after_cleanup("source precondition failure", reason)
			end
		end

		if not staging_directory_matches(staging_area)
			or not staging_identity_matches(tmp_path, staging_area.payload_identity) then
			return fail_after_cleanup("staging identity failure", "staging identity changed before publication")
		end
		local staged_identity
		if private then staged_identity = capture_identity(staging_area.payload_identity, resolved_path) end
		if not admitted() then
			report("publication", "error", "write(): publication admission refused.")
			return fail_after_cleanup("publication admission refusal", "publication admission refused")
		end
		if private and prior_identity ~= nil then
			if expected_source.status ~= "ok"
				or revalidate_read_identity(prior_identity, expected_source.content) ~= true then
				return fail_after_cleanup("private preimage identity failure", "private preimage identity changed")
			end
			prior_verified = true
		end
		local rename_ok, rename_err = os.rename(tmp_path, resolved_path)
		if not rename_ok then
			local reason = tostring(rename_err or "rename failed")
			report("publication", "error",
				"write(): rename '%s' -> '%s' failed — %s",
				tmp_path,
				resolved_path,
				reason
			)
			return fail_after_cleanup("rename failure", reason)
		end
		payload_published = true
		if private then source_identity = staged_identity end
		unchanged, revalidate_err = revalidate_write_path(path, resolved_path, symlink_chain)
		if not unchanged then
			report("publication", "error",
				"write(): content reached prior resolved target '%s' after symlink retarget — %s",
				resolved_path,
				tostring(revalidate_err)
			)
			local reason = tostring(revalidate_err or "destination changed after publication")
			local _, cleanup_err = preserve_staging_area(
				"post-publication revalidation failure",
				revalidate_err
			)
			return false, reason .. "; "
				.. tostring(cleanup_err or "prior staging cleanup remains pending")
		end
		local cleanup_completed, cleanup_err = cleanup_staging_if_safe("successful publication")
		if private and revalidate_read_identity(source_identity, content) ~= true then
			report("publication", "error", "write(): private published file identity changed.")
			return false, "private published file identity changed"
		end
		if not cleanup_completed then return true, cleanup_err end
		return true
	end)
	if not ok and staging_area then
		local cleanup_ok, cleanup_completed, cleanup_err = pcall(
			cleanup_staging_if_safe,
			"unexpected error"
		)
		if not cleanup_ok then
			local unexpected_err = tostring(cleanup_completed)
			if staging_area ~= nil then
				local owner = new_staging_cleanup_owner(
					"write",
					path,
					resolved_path,
					symlink_chain,
					staging_area,
					payload_published,
					on_error
				)
				owned_staging_cleanup = owner
				local _, retained_err = retain_staging_cleanup_debt(
					owner,
					"unexpected cleanup error",
					unexpected_err
				)
				staging_area = nil
				cleanup_err = retained_err
			else
				cleanup_err = unexpected_err
			end
			cleanup_completed = false
			report("publication", "error", "write(): unexpected cleanup error for '%s' — %s.", path, unexpected_err)
		end
		if cleanup_completed ~= true then
			result = tostring(result) .. "; "
				.. tostring(cleanup_err or "prior staging cleanup remains pending")
		end
	end

	local native_lock = write_lock
	local native_staging = owned_staging_cleanup
	if native_staging and (native_staging.released == true or _staging_cleanup_debt ~= native_staging
		or native_staging.requested_path ~= path or native_staging.on_error ~= on_error) then native_staging = nil end
	local lock_released, lock_release_err = release_cooperative_write_lock(write_lock)
	if lock_released then write_lock = nil end
	local receipt, retry_cleanup
	if private then
		if native_lock and (payload_published or unchanged_acknowledged or not lock_released or native_staging ~= nil) then
			receipt = private_publication_receipt(path, resolved_path, symlink_chain, expected_source, content,
				payload_published, not lock_released and native_lock or nil, native_staging, on_error, source_identity, unchanged_acknowledged, prior_identity, prior_verified)
			-- The opaque receipt becomes the sole retry owner of this operation.
			write_lock = nil
		end
	else
		if not lock_released or (payload_published and (not ok or result ~= true))
			or (owned_staging_cleanup ~= nil and _staging_cleanup_debt == owned_staging_cleanup and result ~= true) then
			-- This private callback owns only this operation's lease and staging debt.
			-- It never repeats publication or touches a successor's live source.
			local settled, cleanup_group = false, nil
			retry_cleanup = function()
				if settled then return true, nil, payload_published end
				if write_lock ~= nil then
					local released, detail = release_cooperative_write_lock(write_lock)
					if released ~= true then return false, detail end
					write_lock = nil
				end
				if cleanup_group ~= nil then
					local released, detail = M.release_write_locks(cleanup_group)
					if released ~= true then return false, detail end
					cleanup_group = nil
				end
				if owned_staging_cleanup ~= nil and _staging_cleanup_debt == owned_staging_cleanup then
					local group, acquired, acquire_err = M.acquire_write_locks({ owned_staging_cleanup.requested_path })
					cleanup_group = group
					if acquired ~= true then return false, acquire_err end
					local called, cleaned, clean_err = pcall(release_staging_owner, owned_staging_cleanup, "publication retry")
					local released, release_err = M.release_write_locks(cleanup_group)
					if released == true then cleanup_group = nil end
					if not called or cleaned ~= true then return false, tostring(called and clean_err or cleaned) end
					if released ~= true then return false, release_err end
				end
				settled = true
				return true, nil, payload_published
			end
		end
	end
	local function finish(written, detail)
		if receipt ~= nil then return written, detail, receipt end
		if written ~= true and retry_cleanup ~= nil then return written, detail, retry_cleanup end
		return written, detail
	end
	if not lock_released then
		report("publication", "error", "write(): cooperative publication lock for '%s' was not released — %s",
			tostring(resolved_path or path), tostring(lock_release_err))
	elseif lock_release_err ~= nil then
		report("cleanup", "warn", "write(): cooperative publication lock cleanup for '%s' was partial — %s",
			tostring(resolved_path or path), tostring(lock_release_err))
	end

	if not ok then
		report("publication", "error", "write(): unexpected error on '%s' — %s", path, tostring(result))
		return finish(false, tostring(result))
	end
	if not lock_released then
		return finish(false, tostring(lock_release_err or "cooperative write lock release failed"))
	end
	if receipt and receipt.is_settled() ~= true then return finish(false, "private publication cleanup remains pending") end
	if result == true then return finish(true, result_err) end
	return finish(false, result_err or "atomic write failed")
end

--- Writes content atomically through the canonical two-argument FileSystem port.
--- @param path string Absolute destination path.
--- @param content string UTF-8 content.
--- @return boolean written
--- @return string|nil error_message
function M.write(path, content)
	local written, detail = write_atomic(path, content, nil, nil)
	return written, detail
end

--- Same as M.write, for a caller that provokes the refusal: on_error receives
--- the fixed failure category instead of the log. Kept apart so the FileSystem
--- port keeps its two-argument write.
--- @param path string Destination path.
--- @param content string UTF-8 content.
--- @param on_error function Receives the failure category.
--- @return boolean written, string|nil detail
function M.write_reporting(path, content, on_error)
	local written, detail = write_atomic(path, content, nil, on_error)
	return written, detail
end

--- Performs a last-moment classified-source check before atomic publication.
--- This is intentionally NOT described as pathname compare-and-swap: public
--- Darwin rename APIs cannot bind an expected inode/content hash to replacement,
--- so a non-cooperating writer may still publish between the check and rename.
--- This macOS extension keeps that bounded compare-before-write behavior outside
--- the shared two-argument FileSystem port contract.
--- @param path string Absolute destination path.
--- @param content string UTF-8 content.
--- @param expected_source table `{ status = "ok"|"absent", content = string|nil }`.
--- @param on_error function|nil Receives only fixed failure categories.
--- @return boolean written
--- @return string|nil error_message
--- @return function|table|nil receipt Ordinary cleanup callback or opaque private publication owner.
function M.write_if_unchanged(path, content, expected_source, on_error)
	if type(expected_source) ~= "table" then
		return false, "expected_source must be a table"
	end
	return write_atomic(path, content, expected_source, on_error)
end

--- Publishes a driver-owned private file under the same lock, route, staging
--- and compare-before-write rules, without carrying the destination's ACL and
--- extended attributes. Carrying them forks four shell commands per write from
--- the Hammerspoon process (about 40 ms each on the Mac), which made every
--- keystats ledger journal flush hold the main thread 0.3 to 0.7 s (ledger L16).
--- Only for files the driver creates itself in its private data folders: their
--- metadata is the driver's own default, so there is nothing a user set to keep.
--- @param path string Absolute destination path.
--- @param content string UTF-8 content.
--- @param expected_source table `{ status = "ok"|"absent", content = string|nil }`.
--- @param on_error function|nil Receives only fixed failure categories.
--- @return boolean written
--- @return string|nil error_message
--- @return function|table|nil receipt Ordinary cleanup callback.
function M.write_private_if_unchanged(path, content, expected_source, on_error)
	if type(expected_source) ~= "table" then
		return false, "expected_source must be a table"
	end
	return write_atomic(path, content, expected_source, on_error, nil, false)
end

--- Publishes an exact source only while the captured logical owner still admits it.
--- @param path string Absolute destination path.
--- @param content string Candidate UTF-8 content.
--- @param expected_source table Exact classified source precondition.
--- @param on_error function|nil Receives fixed failure categories.
--- @param admission function Pure final logical admission, true only to publish.
--- @return boolean written
--- @return string|nil detail
--- @return function|table|nil receipt Existing native publication or release owner.
function M.write_if_unchanged_admitted(path, content, expected_source, on_error, admission)
	if type(expected_source) ~= "table" or getmetatable(expected_source) ~= nil or type(admission) ~= "function" then
		return false, "classified source and publication admission required"
	end
	local status, source = rawget(expected_source, "status"), rawget(expected_source, "content")
	if not (status == "ok" and type(source) == "string" or status == "absent" and source == nil) then
		return false, "invalid classified publication source"
	end
	local captured = { status = status, content = source }
	return write_atomic(path, content, captured, on_error, admission)
end

--- Appends content to a file, creating it if it does not exist, for a caller
--- that provokes the refusal: on_error receives the fixed failure category
--- instead of the log (M.append is the port's two-argument form).
--- @param path    string Absolute path to the file.
--- @param content string UTF-8 content to append.
--- @param on_error function|nil Receives the failure category; nil logs it.
--- @return boolean true on success, false on any error.
function M.append_reporting(path, content, on_error)
	local report = OperationReporter.new(on_error, Logger, LOG)
	if type(path) ~= "string" or path == "" then
		report("append", "error", "append(): path must be a non-empty string.")
		return false
	end
	content = type(content) == "string" and content or ""

	-- Admit only a regular file or an absent path, as write_atomic does: opening
	-- a FIFO without a reader blocks the main thread, and with a reader the bytes
	-- leave for another process. The metadata follows a symlink to its target.
	local status, mode_or_error = M.followed_mode(path)
	if status == "error" then
		report("append", "error", "append(): cannot inspect the destination — %s", tostring(mode_or_error))
		return false
	end
	if status == "present" and mode_or_error ~= "file" then
		report("append", "error", "append(): destination is not a regular file (%s).", tostring(mode_or_error))
		return false
	end

	local ok, result = pcall(function()
		local fh, err = io.open(path, "a")
		if not fh then
			report("append", "error", "append(): cannot open '%s' for appending — %s", path, tostring(err))
			return false
		end
		local write_ok, written = pcall(function() return fh:write(content) end)
		-- Closing can fail while flushing; always attempt it even after a write failure.
		local close_ok, closed = pcall(function() return fh:close() end)
		local write_failed = not write_ok or written ~= fh
		local close_failed = not close_ok or closed ~= true
		if write_failed then
			report("append", "error", "append(): native write failed.")
		end
		if close_failed then
			report("append", "error", "append(): native close failed.")
		end
		return not write_failed and not close_failed
	end)

	if not ok then
		report("append", "error", "append(): unexpected error on '%s' — %s", path, tostring(result))
		return false
	end
	return result == true
end

--- Appends content to a file, creating it if it does not exist.
--- @param path    string Absolute path to the file.
--- @param content string UTF-8 content to append.
--- @return boolean true on success, false on any error.
function M.append(path, content)
	return M.append_reporting(path, content, nil)
end

--- Returns true if a file or directory exists at the given path.
--- @param path string Absolute path to test.
--- @return boolean true if the path exists, false otherwise.
function M.exists(path)
	if type(path) ~= "string" or path == "" then return false end

	-- hs.fs.attributes returns a table on success, nil on failure
	if hs and hs.fs and type(hs.fs.attributes) == "function" then
		local ok, attrs = pcall(hs.fs.attributes, path)
		return ok and attrs ~= nil
	end

	-- Fallback: stat through test(1). Opening the path instead reported an
	-- unreadable file as absent and blocked on a FIFO without a writer.
	if path:find("\0", 1, true) or not hs or type(hs.execute) ~= "function" then
		Logger.error(LOG, "exists(): no metadata probe can classify the path.")
		return false
	end
	local call_ok, _, _, exit_type, rc = pcall(hs.execute, "/bin/test -e " .. TextUtils.shell_quote(path), false)
	if call_ok and exit_type == "exit" and (rc == 0 or rc == 1) then return rc == 0 end
	Logger.error(LOG, "exists(): the test(1) probe failed (type=%s, rc=%s).",
		tostring(call_ok and exit_type), tostring(call_ok and rc))
	return false
end

--- Expands a path that may begin with "~" to an absolute path.
--- Delegates to hs.fs.pathToAbsolute so the result follows macOS symlink
--- resolution (important for ~/.config which may be a symlink on some setups).
--- Falls back to naive HOME substitution when hs.fs is unavailable (unit tests).
--- @param path string Path to expand (may start with "~").
--- @return string Expanded absolute path.
function M.expand_path(path)
	if type(path) ~= "string" or path == "" then
		Logger.error(LOG, "expand_path(): path must be a non-empty string.")
		return path or ""
	end

	if hs and hs.fs and type(hs.fs.pathToAbsolute) == "function" then
		local ok, abs = pcall(hs.fs.pathToAbsolute, path)
		if ok and type(abs) == "string" and abs ~= "" then
			return abs
		end
		-- pathToAbsolute returns nil when the path does not exist yet — fall
		-- through to naive expansion so callers can still build paths for files
		-- that have not been created yet.
	end

	-- Naive fallback: replace leading "~" with HOME env var
	if path:sub(1, 1) == "~" then
		local home = os.getenv("HOME") or ""
		return home .. path:sub(2)
	end
	return path
end


--- Deletes a file. Returns true if the file was deleted or was already absent.
--- @param path string Absolute path to the file to delete.
--- @return boolean true on success or file-not-found, false on any other error.
function M.delete(path)
	if type(path) ~= "string" or path == "" then
		Logger.error(LOG, "delete(): path must be a non-empty string.")
		return false
	end

	-- Stat follows links and can fail while the pathname still exists. Only
	-- remove itself can certify deletion or authoritative ENOENT absence.

	local removed, remove_err = remove_path_or_absent(path)
	if not removed then
		Logger.error(LOG, "delete(): os.remove failed for '%s' — %s.", path, tostring(remove_err))
		return false
	end
	return true
end


-- Preserve the actual constructor's methods, including absent capabilities.
-- This pure identity receipt neither invokes IO nor grants config readiness.
local configuration_reader, configuration_writer, configuration_publisher =
	rawget(M, "read_with_status"), rawget(M, "write_if_unchanged"), rawget(M, "write_if_unchanged_admitted")
local configuration_remover, configuration_admitted_remover, configuration_exact_remover, configuration_delete =
	rawget(M, "remove_if_unchanged"), rawget(M, "remove_if_unchanged_admitted"), rawget(M, "remove_exact"), rawget(M, "delete")
local configuration_receipt_view = rawget(M, "publication_receipt_view")
local configuration_chain_restore = rawget(M, "publication_receipt_chain_restore")

--- Returns this initializer's actual native method identities without IO.
--- Public export replacement cannot change these captured values. Consumers
--- still own loader-origin, raw live-export and source/publication admission.
--- @return table owner
--- @return function reader
--- @return function writer
--- @return function publisher
--- @return function|nil remover
--- @return function|nil admitted_remover
--- @return function|nil exact_remover
--- @return function delete
--- @return function receipt_view Original opaque native issuer viewer.
--- @return function chain_restore Original exact rename-inverse lineage issuer.
function M.configuration_ports()
	return M, configuration_reader, configuration_writer, configuration_publisher,
		configuration_remover, configuration_admitted_remover, configuration_exact_remover, configuration_delete,
		configuration_receipt_view, configuration_chain_restore
end

-- The owner is checked against the shared spec when it loads: a missing method
-- or a half-offered capability would otherwise fail late, inside a publication.
require("core.fs.engine.ports").check_owner(M)

return M
