--- tests/unit/metrics/engine/privacy/test_wifi_change_event.lua

--- ==============================================================================
--- MODULE: Wi-Fi Change Event (macOS)
--- DESCRIPTION:
--- The name of a network says where the user is (home, a client, a hospital):
--- the metrics keep its hash and the log neither.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME, HASH = "Clinique du Parc", string.rep("a1", 32)
local OWNED = {
	"core.crypto.crypto", "core.logger.engine.logger", "core.network.adapters.info",
	"metrics.adapters.topology_watcher", "metrics.engine.journal.log_manager", "metrics.engine.system.watchers",
}

helpers.describe("the Wi-Fi change event (network-names)", function()
	helpers.it("(network-names) keeps the hash of a network and never its name", function()
		helpers.with_stub_scope(OWNED, function()
			local network, changed, events, lines = NAME, nil, {}, {}
			local function record(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
			package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function() return record end })
			package.loaded["core.crypto.crypto"] = {
				sha256 = function(text) return text == NAME and HASH or "" end,
			}
			package.loaded["metrics.engine.journal.log_manager"] = {
				log_system_event = function(kind, fields) events[#events + 1] = { kind, fields } end,
			}
			package.loaded["metrics.adapters.topology_watcher"] = setmetatable({}, { __index = function()
				return function() return true end
			end })
			local watcher = { start = function(self) return self end, stop = function(self) return self end }
			local watchers = helpers.load_with_stubs("metrics.engine.system.watchers", { wifi = {
				currentNetwork = function() return network end,
				watcher = { new = function(callback)
					changed = callback
					return watcher
				end },
			}, battery = {}, spaces = {}, audiodevice = {} })
			helpers.assert_eq(watchers.init({ is_enabled = true }, function() return false end), true)
			helpers.assert_eq(watchers.init_hardware_watchers(), true, table.concat(lines, "\n"))
			changed()
			network = nil
			changed()
			watchers.stop_hardware_watchers()
			helpers.assert_eq(events, { { "wifi_change", { ssid_hash = HASH } }, { "wifi_change", {} } },
				"both changes are counted, the second without a readable network")
			local log = table.concat(lines, "\n")
			helpers.assert_true(log:find("Wi-Fi changed", 1, true) ~= nil, "the change is in the log")
			helpers.assert_nil(log:find(NAME, 1, true), "the log names no network")
			helpers.assert_nil(log:find(HASH, 1, true), "nor carries its hash")
		end)
	end)
end)
