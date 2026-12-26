--- tests/unit/diagnostics/engine/field_check/test_local_servers_and_icon_values.lua

--- ==============================================================================
--- MODULE: Local Server Values And Engine Icon Names
--- DESCRIPTION:
--- A server that answers is counted and worth its own word, and an icon named
--- with its extension by either bundle is the same icon.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Servers = require("diagnostics.engine.field_check.local_servers")
local Icon = require("diagnostics.engine.field_check.engine_icon")

local function values(check, ports)
	local report = Report.new_report("check")
	check(ports, report, function() end)
	local found = {}
	for _, step in ipairs(report.result().steps) do found[step.id] = step.state .. ":" .. tostring(step.value) end
	return found
end

helpers.describe("local servers check: a server that answers", function()
	helpers.it("says up, counts it and counts no other", function()
		local found = values(Servers.local_servers, {
			local_server_catalogue = function()
				return { order = { "a", "b" }, discovery = { a = {}, b = {} }, published = true }
			end,
			local_servers_detect = function(done)
				done({ { id = "a", status = "up", models = { 1, 2 } }, { id = "b", status = "down" } })
			end,
		})
		helpers.assert_eq(found.server_a, "info:up:2")
		helpers.assert_eq(found.server_b, "info:down")
		helpers.assert_eq(found.servers_found, "info:1")
	end)
end)

helpers.describe("engine icon check: names with an extension", function()
	helpers.it("matches an app that writes the extension with an engine that does not", function()
		local found = values(Icon.engine_icon, { engine_icon_facts = function()
			return { embedded = true, readable = true, icon_file = "Icon", app_icon_file = "Icon.icns", icns_present = true }
		end })
		helpers.assert_eq(found.engine_icon_file, "pass:Icon")
	end)
end)
