--- tests/unit/metrics/engine/storage/test_trigger_roi_sql.lua

--- ==============================================================================
--- MODULE: Trigger ROI SQL Admission
--- DESCRIPTION:
--- Exercises the real event dispatcher and JSON failure boundary. The common
--- catalogue corpus separately executes these statements on real SQLite.
--- ==============================================================================

local helpers = require("tests.helpers")
local Queries = require("metrics.engine.queries")
local Json = require("core.text.engine.json")

helpers.describe("rows a vault seals (vault-history)", function()
	helpers.it("(vault-history) seals the texts of a hotstring, a candidate and a prediction, never their numbers", function()
		helpers.with_stub_scope({ "metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.text_cipher",
			"core.logger.engine.logger" }, function()
			local Vault = require("metrics.engine.privacy.vault_codec")
			local state = "unlocked"
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["metrics.engine.privacy.text_cipher"] = {
				is_enabled = function() return state == "unlocked" end, is_sealing = function() return state == "unlocked" end, vault_state = function() return state end,
				encrypt = function(_, _, value)
					if state ~= "unlocked" then return value end
					return Vault.MARKER .. ":" .. value:reverse()
				end,
			}
			local writer = helpers.load_with_stubs("metrics.engine.journal.sqlite_writer")
			local events = {
				{ type = "hotstring", trigger = "zq-one", replacement = "zq-two", net_saved_chars = 42 },
				{ type = "new_trigger_candidate", word = "zq-word", occurrences = 5 },
				{ type = "llm_accepted", context = "zq-context", deleted_text = "zq-three", deletes = 42 },
			}
			for _, event in ipairs(events) do
				event.app, event.timestamp = "Editor", "2026-11-07 10:00:00.000"
				local sql = writer.build_inserts(event)
				helpers.assert_eq(#sql, 1, event.type)
				helpers.assert_nil(sql[1]:find("zq-", 1, true), sql[1])
				helpers.assert_true(sql[1]:find(Vault.MARKER, 1, true) ~= nil)
				if event.type ~= "new_trigger_candidate" then helpers.assert_true(sql[1]:find("42", 1, true) ~= nil) end
			end
			for _, closed in ipairs({ "locked", "absent" }) do
				state = closed
				helpers.assert_true(writer.build_inserts(events[1])[1]:find("zq-one", 1, true) ~= nil, "no row is lost")
			end
		end)
	end)
end)

helpers.describe("trigger ROI SQLite events", function()
	helpers.it("routes each ROI event with the exact Windows metadata fields", function()
		helpers.with_stub_scope({ "metrics.engine.journal.sqlite_writer", "core.logger.engine.logger", "hs.json" }, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			local writer = helpers.load_with_stubs("metrics.engine.journal.sqlite_writer")
			local json = require("hs.json")
			local original_encode = json.encode
			local okay, failure = xpcall(function()
				json.encode = Json.encode
				local events = {
					{ type = "roi_snapshot", session_saved = 20, session_fired = 10 },
					{ type = "new_trigger_candidate", word = "d'apostrophe\r\n\0é", occurrences = 5 },
					{ type = "trigger_halflife", trigger = "public", days_since_use = 30.2 },
				}
				for index, event in ipairs(events) do
					event.app, event.timestamp = "Editor's app", "2026-11-07 10:00:00.000"
					local meta = {}
					for key, value in pairs(event) do
						if key ~= "type" and key ~= "timestamp" and key ~= "app" then meta[key] = value end
					end
					local encoded = Json.encode(meta)
					helpers.assert_eq(Json.decode(encoded), meta)
					-- Stored in UTC with the offset in force then (KMD-1).
					local utc, offset = require("metrics.engine.local_time").from_local(event.timestamp,
						require("core.timing.host_zone"))
					local expected = Queries.render("events.roi", "native", {
						device_id = "nil", id = index, ts = utc, date = "2026-11-07",
						kind = event.type, app = event.app, meta_json = encoded, utc_offset_min = offset,
					})
					helpers.assert_eq(writer.build_inserts(event), { expected })
				end
				json.encode = function() return nil end
				helpers.assert_eq(pcall(writer.build_inserts, events[1]), false,
					"a failed JSON encoding must not acknowledge or omit the ROI payload")
			end, debug.traceback)
			json.encode = original_encode
			if not okay then error(failure, 0) end
		end)
	end)
end)
