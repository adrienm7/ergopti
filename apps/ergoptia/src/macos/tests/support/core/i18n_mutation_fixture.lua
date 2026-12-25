--- tests/support/core/i18n_mutation_fixture.lua

--- ==============================================================================
--- MODULE: macOS i18n Fixture
--- DESCRIPTION:
--- Fake world of the macOS locale manager: every native port is a fake
--- mirroring the real signature. Each call that changes something is appended to
--- one journal, so a test states the exact order of what happens.
--- ==============================================================================

local M = {}

local I18N, LOCALE, CORE = "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core"
local LOGGER, STORAGE = "core.logger.engine.logger", "core.fs.adapters.storage"
local TIMERS, LABELS = "core.events.timer_scheduler", "menu.engine.labels"
local SCRIPT, PATHS = "settings.engine.scope.script_scope", "settings.engine.paths"
local FILES, JSON, TABLE = "core.fs.adapters.file_system", "core.text.engine.json", "_generated.locale_table"
local NAMES = { I18N, LOCALE, CORE, LOGGER, STORAGE, TIMERS, LABELS, SCRIPT, PATHS, FILES, JSON, TABLE }

local KEY = "i18n_locale"

--- Takes the next scripted answer of a port, else its success answer.
local function scripted(w, port, default)
	local queue = w.answers[port]
	if queue and #queue > 0 then
		local answer = table.remove(queue, 1)
		if answer == "raise" then error(port .. " raised") end
		if answer == "nil" then return nil end
		return answer
	end
	return default
end


