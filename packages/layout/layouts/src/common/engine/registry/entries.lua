--- _shared/layouts/engine/registry/entries.lua

--- ==============================================================================
--- MODULE: Layout Registry Entries
--- DESCRIPTION:
--- The parts of the Lua drivers' layout registry module that do not depend on
--- how each OS installs a layout: resolving the collaborators, the registry
--- refresh, the editor, Studio and composer stores, the shipped layouts, the
--- installed copies and the install log lines.
---
--- FEATURES & RATIONALE:
--- 1. One copy on both Lua drivers: the macOS and Linux layout registries each
---    carried these entries word for word, around their own install and select
---    flows. The flows stay in each driver: each converts the layout for its own
---    OS (shared-architecture memory,
---    project-registry-flows-and-healthcheck-bridges-stay-per-driver).
--- 2. The driver passes what differs: its default collaborators and their
---    scoping, its default configuration folder, where an installed copy lives,
---    and its composer's chord model and active layout.
--- 3. install() attaches the public entries to the driver module and returns
---    the internal helpers its own entries use.
--- ==============================================================================

local Catalogue = require("layouts.engine.composer.catalogue")
local Composer = require("layouts.engine.composer.composer")
local Extension = require("layouts.engine.composer.extension")
local Registry = require("layouts.engine.registry.registry_core")
local SourceStore = require("layouts.engine.composer.source_store")
local TomlCodec = require("core.text.engine.toml_codec")

local M = {}

local DEFAULTS_JSON = "layouts/data/defaults.json"





-- ==============================
-- ==============================
-- ======= 1/ Install log =======
-- ==============================
-- ==============================

--- Logs the outcome of a layout install.
--- @param logger table The driver's logger.
--- @param tag string The driver's log tag.
--- @param id string Layout id.
--- @param ok boolean
--- @param code_or_detail any The installed result on success, the failure code otherwise.
--- @param detail any The failure detail.
--- @param with_verified boolean Whether the success line names the verification.
--- @param network_kind string|nil Presentation kind of the unanswered download's
---   managed-network report: a missing network ("offline") is no fault, so it
---   is logged at INFO (maintainer report 2026-12-18). Never read from the code.
function M.log_install(logger, tag, id, ok, code_or_detail, detail, with_verified, network_kind)
	if not ok then
		local log_failure = network_kind == "offline" and logger.info or logger.error
		log_failure(tag, "The '%s' layout was not installed (%s): %s.", id, tostring(code_or_detail), tostring(detail))
	elseif with_verified then
		logger.success(tag, "Installed the '%s' layout, version %s, from the %s copy (verified: %s).", id,
			tostring(code_or_detail.entry.version), code_or_detail.source, tostring(code_or_detail.verified))
	else
		logger.success(tag, "Installed the '%s' layout, version %s, from the %s copy.", id,
			tostring(code_or_detail.entry.version), code_or_detail.source)
	end
end

--- Logs the outcome of a composed layout install.
--- @param logger table The driver's logger.
--- @param tag string The driver's log tag.
--- @param id string Layout id.
--- @param ok boolean
--- @param code any The failure code.
--- @param detail any The failure detail.
function M.log_composed_install(logger, tag, id, ok, code, detail)
	if ok then
		logger.success(tag, "Installed the composed '%s' layout.", id)
	else
		logger.error(tag, "The composed '%s' layout was not installed (%s): %s.", id, tostring(code), tostring(detail))
	end
end





-- =================================
-- =================================
-- ======= 2/ Driver entries =======
-- =================================
-- =================================

