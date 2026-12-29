--- _shared/tests/lua/settings/cleanup_session_contract.lua

--- Exercises the real cleanup engine through the shared page-session contract.
local M = {}

function M.register(helpers)
	local Session = require("settings.engine.migration.cleanup_session")
	local Engine = require("settings.engine.migration.unused_keys")
	local Codec = require("core.text.engine.toml_codec")
	local function fixture(count)
		local lines = { '[script]', 'locale = "en"', '[obsolete]' }
		for index = 1, count do lines[#lines + 1] = "setting_" .. index .. ' = "old"' end
		local path, source = "/trusted/config.toml", table.concat(lines, "\n") .. "\n"
		local context = { files = { [path] = source }, backups = 0, writes = 0, reads = 0 }
		local options = {
			path = path, stamp = "20260928_120000",
			collect = function(_, mark) mark("script", "locale") end,
			read = function(target)
				context.reads = context.reads + 1
				return context.files[target], context.files[target] and "ok" or "absent"
			end,
			create_backup = function(target, content)
				context.backups = context.backups + 1
				if context.on_backup then context.on_backup() end
				if context.refuse_backup or context.files[target] then return false, "backup refused" end
				context.files[target] = content
				return true
			end,
			publish = function(target, content, expected)
				helpers.assert_eq(target, path)
				helpers.assert_eq(expected.content, context.files[path])
				context.writes = context.writes + 1
				context.files[target] = content
				return true
			end,
		}
		return Session.new(options), context, options, source
	end

	--- A session over two files, the second named as a companion.
	--- @param main string The main file's text.
	--- @param companion string The companion's text.
	--- @return table session
	--- @return table context `{ files, refused }`: a refused path is never published.
	--- @return table options
	local function two_files(main, companion)
		local context = { files = { ["/cfg/config.toml"] = main, ["/cfg/tap_hold.toml"] = companion }, refused = {} }
		local function target(path)
			return {
				path = path, stamp = "20261229_120000",
				collect = function(_, mark) mark("kept") end,
				read = function(name) return context.files[name], context.files[name] and "ok" or "absent" end,
				create_backup = function(name, content) context.files[name] = content; return true end,
				publish = function(name, content)
					if context.refused[name] then return false, "refused" end
					context.files[name] = content
					return true
				end,
			}
		end
		local options = target("/cfg/config.toml")
		options.companions = { target("/cfg/tap_hold.toml") }
		return Session.new(options), context, options
	end

	helpers.describe("cleanup session over companion files", function()
		local KEPT, STALE = "[kept]\nvalue = 1\n", "[kept]\nvalue = 1\n[old]\nvalue = 2\n"
		helpers.it("lists both files, then cleans each one with its own exact backup", function()
			local session, context = two_files(STALE, STALE)
			local preview = session:handle("ready")
			helpers.assert_eq(preview.path, "/cfg/config.toml\n/cfg/tap_hold.toml")
			helpers.assert_eq(#preview.keys, 2)
			local result = session:handle({ action = "clean", session = preview.session })
			helpers.assert_eq({ result.status, result.removed, #result.keys }, { "removed", 2, 0 })
			local backups = {}
			for path in result.backup:gmatch("[^\n]+") do backups[#backups + 1] = path end
			helpers.assert_eq(#backups, 2)
			for index, path in ipairs({ "/cfg/config.toml", "/cfg/tap_hold.toml" }) do
				helpers.assert_eq(context.files[path], KEPT)
				helpers.assert_eq(context.files[backups[index]], STALE)
			end
		end)
		helpers.it("names only the file that has something to clean", function()
			local alone = two_files(KEPT, STALE):handle("ready")
			helpers.assert_eq({ alone.status, alone.path, #alone.keys }, { "ready", "/cfg/tap_hold.toml", 1 })
			local none = two_files(KEPT, KEPT):handle("ready")
			helpers.assert_eq({ none.status, none.path }, { "empty", "/cfg/config.toml" })
		end)
		helpers.it("a companion that cannot be judged never closes the main file's cleanup", function()
			local session, context = two_files(STALE, "[broken\n")
			local preview = session:handle("ready")
			helpers.assert_eq({ preview.status, preview.path, #preview.keys }, { "ready", "/cfg/config.toml", 1 })
			helpers.assert_eq(session:handle({ action = "clean", session = preview.session }).status, "removed")
			helpers.assert_eq(context.files["/cfg/tap_hold.toml"], "[broken\n")
		end)
		helpers.it("reports what was removed when the companion refuses, and keeps the rest listed", function()
			local session, context = two_files(STALE, STALE)
			local token = session:handle("ready").session
			context.refused["/cfg/tap_hold.toml"] = true
			local result = session:handle({ action = "clean", session = token })
			helpers.assert_eq({ result.status, result.removed, #result.keys }, { "removed", 1, 1 })
			helpers.assert_eq(result.path, "/cfg/tap_hold.toml", "the setting still listed belongs to this file")
			helpers.assert_eq(context.files["/cfg/tap_hold.toml"], STALE)
			helpers.assert_eq(session:handle({ action = "clean", session = token }), nil, "a refresh comes first")
			context.refused = {}
			helpers.assert_eq(#session:handle({ action = "refresh", session = token }).keys, 1)
			helpers.assert_eq(session:handle({ action = "clean", session = token }).removed, 1)
			helpers.assert_eq(context.files["/cfg/tap_hold.toml"], KEPT)
		end)
		helpers.it("touches no companion once the main file refuses", function()
			local session, context = two_files(STALE, STALE)
			local token = session:handle("ready").session
			context.files["/cfg/config.toml"] = STALE .. "added = 3\n"
			local result = session:handle({ action = "clean", session = token })
			helpers.assert_eq(result.status, "changed")
			helpers.assert_eq(context.files["/cfg/tap_hold.toml"], STALE)
		end)
	end)

	helpers.describe("shared configuration cleanup session", function()
		helpers.it("opens without scanning and cancellation makes every later request inert", function()
			local session, context, options, source = fixture(3)
			helpers.assert_eq(context.reads, 0)
			local preview = session:handle("ready")
			session:handle({ action = "close", session = preview.session })
			helpers.assert_eq(session:handle("ready"), nil)
			helpers.assert_eq(session:handle({ action = "clean", session = preview.session }), nil)
			helpers.assert_eq(context.files[options.path], source)
			helpers.assert_eq(context.backups, 0)
			helpers.assert_eq(context.writes, 0)
		end)
		helpers.it("exposes all eighty rows and refuses a changed source before creating any backup", function()
			local session, context, options, source = fixture(80)
			local preview = session:handle("ready")
			helpers.assert_eq(preview.status, "ready")
			helpers.assert_eq(#preview.keys, 80)
			context.files[options.path] = source .. 'added_later = true\n'
			local result = session:handle({ action = "clean", session = preview.session })
			helpers.assert_eq(result.status, "changed")
			helpers.assert_eq(context.backups, 0)
			helpers.assert_eq(context.writes, 0)
		end)
		helpers.it("requires refresh after a change, then publishes one cleanup and an exact backup", function()
			local session, context, options, source = fixture(80)
			local token = session:handle("ready").session
			context.files[options.path] = source .. 'added_later = true\n'
			local changed_source = context.files[options.path]
			session:handle({ action = "clean", session = token })
			helpers.assert_eq(session:handle({ action = "clean", session = token }), nil)
			helpers.assert_eq(#session:handle({ action = "refresh", session = token }).keys, 81)
			local result = session:handle({ action = "clean", session = token })
			helpers.assert_eq(result.status, "removed")
			helpers.assert_eq(result.removed, 81)
			helpers.assert_eq(#result.keys, 0)
			helpers.assert_eq(context.files[result.backup], changed_source)
			helpers.assert_eq(Codec.decode(context.files[options.path]).script.locale, "en")
			helpers.assert_eq(session:handle({ action = "clean", session = token }), nil)
			helpers.assert_eq(context.writes, 1)
			helpers.assert_eq(context.backups, 1)
		end)
		helpers.it("ignores a stale token and never adopts browser supplied paths or deletion targets", function()
			local session, context, options = fixture(3)
			local token = session:handle("ready").session
			helpers.assert_eq(session:handle({ action = "clean", session = token .. "old" }), nil)
			helpers.assert_eq(context.writes, 0)
			local result = session:handle({ action = "clean", session = token, path = "/forged/config.toml",
				keys = { { section = "script", key = "locale" } } })
			helpers.assert_eq(result.removed, 3)
			helpers.assert_eq(context.files["/forged/config.toml"], nil)
			helpers.assert_eq(Codec.decode(context.files[options.path]).script.locale, "en")
		end)
		helpers.it("reports a failed backup and leaves the exact original source unchanged", function()
			local session, context, options, source = fixture(3)
			context.refuse_backup = true
			local token = session:handle("ready").session
			local result = session:handle({ action = "clean", session = token })
			helpers.assert_eq(result.status, "failed")
			helpers.assert_eq(result.reason_key, "dialog.unused_keys.reason.backup")
			helpers.assert_eq(context.files[options.path], source)
			helpers.assert_eq(context.writes, 0)
		end)
		helpers.it("refuses a reentrant clean while the first transaction owns publication", function()
			local session, context = fixture(3)
			local token = session:handle("ready").session
			local attempted = false
			context.on_backup = function()
				attempted = true
				helpers.assert_eq(session:handle({ action = "clean", session = token }), nil)
			end
			helpers.assert_eq(session:handle({ action = "clean", session = token }).status, "removed")
			helpers.assert_eq(attempted, true)
			helpers.assert_eq(context.writes, 1)
		end)
		helpers.it("returns a failed page state when scanning raises", function()
			local session, _, options = fixture(3)
			options.collect = function() error("reader unavailable") end
			local ok, state = pcall(session.handle, session, "ready")
			helpers.assert_eq(ok, true)
			helpers.assert_eq(state.status, "failed")
		end)
		helpers.it("returns a failed page state when the cleanup engine raises", function()
			local session = fixture(3)
			local token, original = session:handle("ready").session, Engine.remove
			Engine.remove = function() error("unexpected removal failure") end
			local ok, state = pcall(session.handle, session, { action = "clean", session = token })
			Engine.remove = original
			helpers.assert_eq(ok, true)
			helpers.assert_eq(state.status, "failed")
		end)
		helpers.it("keeps the published result truthful when preference adoption raises", function()
			local session, context, options, source = fixture(3)
			options.on_removed = function() error("baseline adoption unavailable") end
			local token = session:handle("ready").session
			local result = session:handle({ action = "clean", session = token })
			helpers.assert_eq(result.status, "removed", "publication succeeded before adoption failed")
			helpers.assert_eq(context.writes, 1)
			helpers.assert_eq(context.files[result.backup], source)
			helpers.assert_eq(Codec.decode(context.files[options.path]).obsolete, nil)
		end)
	end)
end

return M
