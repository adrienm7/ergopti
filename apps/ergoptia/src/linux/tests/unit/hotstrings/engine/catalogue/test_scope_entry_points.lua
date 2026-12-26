--- tests/unit/hotstrings/engine/catalogue/test_scope_entry_points.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope Entry Points (Linux)
--- DESCRIPTION:
--- The menu's scope and magic-key requests as the daemon makes them: what they
--- answer, the backups and log lines they leave, and how an unsettled inverse
--- holds the next request and the Quit registry.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.scope_world")
local Codec = require("core.text.engine.toml_codec")

local CONFIG = '[hotstrings]\ngroups = { rolls = false }\n'
local LOG = "hotstrings.engine.catalogue.scope"
local STAMP = "%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d"

local function configured(w)
	World.write(w.directory .. "/config.toml", CONFIG)
	World.write(w.override_path, "[rolls]\ndelay_offset = 2\n")
end

--- The backups of one kind, by their sequence number.
local function backups(w, kind)
	local found = {}
	local listing = assert(io.popen("ls -1 '" .. w.directory .. "'"))
	for name in listing:lines() do
		local number = name:match("^config%.toml%." .. kind .. "%-" .. STAMP .. "%-(%d+)%.bak$")
		if number then found[#found + 1] = tonumber(number) end
	end
	listing:close()
	table.sort(found)
	return table.concat(found, ",")
end

local function magic_options(w, extra)
	local options = { config = w.owners.Config, preferences = w.owners.Preferences,
		magic_key = w.owners.MagicKey, reload = function() return w.reload_refused ~= true end }
	for key, value in pairs(extra or {}) do options[key] = value end
	return options
end

local function stored_key(w)
	local hotstrings = Codec.decode(World.read(w.directory .. "/config.toml")).hotstrings
	return hotstrings and hotstrings.trigger_char
end

helpers.describe("hotstrings scope: menu request", function()
	helpers.it("refuses an unknown mode before touching anything", function()
		World.run(function(w)
			local ok, detail = w.Scope.apply("reset")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail, "invalid hotstrings scope mode")
			helpers.assert_eq(#w.calls, 0)
			helpers.assert_nil(World.logged(w, "start"))
		end)
	end)

	helpers.it("commits, numbers its backups and reports start and success", function()
		World.run(function(w)
			configured(w)
			helpers.assert_eq(w.probe_name, "hotstrings_scope")
			helpers.assert_eq(w.probe(), false, "nothing is pending before the first request")
			helpers.assert_eq(w.Scope.apply("clear"), true)
			helpers.assert_eq(w.probe(), false, "a settled request holds nothing")
			helpers.assert_eq(backups(w, "hotstrings"), "1")
			local start, tag = World.logged(w, "start")
			helpers.assert_eq(tag, LOG)
			helpers.assert_eq(start, "Hotstrings scope 'clear' started.")
			helpers.assert_eq(World.logged(w, "success"), "Hotstrings scope 'clear' completed.")
			helpers.assert_nil(World.logged(w, "error"))
			World.write(w.directory .. "/config.toml", CONFIG)
			helpers.assert_eq(w.Scope.apply("clear", "not a table"), true)
			helpers.assert_eq(backups(w, "hotstrings"), "1,2")
		end)
	end)

	helpers.it("hands the daemon's dynamic engine and preview to the scope", function()
		World.run(function(w)
			configured(w)
			local preview = {}
			helpers.assert_eq(w.Scope.apply("clear", { dynamic = World.dynamic(w), preview = preview }), true)
			helpers.assert_eq(World.called(w, "Dynamic.refresh"), 1)
			local _, args = World.called(w, "PreviewSettings.apply")
			helpers.assert_true(args ~= nil and args[1] == preview)
		end)
	end)

	helpers.it("reports the refusal, stays pending and holds the next request until the inverse settles", function()
		World.run(function(w)
			configured(w)
			w.refuse["Config.apply_configuration"], w.refuse["Preferences.restore"] = true, true
			local ok, detail = w.Scope.apply("clear")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(World.logged(w, "error"), "Hotstrings scope 'clear' refused: " .. tostring(detail) .. ".")
			helpers.assert_nil(World.logged(w, "success"))
			helpers.assert_eq(w.probe(), true)
			local held, reason = w.Scope.apply("recommended")
			helpers.assert_eq(held, false)
			helpers.assert_eq(reason, "hotstrings rollback is pending")
			helpers.assert_eq(w.Scope.apply_magic("§", magic_options(w)), false)
			helpers.assert_eq(World.called(w, "Config.set_magic_key"), 0)
			w.refuse = {}
			helpers.assert_eq(w.Scope.apply("clear"), true)
			helpers.assert_eq(w.probe(), false)
		end)
	end)
end)

helpers.describe("hotstrings scope: magic-key request", function()
	helpers.it("refuses a request without options or with a key the owner rejects", function()
		World.run(function(w)
			configured(w)
			helpers.assert_eq(w.Scope.apply_magic("§", nil), false)
			helpers.assert_eq(w.Scope.apply_magic("x", magic_options(w)), false)
			helpers.assert_eq(#w.calls, 0)
			helpers.assert_eq(World.read(w.directory .. "/config.toml"), CONFIG)
		end)
	end)

	helpers.it("stores a chosen key, removes the default one and numbers its backups", function()
		World.run(function(w)
			configured(w)
			helpers.assert_eq(w.Scope.apply_magic("§", magic_options(w)), true)
			helpers.assert_eq(stored_key(w), "§")
			helpers.assert_eq(backups(w, "magic"), "1")
			helpers.assert_eq(w.Scope.apply_magic("★", magic_options(w)), true)
			helpers.assert_nil(stored_key(w))
			helpers.assert_eq(backups(w, "magic"), "1,2")
		end)
	end)

	helpers.it("waits for a retained inverse before the next key", function()
		World.run(function(w)
			configured(w)
			w.reload_refused, w.refuse["Preferences.restore"] = true, true
			helpers.assert_eq(w.Scope.apply_magic("§", magic_options(w)), false)
			local writes = World.called(w, "Config.set_magic_key")
			w.reload_refused = false
			helpers.assert_eq(w.Scope.apply_magic("◆", magic_options(w)), false)
			helpers.assert_eq(World.called(w, "Config.set_magic_key"), writes, "no new key while one is owed")
			w.refuse = {}
			helpers.assert_eq(w.Scope.apply_magic("◆", magic_options(w)), true)
			helpers.assert_eq(stored_key(w), "◆")
		end)
	end)
end)