--- Attaches the shared entries to a driver's layout registry module.
--- @param R table The driver module.
--- @param ctx table { store, read_shared_json, logger, tag, platform, settings() -> settings|nil, err,
---   shared_root() -> folder|nil, getenv(name) -> string|nil, default_deps(settings) -> deps, scope(deps) -> deps, config_dir() -> string,
---   copies_dir(deps) -> string, composer(deps) -> { shortcuts, active_id, select_after_login? } }.
--- @return table helpers { resolve_deps, composer_operations, with_source, with_studio, refresh }
function M.install(R, ctx)
	local logger, tag, store = ctx.logger, ctx.tag, ctx.store
	local read_shared_json = ctx.read_shared_json
	local function log(level, message, ...) logger[level](tag, message, ...) end

	--- The collaborators of a call: the given ones, else the defaults.
	local function resolve_deps(deps)
		if deps ~= nil then return ctx.scope(deps), nil end
		local settings, settings_err = ctx.settings()
		if not settings then return nil, settings_err end
		return ctx.scope(ctx.default_deps(settings)), nil
	end

	local function config_dir(deps) return deps.config_dir or ctx.config_dir() end

	--- Refreshes the catalogue, reporting an unusable registry to on_done.
	--- @param current function|nil current() -> false once the caller's lifetime ended.
	local function refresh(on_done, deps, current)
		local resolved, deps_err = resolve_deps(deps)
		if not resolved then
			logger.error(tag, "The layout registry is unusable: %s.", tostring(deps_err))
			if on_done then on_done({ index = nil, source = Catalogue.SOURCE_NONE,
				error = { code = Catalogue.ERROR_INVALID_INDEX, detail = deps_err } }) end
			return false
		end
		store.refresh(resolved, current, on_done)
		return true
	end

	--- The composer's ports over the driver (see layouts/engine/composer/composer.lua).
	local function composer_operations(deps)
		local layout_defaults, defaults_err = read_shared_json(DEFAULTS_JSON)
		if not layout_defaults then return nil, defaults_err end
		local settings, settings_err = Composer.settings(layout_defaults)
		if not settings then return nil, settings_err end
		local function installed()
			local record = store.read_installed(deps)
			return record and record.layouts or {}
		end
		local driver = ctx.composer(deps)
		return Composer.new({
			settings = settings,
			max_file_bytes = deps.settings.max_file_bytes,
			platform = ctx.platform,
			shortcuts = driver.shortcuts,
			config_dir = config_dir(deps),
			decode_json = deps.decode_json,
			-- The page may save an Ergopti layout source in place of a composition.
			decode_toml = TomlCodec.decode,
			read = deps.read,
			exists = deps.exists,
			delete = deps.delete,
			write = function(path, content) return store.write_file(deps, path, content) end,
			sha256 = deps.transport.sha256,
			installed = installed,
			active_id = driver.active_id,
			sources_env = function()
				return {
					platform = ctx.platform,
					composer_id = settings.id,
					bundled_index = store.bundled_index(deps),
					bundled_dir = deps.bundled_dir,
					local_dir = deps.local_dir,
					installed = installed(),
					read = deps.read,
					sha256 = deps.transport.sha256,
					log = log,
				}
			end,
			install = function(entry, text, on_done) return R.install_local(entry, text, on_done, deps) end,
			uninstall = function(id, on_done) return R.uninstall(id, on_done, deps) end,
			select = function(id, on_done) return R.select(id, on_done, deps) end,
			select_after_login = driver.select_after_login,
			log = log,
		})
	end

	--- The layout editor's file store over the driver (see layouts/engine/composer/source_store.lua).
	local function source_operations(deps)
		local layout_defaults, defaults_err = read_shared_json(DEFAULTS_JSON)
		if not layout_defaults then return nil, defaults_err end
		local settings, settings_err = SourceStore.settings(layout_defaults)
		if not settings then return nil, settings_err end
		return SourceStore.new({
			settings = settings,
			config_dir = config_dir(deps),
			read = deps.read,
			read_bounded = deps.read_bounded,
			exists = deps.exists,
			write = function(path, content) return store.write_file(deps, path, content) end,
			-- The saved sources the « Layout to emulate » picker lists.
			delete = deps.delete,
			encode_json = deps.encode_json,
			decode_json = deps.decode_json,
			decode_toml = TomlCodec.decode,
			list_names = deps.list_names,
			log = log,
			-- The editor's downloads land where the metrics export does.
			downloads_dir = deps.downloads_dir or function()
				return require("metrics.engine.maintenance").downloads_dir(ctx.getenv)
			end,
		})
	end

	--- Ergopti Studio's personal layouts over the driver (see layouts/engine/composer/studio_store.lua).
	local function studio_operations(deps)
		local layout_defaults, defaults_err = read_shared_json(DEFAULTS_JSON)
		if not layout_defaults then return nil, defaults_err end
		local StudioStore = require("layouts.engine.composer.studio_store")
		local settings, settings_err = StudioStore.settings(layout_defaults)
		if not settings then return nil, settings_err end
		local shared_root = ctx.shared_root()
		return StudioStore.new({
			settings = settings,
			config_dir = config_dir(deps),
			-- The root of _shared, where the built-in corpus tables are generated.
			shared_dir = deps.shared_dir or (shared_root and shared_root .. "/"),
			read_bounded = deps.read_bounded,
			exists = deps.exists,
			write = function(path, content) return store.write_file(deps, path, content) end,
			log = log,
		})
	end

	--- Runs an operation of a store, or refuses it when the store is unusable;
	--- report(detail) logs the refusal.
	local function with_store(build, report)
		return function(deps, run, refuse)
			local resolved, deps_err = resolve_deps(deps)
			local operations, operations_err
			if resolved then operations, operations_err = build(resolved) end
			if not operations then
				report(tostring(deps_err or operations_err))
				refuse(deps_err or operations_err)
				return false
			end
			run(operations)
			return true
		end
	end
	local with_source = with_store(source_operations, function(detail)
		logger.error(tag, "The layout editor store is unusable: %s.", detail)
	end)
	local with_studio = with_store(studio_operations, function(detail)
		logger.error(tag, "The Ergopti Studio layout store is unusable: %s.", detail)
	end)

	--- The layout sources saved from the layout editor, for its « Start from »
	--- panel: their list, or the text of one.
	--- @param payload table { filename = the source to read, nil for the list }
	--- @param on_done function on_done(true, { sources = { { file, name } } } or
	---   { filename, text }) or on_done(false, code, detail)
	--- @param deps table|nil
	--- @return boolean dispatched
	function R.source_saved(payload, on_done, deps)
		return with_source(deps, function(operations)
			if payload.filename ~= nil then
				local text, detail = operations.saved_text(payload.filename)
				if text == nil then
					logger.error(tag, "The saved layout source cannot be opened: %s.", detail)
					return on_done(false, operations.saved_failure, detail)
				end
				return on_done(true, { filename = payload.filename, text = text })
			end
			-- An unreadable folder raises, logged by the store.
			local listed, entries = pcall(operations.saved, nil)
			if not listed then return on_done(false, operations.saved_failure, tostring(entries)) end
			local sources = {}
			for index, entry in ipairs(entries) do sources[index] = { file = entry.file, name = entry.name } end
			on_done(true, { sources = sources })
		end, function(detail) on_done(false, R.FAILURE_WRITE, detail) end)
	end

	--- Reads the text of a built-in corpus for Ergopti Studio, from the cache
	--- folder or downloaded from this repository on the registry's branch
	--- (layouts/engine/composer/studio_corpus_text.lua). The driver's deps carry
	--- studio_corpus_text = { cache_dir(), size, ensure_dir, rename, download }.
	--- @param payload table { path, sha256, bytes, refresh }
	--- @param on_done function on_done(true, bytes) or on_done(false, code, detail)
	--- @param deps table|nil
	--- @return boolean dispatched
	function R.studio_corpus_text(payload, on_done, deps)
		local CorpusText = require("layouts.engine.composer.studio_corpus_text")
		-- The shipped defaults name the refusal code: without them there is no
		-- code to answer, a broken build that raises.
		local layout_defaults, defaults_err = read_shared_json(DEFAULTS_JSON)
		if not layout_defaults then error("studio_corpus_text: " .. tostring(defaults_err), 0) end
		local settings, settings_err = CorpusText.settings(layout_defaults)
		if not settings then error("studio_corpus_text: " .. settings_err, 0) end
		local resolved, deps_err = resolve_deps(deps)
		local ports = resolved and resolved.studio_corpus_text or nil
		if type(ports) ~= "table" then
			local detail = tostring(deps_err or "the driver has no corpus text ports")
			logger.error(tag, "The built-in corpus texts are unavailable: %s.", detail)
			on_done(false, settings.failure, detail)
			return false
		end
		local registry = resolved.settings
		CorpusText.new({
			settings = settings,
			cache_dir = ports.cache_dir(),
			-- The texts live in the repository the registry is downloaded from, on
			-- the same branch, below the corpus folder's parent (settings.folder).
			url = function(path)
				local located = {}
				for key, value in pairs(registry) do located[key] = value end
				located.folder = settings.folder
				return Registry.raw_url(located, path)
			end,
			size = ports.size,
			read_bounded = resolved.read_bounded,
			ensure_dir = ports.ensure_dir,
			delete = resolved.delete,
			rename = ports.rename,
			download = ports.download,
			log = log,
		}).read(payload, on_done)
		return true
	end

	--- The layout sources saved from the layout editor, for the « Layout to
	--- emulate » picker (layouts/engine/composer/source_store.lua saved): each
	--- one's name and whether this driver can emulate it, read afresh at every call.
	--- @param deps table|nil
	--- @return table entries Array of { file, name, emulable, reason, composed }.
	function R.saved_sources(deps)
		local resolved, deps_err = resolve_deps(deps)
		if not resolved then error("saved_sources: " .. tostring(deps_err), 0) end
		local operations, operations_err = source_operations(resolved)
		if not operations then error("saved_sources: " .. tostring(operations_err), 0) end
		local composer = R.composer_settings()
		local composed_text = nil
		if composer then
			local path = config_dir(resolved) .. composer.folder .. "/" .. composer.source_file
			if resolved.exists(path) then composed_text = resolved.read(path) end
		end
		return operations.saved(composed_text)
	end

	--- Emulates one saved layout source: what the editor compiled from it is
	--- stored in the composer's slot (composer.lua store, which checks it
	--- again), as « Emulate without installing » does.
	--- @param file string The source's file name, as saved_sources lists it.
	--- @param on_done function on_done(ok, code, detail, id)
	--- @param deps table|nil
	--- @return boolean dispatched
	function R.emulate_saved_source(file, on_done, deps)
		local resolved, deps_err = resolve_deps(deps)
		local operations, operations_err
		if resolved then operations, operations_err = source_operations(resolved) end
		if not operations then
			logger.error(tag, "The saved layout source cannot be emulated: %s.", tostring(deps_err or operations_err))
			on_done(false, R.FAILURE_WRITE, tostring(deps_err or operations_err))
			return false
		end
		local payload, detail = operations.saved_payload(file)
		if not payload then
			logger.error(tag, "The saved layout source %s cannot be emulated: %s.", tostring(file), tostring(detail))
			on_done(false, R.FAILURE_WRITE, detail)
			return false
		end
		return R.composer_emulate(payload, on_done, deps)
	end

	--- The emulation table stored with the composed layout's source, for the
	--- layout emulation; nil when the composed layout has none.
	function R.composer_emulation(deps)
		local settings, settings_err = R.composer_settings()
		if not settings then return nil, settings_err end
		local resolved, deps_err = resolve_deps(deps)
		if not resolved then return nil, deps_err end
		return Composer.read_emulation(settings, config_dir(resolved), resolved)
	end

	--- The text of an installed layout's copy, for the Debug check of the composer.
	function R.read_local_copy(id, deps)
		local resolved, deps_err = resolve_deps(deps)
		if not resolved then return nil, deps_err end
		local text = resolved.read(ctx.copies_dir(resolved) .. id .. ".keylayout")
		if type(text) ~= "string" then return nil, "the installed copy of '" .. tostring(id) .. "' is unreadable" end
		return text, nil
	end

	--- The digest of a text, through the driver's own digest port (the Debug
	--- check of the composer compares an installed copy with its record).
	function R.sha256_text(text, on_done, deps)
		local resolved, deps_err = resolve_deps(deps)
		if not resolved then
			on_done(nil, deps_err)
			return
		end
		resolved.transport.sha256(text, on_done)
	end

	--- The text and index entry of a layout the app ships, read from the shipped
	--- registry the offline install uses.
	function R.shipped_layout(id, deps)
		local resolved, deps_err = resolve_deps(deps)
		if not resolved then return nil, deps_err end
		local index = store.bundled_index(resolved)
		for _, entry in ipairs(type(index) == "table" and index.layouts or {}) do
			if entry.id == id then
				local text = type(resolved.bundled_dir) == "string" and resolved.read(resolved.bundled_dir .. entry.file) or nil
				if type(text) ~= "string" then return nil, "the shipped " .. id .. " layout is unreadable" end
				return { entry = entry, text = text }, nil
			end
		end
		return nil, "the app ships no " .. tostring(id) .. " layout"
	end

	--- Roots of committed extension generations, without changing activation choices.
	function R.extension_roots(deps)
		local resolved, reason = resolve_deps(deps)
		if not resolved then error(reason, 0) end
		local record, err = store.read_installed(resolved)
		if not record then error(err, 0) end
		return Extension.roots(resolved.local_dir, record)
	end

	return {
		resolve_deps = resolve_deps,
		refresh = refresh,
		composer_operations = composer_operations,
		with_source = with_source,
		with_studio = with_studio,
	}
end

return M
