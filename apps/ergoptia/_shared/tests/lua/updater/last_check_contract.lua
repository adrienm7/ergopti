--- _shared/tests/lua/updater/last_check_contract.lua

--- ==============================================================================
--- MODULE: About Last-Check Row Contract
--- DESCRIPTION:
--- Replays _shared/updater/data/last_check_vectors.json against the shared
--- formatters: the row that says when the automatic check last ran, and the
--- release named on the version row. The Windows port replays the same file.
--- ==============================================================================

--- @param helpers table Driver test API.
--- @param read_json function (path below _shared) -> decoded table.
return function(helpers, read_json)
	helpers.describe("shared About last-check row (last-check-row)", function()
		local data = read_json("updater/data/last_check_vectors.json")
		local function translate(key) return assert(data.templates[key], key) end

		helpers.it("formats every shared vector", function()
			local LastCheck = require("updater.engine.last_check")
			helpers.assert_true(#data.last_check >= 4)
			for _, vector in ipairs(data.last_check) do
				helpers.assert_eq(LastCheck.format(vector.record, function(at)
					helpers.assert_eq(at, vector.record.last_check_at)
					return vector.time
				end, translate), vector.expected, vector.id)
			end
			helpers.assert_eq(LastCheck.format(nil, nil, translate), "N", "an unreadable record")
		end)

		helpers.it("names the release a check found on the version row", function()
			local VersionLabel = require("updater.engine.version_label")
			for _, vector in ipairs(data.pending) do
				helpers.assert_eq(VersionLabel.with_pending(vector.label, vector.tag, translate), vector.expected, vector.id)
			end
			helpers.assert_eq(VersionLabel.with_pending("V", nil, translate), "V")
		end)
	end)
end