--- Records every log line under the i18n tag.
local function fake_logger(w)
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "warn", "error", "start", "done", "success" }) do
		logger[level] = function(tag, fmt, ...)
			assert(tag == "i18n", "unexpected log tag " .. tostring(tag))
			w.logs[#w.logs + 1] = level .. " " .. fmt:format(...)
		end
	end
	logger.pcall = function(tag, fn) assert(tag == "i18n"); return pcall(fn) end
	package.loaded[LOGGER] = logger
end

--- Installs the owned settings store.
local function fake_storage(w, note, hook)
	package.loaded[STORAGE] = {
		get = function(key) return w.settings[key] end,
		acquire_owned = function(owner, keys)
			assert(type(owner) == "table", "an owner is a table")
			note("acquire", table.concat(keys, ","))
			hook("acquire")
			local ok = scripted(w, "acquire", true)
			if ok == true then w.owner = owner end
			return ok
		end,
		capture_owned = function(owner)
			note("capture")
			assert(rawequal(owner, w.owner), "capture by a foreign owner")
			if scripted(w, "capture", true) ~= true then return nil end
			w.receipt = {}
			return w.receipt, { "cell" }
		end,
		publish_owned = function(owner, receipt, updates, backup_path, files)
			assert(rawequal(owner, w.owner) and rawequal(receipt, w.receipt), "publish without the receipt")
			w.published = { updates = updates, path = backup_path, files = files }
			note("publish", updates[KEY].value, tostring(updates[KEY].present))
			w.files[backup_path] = w.encoded_bytes
			hook("publish")
			local ok = scripted(w, "publish", true)
			if ok == true then w.settings[KEY] = updates[KEY].value end
			return ok
		end,
		restore_owned = function(owner, receipt)
			assert(rawequal(receipt, w.receipt) and rawequal(owner, w.owner))
			note("restore")
			return scripted(w, "restore", true)
		end,
		release_owned = function(owner)
			assert(rawequal(owner, w.owner))
			note("release")
			hook("release")
			return scripted(w, "release", true)
		end,
		forget_owned = function(owner, receipt)
			assert(rawequal(receipt, w.receipt) and rawequal(owner, w.owner))
			note("forget")
			return scripted(w, "forget", true)
		end,
	}
end

--- Installs the timer scheduler.
local function fake_timers(w, note, hook)
	package.loaded[TIMERS] = {
		after = function(delay, callback)
			local plan = scripted(w, "after", "ok")
			local handle = { timer = {}, committed = false, delay = delay, callback = callback }
			if plan == "ok" then handle.committed = true end
			if plan == "settled" then handle.timer = nil end
			w.timers[#w.timers + 1] = handle
			note("after", tostring(delay), plan)
			hook("after")
			return handle, handle.committed
		end,
		cancel = function(handle)
			local index
			for i, known in ipairs(w.timers) do if rawequal(known, handle) then index = i end end
			note("cancel", tostring(index))
			hook("cancel")
			if scripted(w, "cancel", true) ~= true then return false end
			handle.timer, handle.committed = nil, false
			return true
		end,
	}
end

--- Installs the configured rewrite and the settings paths.
local function fake_scope_ports(w, note, hook)
	package.loaded[SCRIPT] = {
		rewrite_configured_owned = function(key, code)
			note("rewrite", key, code)
			hook("rewrite")
			local receipt = w.rewrite_receipt_nil and nil or { code = code }
			w.rewrite_receipt = receipt
			return scripted(w, "rewrite", true), "disk says no", receipt
		end,
		restore_configured_rewrite = function(receipt)
			assert(rawequal(receipt, w.rewrite_receipt), "restore of another receipt")
			note("unrewrite", receipt.code)
			return scripted(w, "unrewrite", true)
		end,
		verify_configured_rewrite = function(receipt)
			assert(rawequal(receipt, w.rewrite_receipt), "verification of another receipt")
			note("verify")
			return scripted(w, "verify", true)
		end,
	}
	package.loaded[PATHS] = { get = function(key)
		assert(key == "ConfigTomlPath")
		return w.config
	end }
end

--- Installs the JSON codec and the file system.
local function fake_files(w, note)
	w.encoded_bytes = "BYTES"
	package.loaded[JSON] = { encode = function(value)
		w.encoded = value
		return w.encoded_bytes
	end }
	package.loaded[FILES] = {
		read_with_status = function(path)
			note("read")
			local status = scripted(w, "read", nil)
			if status then return nil, status end
			if w.files[path] == nil then return nil, "absent" end
			return w.files[path], "ok"
		end,
		remove_if_unchanged = function(path, expected)
			assert(expected.status == "ok" and expected.content == w.encoded_bytes, "removal without its source")
			note("remove")
			local answer = scripted(w, "remove", true)
			if answer == true then w.files[path] = nil; return true end
			if answer == "retry" then
				return false, "busy", nil, function()
					note("retry-cleanup")
					local done = scripted(w, "cleanup", true)
					if done == true then w.files[path] = nil end
					return done
				end
			end
			return answer
		end,
	}
end

--- Installs the locale table, the backend and the native globals.
local function fake_backend(w, note)
	package.loaded[TABLE] = w.table or {
		{ code = "de", flag = "D", name = "Deutsch" },
		{ code = "en", flag = "E", name = "English" },
		{ code = "fr", flag = "F", name = "Français" },
		{ code = "no", flag = "N", name = "Norsk" },
	}
	w.locale_mod = {
		get = function(key) return w.translations[key] end,
		has = function(key) return w.translations[key] end,
		missing = function(key) return "?" .. key end,
		current_locale = function() return w.current end,
		all = function() return w.strings end,
		set_locale = function(code) w.current = code end,
	}
	package.loaded[LOCALE] = w.locale_mod
	package.loaded[CORE] = {}
	package.loaded[LABELS] = { decorate_section = function(text) return "<" .. tostring(text) .. ">" end }
	_G.hs = {
		reload = function() note("reload") end,
		timer = { absoluteTime = function() w.clock = w.clock + 1; return w.clock end },
		host = { locale = { current = function() return w.system end } },
	}
end

--- Builds the fake world, loads a fresh module over it and runs the case.
--- @param setup table|nil Fields overriding the defaults.
--- @param case function Receives the module and the world.
local function with_i18n(setup, case)
	local loaded, real_hs = {}, _G.hs
	for _, name in ipairs(NAMES) do loaded[name] = package.loaded[name] end

	local w = {
		journal = {}, logs = {}, settings = {}, answers = {}, hooks = {}, timers = {}, config = "/cfg/config.toml",
		files = {}, current = "fr", strings = { k = "v" }, translations = {}, clock = 100,
		system = "fr_FR",
	}
	for key, value in pairs(setup or {}) do w[key] = value end

	local function note(...) w.journal[#w.journal + 1] = table.concat({ ... }, " ") end
	local function hook(name) local fn = w.hooks[name]; if fn then w.hooks[name] = nil; fn() end end
	w.on = function(name, fn) w.hooks[name] = fn end
	w.answer = function(port, ...) w.answers[port] = { ... } end
	w.clear = function() w.journal, w.logs = {}, {} end

	fake_logger(w)
	fake_storage(w, note, hook)
	fake_timers(w, note, hook)
	fake_scope_ports(w, note, hook)
	fake_files(w, note)
	fake_backend(w, note)
	w.hs = _G.hs
	w.inject = function(i18n)
		i18n.set_locale_injector(function(code) note("inject", code); w.current = code end)
	end
	--- Fires the timer the way the adapter does: settled, then delivered.
	w.fire = function(index)
		local handle = assert(w.timers[index], "no timer " .. index)
		handle.timer = nil
		handle.callback()
	end
	package.loaded[I18N] = nil

	local ok, detail = xpcall(function() case(require(I18N), w) end, debug.traceback)
	_G.hs = real_hs
	for _, name in ipairs(NAMES) do package.loaded[name] = loaded[name] end
	if not ok then error(detail, 0) end
end

local function token()
	local t = { is_pending = false }
	t.pending = function() return t.is_pending end
	return t
end


local function joined(list, ...)
	local result = {}
	for _, part in ipairs({ list, ... }) do
		for _, entry in ipairs(part) do result[#result + 1] = entry end
	end
	return result
end

local OPEN = { "acquire i18n_locale", "capture" }
--- A committed transaction's cleanup: no restore, then the backup removal.
local CLEAN = { "release", "forget", "read", "remove" }
local UNDO = { "restore", "release", "forget" }

local function switched(code)
	return joined(OPEN, { "rewrite script.locale " .. code, "after 0.15 ok",
		"publish " .. code .. " true", "verify" }, CLEAN)
end

M.with_i18n = with_i18n
M.token = token
M.joined = joined
M.switched = switched
M.OPEN = OPEN
M.CLEAN = CLEAN
M.UNDO = UNDO
M.KEY = KEY
M.LOCALE = LOCALE
M.CORE = CORE
M.STORAGE = STORAGE
M.FILES = FILES
M.TABLE = TABLE

return M
