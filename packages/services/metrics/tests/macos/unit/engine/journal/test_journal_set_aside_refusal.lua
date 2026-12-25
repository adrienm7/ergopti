--- tests/unit/metrics/engine/journal/test_journal_set_aside_refusal.lua

--- ==============================================================================
--- MODULE: Regression - a refused give-back must not stop the journal
--- DESCRIPTION:
--- Rows set aside go back to today.log when the vault opens. When that one write
--- is refused (full disk, unreachable share), the journal must work again once
--- the disk does: new rows accepted, and the set-aside row back exactly once.
---
--- FEATURES & RATIONALE:
--- 1. Real journal and set-aside files; only the refused write is injected.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = { "metrics.engine.journal.rotation", "metrics.engine.journal.set_aside",
	"metrics.engine.privacy.text_cipher", "core.logger.engine.logger", "hs.fs", "hs.json", "hs.sqlite3",
	"hs.timer" }

local KEPT = '{"type":"shortcut","timestamp":"2026-03-04 10:00:00.000","key":"kept"}\n'

helpers.describe("journal after a refused give-back", function()
	helpers.it("accepts new rows again and returns the kept row once", function()
		helpers.with_stub_scope(SLOTS, function()
			helpers.load_with_stubs("core.logger.engine.logger")
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			for _, name in ipairs({ "fs", "json", "sqlite3", "timer" }) do package.loaded["hs." .. name] = _G.hs[name] end
			package.loaded["metrics.engine.privacy.text_cipher"] = {
				is_enabled = function() return true end, is_sealing = function() return false end,
				is_waiting = function() return false end, vault_state = function() return "unlocked" end,
				encrypt = function(_, _, text) return text end, decrypt = function(text) return text end,
			}
			local path = os.tmpname()
			local aside = assert(io.open(path .. ".sealed", "wb"))
			assert(aside:write(KEPT))
			assert(aside:close())
			local rotation = require("metrics.engine.journal.rotation")
			rotation.init({ paths = { today_log_path = path }, state = {}, recovery_turn_bytes = 65536 })
			local methods = getmetatable(io.stdout).__index
			local real_write = methods.write
			local ok, failure = xpcall(function()
				methods.write = function() return nil, "disk full" end
				rotation.read_new_entries()
				methods.write = real_write
				helpers.assert_eq(rotation.append_log({ type = "shortcut", key = "new" }), true,
					"a row typed after the disk recovers must be accepted")
				local keys = {}
				for index, item in ipairs((rotation.read_new_entries())) do keys[index] = item.entry.key end
				table.sort(keys)
				helpers.assert_eq(keys, { "kept", "new" })
			end, debug.traceback)
			methods.write = real_write
			os.remove(path)
			os.remove(path .. ".sealed")
			if not ok then error(failure, 0) end
		end)
	end)
end)
