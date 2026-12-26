--- tests/unit/apps/test_encryptor_write_close.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Private Write Failures
--- DESCRIPTION:
--- A small write to a full disk succeeds and only the close reports it: the
--- conversion must then refuse, never publish an output built from a private
--- file that was not written.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local quote = require("core.text.engine.utils_core").shell_quote

--- Runs the body with the close of one private file reporting a full disk.
local function with_failing_close(name, body)
	local open = io.open
	io.open = function(path, mode)
		local file, detail = open(path, mode)
		if not file or not (mode or ""):find("w", 1, true) or path:match("[^/]*$") ~= name then return file, detail end
		return {
			write = function(_, bytes) return file:write(bytes) end,
			close = function()
				file:close()
				return nil, "No space left on device"
			end,
		}
	end
	local ok, err = pcall(body)
	io.open = open
	if not ok then error(err, 0) end
end

helpers.describe("Linux Encryptor private writes (encryptor-write-close)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end

	helpers.it("refuses the conversion and publishes nothing", function()
		local pipe = assert(io.popen("mktemp -d"))
		local dir = pipe:read("*l")
		pipe:close()
		local source = assert(io.open(dir .. "/plain", "wb"))
		source:write("secret")
		source:close()
		local ok, reason
		with_failing_close("password", function()
			ok, reason = Core.convert(Core.load_format(), "encrypt", dir .. "/plain", dir .. "/out", "pass word", "openssl")
		end)
		local published = io.open(dir .. "/out", "rb")
		if published then published:close() end
		os.execute("rm -rf " .. quote(dir))
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "No space left on device")
		helpers.assert_eq(published, nil)
	end)
end)
