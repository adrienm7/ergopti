--- tests/unit/core/network/adapters/curl_client/test_curl_client_plain_get_handle_leak.lua

--- ==============================================================================
--- MODULE: Plain GET Whose Handle Allocation Raises
--- DESCRIPTION:
--- A raise from the second or a later native allocation lost the handles allocated
--- before it: none of them was ever closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

helpers.describe("curl client: plain GET allocation that raises", function()
	for _, case in ipairs({ { "new_pipe", 2 }, { "new_pipe", 3 }, { "new_timer", 1 } }) do
		helpers.it("curl-plain-get-leak: " .. case[1] .. " " .. case[2], function()
			local client, state = Ports.client({ hook = Ports.refuse(case[1], "throw", case[2]) })
			helpers.assert_eq(client.get("https://api.example/", {}, {}, function() end), false)
			for index, handle in ipairs(state.handles) do helpers.assert_true(handle.closing, "handle " .. index .. " is given back") end
		end)
	end
end)
