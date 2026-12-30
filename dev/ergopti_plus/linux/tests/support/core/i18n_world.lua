--- tests/support/core/i18n_world.lua

--- ==============================================================================
--- MODULE: Linux i18n World
--- DESCRIPTION:
--- The i18n module over doubles of its folder, order file, storage, scope owner,
--- logger and backend, so a case can refuse any of them.
--- ==============================================================================

local Doubles = require("tests.support.core.module_doubles")

local M = {}

local MODULE = "core.i18n.engine.i18n"

--- A catalogue entry of the locale folder.
--- @param name string
--- @param kind string|nil
--- @return table
function M.entry(name, kind) return { name = name, kind = kind or "file" } end

--- Runs one case against a freshly loaded i18n module.
--- @param setup table Fields overriding the default world.
--- @param body function Receives (i18n, world).
function M.run(setup, body)
	local entry = M.entry
	local W = {
		entries = { entry("en.json"), entry("fr.json"), entry("de.json") },
		order = '{"order":["fr","en","de"]}', saved = nil, env = { LANG = "de_DE.UTF-8" },
		log = {}, set = {}, edits = {}, retry = true, commit = true, listings = 0,
		strings = { ["menu.title"] = "Titre", empty = "" }, missed = {}, providers = {},
	}
	for key, value in pairs(setup) do W[key] = value end
	local logger = Doubles.logger(W.log, { "info", "warn", "error", "debug" })
	local backend = {
		set_locale = function(code) W.set[#W.set + 1] = code end,
		current_locale = function() return W.set[#W.set] end,
		all = function() return W.strings end,
		get = function(key) return W.strings[key] end,
		has = function(key) return W.has_answers[key] end,
		missing = function(key) W.missed[#W.missed + 1] = key; return "<" .. key .. ">" end,
		set_display_provider = function(fn) W.providers[#W.providers + 1] = fn end,
	}
	W.has_answers = W.has_answers or {}
	local doubles = {
		["core.i18n.engine.locale"] = backend,
		["core.logger.engine.shim"] = logger,
		["core.fs.engine.paths"] = { shared = function(relative)
			if W.no_locales_dir and relative == "core/i18n/data/locales" then return nil end
			return "/shared/" .. relative
		end },
		["core.fs.engine.native_directory"] = {
			entries = function(path)
				W.listings, W.listed = W.listings + 1, path
				if not W.entries then return nil, "listing refused" end
				return W.entries
			end,
			join = function(base, name) return base .. "/" .. name end,
			target_kind = function(path)
				local target = W.targets[path]
				return target.kind, target.detail, target.code
			end,
		},
		["core.fs.engine.regular_file_reader"] = { open_source = function(path)
			W.order_path = path
			if not W.order then return nil end
			return {
				read = function(_, format)
					assert(format == "*a", "the order file is read whole")
					if W.order == "raise" then error(W.raises or "read raised", 0) end
					return W.order
				end,
				close = function()
					W.order_closed = true
					if W.close == "raise" then error("close raised") end
					return W.close ~= false
				end,
			}
		end },
		["core.fs.adapters.storage"] = { get = function(key) W.asked = key; return W.saved end },
		["settings.engine.scope.script_scope"] = {
			retry_locale = function() return W.retry end,
			edit_locale = function(code)
				W.edits[#W.edits + 1] = code
				if W.commit then W.saved = code end
				return W.commit
			end,
		},
	}
	local getenv = os.getenv
	os.getenv = function(name) return W.env[name] end
	local ok, err = pcall(Doubles.run, MODULE, doubles, function(i18n) body(i18n, W) end)
	os.getenv = getenv
	if not ok then error(err, 0) end
end

--- The messages logged at one level.
--- @param W table
--- @param level string
--- @return table messages
function M.logged(W, level) return Doubles.messages(W.log, level) end

return M
