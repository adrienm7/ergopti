--- tests/hardware/updater/release_json_admission.lua

-- Owned HTTPS, cache routing and installed-version metadata are controlled.
-- Public updater checks, JSON parsing, curl, files and handle settlement are native.
local uv = require("luv")
local root = assert(os.getenv("UPDATER_ARRAY_ROOT"))
local origin = assert(os.getenv("UPDATER_ARRAY_ORIGIN"))
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local Paths = require("settings.engine.paths")
Paths.home = function() return root end
local M = require("updater.engine.manager")
-- A checkout's "local" version deliberately skips canonical asset admission.
M.current_version = function() return "1.0.0" end
M.release_api_url = function() return origin .. "/releases?per_page=100" end
-- Assets are admitted only under the release page's own /download/<tag>/ path (UPX-002).
M.releases_page_url = function() return origin .. "/releases" end
local native_get, receipt = M._http_client.get
M._http_client.get = function(url, headers, options, callback)
	return native_get(url, headers, options, function(result)
		receipt = result
		callback(result)
	end)
end
local native_spawn, exits = uv.spawn, {}
uv.spawn = function(command, options, callback)
	assert(command == "curl", "only the HTTP transport may start a child")
	for _, argument in ipairs(options.args) do
		assert(argument ~= "--insecure" and argument ~= "-k", "TLS verification stays enabled")
	end
	return native_spawn(command, options, function(code, signal)
		exits[#exits + 1] = { code = code, signal = signal }
		callback(code, signal)
	end)
end
local failures = 0
for index = 1, 34 do
	local metadata_file = assert(io.open(root .. "/expected-" .. index .. ".json", "rb"))
	local metadata = assert(require("core.text.engine.json").decode(metadata_file:read("*a")))
	assert(metadata_file:close())
	local answer, calls
	assert(M.check_for_updates("main", function(available, release, err, result)
		answer = { available = available, release = release, error = err, result = result }
		calls = (calls or 0) + 1
	end))
	uv.run()
	assert(answer and calls == 1 and not uv.loop_alive(), "one callback after native handle settlement")
	local file = assert(io.open(root .. "/response-" .. index .. ".json", "rb"))
	local expected = file:read("*a")
	assert(file:close())
	assert(receipt.ok and receipt.status == 200 and receipt.body == expected, "complete independently written JSON bytes")
	assert(exits[index].code == 0 and exits[index].signal == 0, "a completed native curl response")
	local good
	if metadata.error then
		good = answer.available == false and answer.result.state == "error"
			and answer.result.reason_key == "updater.parse_failed" and answer.error ~= nil
	else
		good = answer.available == true and answer.release and answer.release.tag == metadata.tag
			and answer.result.state == "available" and answer.error == nil
			and answer.release.download_url == origin .. "/releases/download/" .. answer.release.tag .. "/" .. M.LINUX_ASSET_NAME
			and answer.release.checksum_url == origin .. "/releases/download/" .. answer.release.tag .. "/" .. M.LINUX_CHECKSUM_ASSET_NAME
			and M.get_cached_release() == answer.release
	end
	if not good then failures = failures + 1 end
	print((good and "PASS " or "FAIL ") .. "public updater release-array case=" .. index
		.. " label=" .. metadata.label .. " tag=" .. tostring(answer.release and answer.release.tag) .. " state=" .. tostring(answer.result.state) .. " reason=" .. tostring(answer.result.reason_key))
end
print("Native public updater release JSON admission: 34 checks, " .. failures .. " failures")
os.exit(failures == 0 and 0 or 1)
