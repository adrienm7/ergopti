--- core/network/adapters/system_proxy_probe.lua
-- The application-owned child is invoked directly, without a global Lua init.
local literal_driver = os.getenv("ERGOPTI_LITERAL_DRIVER_ROOT")
if literal_driver and literal_driver ~= "" then
	local literal_shared = assert(os.getenv("ERGOPTI_LITERAL_SHARED_ROOT"), "literal shared root unavailable")
	assert(loadfile(literal_driver .. "/core/lifecycle/engine/literal_module_loader.lua"))().install(literal_driver, literal_shared, os.getenv("ERGOPTI_RUNTIME_PREFIX"), os.getenv("ERGOPTI_LITERAL_DIRECT") == "1" and "child-direct" or (os.getenv("ERGOPTI_LITERAL_DAEMON") == "1" and "daemon" or nil))
end


--- ==============================================================================
--- MODULE: Native GIO Proxy Lookup Child (Linux)
--- DESCRIPTION:
--- Reads one private destination from stdin and returns the operating system's
--- ordered proxy selection. The parent owns this blocking child, its deadline
--- and its retirement; the grabbed-keyboard process never calls GIO directly.
--- GIO/libproxy acknowledges selection, not successful PAC retrieval or
--- evaluation: a native DIRECT selection preserves that explicit limitation.
--- A caller that passes pac_check_timeout_ms gets a GNOME-configured PAC
--- evaluated here instead: GIO and libproxy 0.5 keep only the "METHOD host"
--- entries of a PAC answer ("PROXY a; DIRECT" reached the caller as `a`), so
--- the helper downloads the PAC itself (direct, bounded by that timeout) and
--- runs it in the system Duktape engine (core/network/adapters/pac_runtime.lua),
--- returning the complete ordered list. A PAC it could not download answers
--- DIRECT with pac_unavailable = "native_pac_download"; a PAC that fails to
--- evaluate is a proxy-pac-evaluation-failed refusal.
--- ==============================================================================

local shared_root = arg[1]
if type(shared_root) ~= "string" or shared_root == "" then os.exit(2) end
if literal_driver then
	assert(package.loaded["core.lifecycle.engine.literal_module_loader"]).prepend({ { shared_root .. "", ".lua" },
		{ shared_root .. "", "/init.lua" } })
else
	package.path = shared_root .. "/?.lua;" .. shared_root .. "/?/init.lua;" .. package.path
end
local Json = require("core.text.engine.json")
local TableUtil = require("core.text.engine.table_util")

-- Resolve the installed native module only from this helper's actual source.
-- The helper keeps its existing one-argument shared-root contract.
local source_info = type(debug) == "table" and type(debug.getinfo) == "function" and debug.getinfo(1, "S") or nil
local helper_source = type(source_info) == "table" and source_info.source or nil
local driver_root = type(helper_source) == "string"
	and helper_source:match("^@(/.+)/core/network/adapters/system_proxy_probe%.lua$") or nil
local ExactIdentity
if driver_root then
	if literal_driver then
		assert(package.loaded["core.lifecycle.engine.literal_module_loader"]).prepend({ { driver_root, ".lua" } })
	else
		package.path = driver_root .. "/?.lua;" .. package.path
	end
	local loaded, module = pcall(require, "core.network.engine.curl_identity")
	if loaded then ExactIdentity = module end
end
-- These exact descriptor owners remain reachable until this contained helper
-- exits. An uncertain fs_close is not retried or converted into a close ACK;
-- the parent's actual helper-exit ACK is the later kernel retirement boundary.
local identity_owner
local NativeRuntime
local PacRuntime
if driver_root then
	local loaded, module = pcall(require, "core.network.adapters.native_proxy_runtime")
	if loaded then NativeRuntime = module end
	local pac_loaded, pac_module = pcall(require, "core.network.adapters.pac_runtime")
	if pac_loaded then PacRuntime = pac_module end
end

--- Emits one machine receipt without native diagnostic text or request bytes.
--- @param receipt table
local function emit(receipt)
	io.stdout:write(Json.encode(receipt), "\n")
	io.stdout:flush()
end

--- Uses the native ABI shared with installed package capability inspection.
--- @return table|nil
local function native_backend()
	return NativeRuntime and NativeRuntime.load() or nil
end

--- Reads one bounded shared file through the regular-file owner.
--- @param relative string Path below the shared root.
--- @param limit number Largest admitted size in bytes.
--- @return string|nil bytes
local function shared_file(relative, limit)
	local _, reader = pcall(require, "core.fs.engine.regular_file_reader")
	-- A missing or foreign reader opens nothing.
	local _, file = pcall(function() return reader.open_source(shared_root .. "/" .. relative) end)
	if not file then return nil end
	local read, bytes = pcall(file.read, file, limit + 1)
	local _, closed = pcall(file.close, file)
	if not read or closed ~= true or type(bytes) ~= "string" or #bytes > limit then return nil end
	return bytes
end

--- Reads the shared proxy policy (the parent applies the same one to the receipt)
--- and the whole positive bounds a caller needs of it.
--- @param pick function policy -> table of its values by name; raising refuses.
--- @param names table Every bound that must be there.
--- @return table|nil limits
local function policy_limits(pick, names)
	local picked, limits = pcall(function()
		return pick(Json.decode(shared_file("core/network/data/proxy_policy.json", 32768)))
	end)
	if not picked then return nil end
	for _, name in ipairs(names) do
		local value = limits[name]
		if type(value) ~= "number" or value < 1 or value % 1 ~= 0 then return nil end
	end
	return limits
end

--- The bounds of a selection.
--- @return table|nil limits { max_selections, max_proxy_bytes }
local function selection_limits()
	return policy_limits(function(policy)
		return { max_selections = policy.max_selections, max_proxy_bytes = policy.max_proxy_bytes }
	end, { "max_selections", "max_proxy_bytes" })
end

--- The PAC bounds of the shared proxy policy (native_pac, redirects).
--- @return table|nil limits
local function pac_limits()
	return policy_limits(function(policy)
		return {
			max_script_bytes = policy.native_pac.max_script_bytes, max_heap_bytes = policy.native_pac.max_heap_bytes,
			max_native_queries = policy.native_pac.max_native_queries, max_output_bytes = policy.max_proxy_bytes,
			max_selections = policy.max_selections, max_redirects = policy.redirects.max_hops,
		}
	end, { "max_script_bytes", "max_heap_bytes", "max_native_queries", "max_output_bytes", "max_selections", "max_redirects" })
end

-- What curl writes after the body of a complete answer (--write-out).
local ANSWERED = "200"

--- Downloads the configured PAC once with the owned curl, without a proxy, as
--- libproxy does, following at most the policy's redirects and never from
--- https down to http. The address goes through curl's stdin config, never
--- argv. The outer helper deadline owns this process; the native loop retains
--- it until exit.
--- @param url string The PAC address of the desktop settings.
--- @param timeout_ms number Bound of the download.
--- @param limits table pac_limits().
--- @return string|nil body The response body of an HTTP 200, else nil.
local function pac_download(url, timeout_ms, limits)
	local loaded, uv = pcall(require, "luv")
	if not loaded then return nil end
	local stdin, stdout = uv.new_pipe(false), uv.new_pipe(false)
	if not stdin or not stdout then
		if stdin then uv.close(stdin) end
		if stdout then uv.close(stdout) end
		uv.run()
		return nil
	end
	local secure = url:lower():match("^https://") ~= nil
	local code, chunks, bytes = nil, {}, 0
	-- The status follows the body as three digits ("000" when none came).
	local process, pid = uv.spawn(require("settings.engine.preferences.owned_programs").resolve("curl"), {
		args = { "--disable", "--silent", "--noproxy", "*", "--location",
			"--max-redirs", tostring(limits.max_redirects), "--proto", "=http,https",
			"--proto-redir", secure and "=https" or "=http,https",
			"--max-filesize", tostring(limits.max_script_bytes),
			"--max-time", string.format("%.3f", timeout_ms / 1000),
			"--write-out", "%{http_code}", "--config", "-" },
		stdio = { stdin, stdout, nil },
	}, function(exit_code, signal)
		code = signal == 0 and exit_code
	end)
	if not process then uv.close(stdin); uv.close(stdout); uv.run(); return nil end
	uv.read_start(stdout, function(native_error, chunk)
		if native_error or not chunk then uv.close(stdout); return end
		bytes = bytes + #chunk
		if bytes > limits.max_script_bytes + #ANSWERED then
			chunks = {} -- Whatever its exit says, what it sent is not the script.
			uv.kill(pid, "sigkill")
			uv.close(stdout)
			return
		end
		chunks[#chunks + 1] = chunk
	end)
	local quoted = url:gsub("\\", "\\\\"):gsub('"', '\\"')
	uv.write(stdin, 'url = "' .. quoted .. '"\n', function() uv.close(stdin) end)
	uv.run()
	uv.close(process)
	uv.run()
	local output = table.concat(chunks)
	if code ~= 0 or output:sub(-#ANSWERED) ~= ANSWERED then return nil end
	return output:sub(1, -#ANSWERED - 1)
end

--- Evaluates the GNOME-configured PAC for one destination.
--- @param url string Destination URL.
--- @param pac_url string PAC address of the desktop settings.
--- @param timeout_ms number Bound of the PAC download.
--- @param backend string Observed resolver type.
--- @return table receipt
local function pac_lookup(url, pac_url, timeout_ms, backend)
	local limits = pac_limits()
	local helpers = limits and shared_file("core/network/data/pac_helpers.js", limits.max_script_bytes)
	local judged, PacCheck = pcall(require, "core.network.engine.pac_check")
	if not limits or not helpers or not judged or not PacRuntime then
		return { ok = false, error = "proxy-policy-unavailable", backend = backend }
	end
	local body = pac_download(pac_url, timeout_ms, limits)
	local script = body and PacCheck.decode(body)
	if not script then
		return {
			ok = true, proxies = { "direct://" }, backend = backend, acknowledgement = "native-selection",
			failure_provenance = "unavailable", pac_unavailable = "native_pac_download",
		}
	end
	local proxies, refusal = PacRuntime.evaluate(script, helpers, url, limits)
	if not proxies then return { ok = false, error = refusal, backend = backend } end
	return {
		ok = true, proxies = proxies, backend = backend, acknowledgement = "native-selection",
		failure_provenance = "unavailable",
	}
end

--- Performs the actual system lookup and frees every native result allocation.
--- @param url string
--- @return table
local function lookup(url, exclusions, pac_timeout_ms)
	local limits = selection_limits()
	if not limits then return { ok = false, error = "proxy-policy-unavailable" } end
	local native = native_backend()
	if not native then return { ok = false, error = "proxy-native-unavailable" } end
	local ffi = native.ffi
	if exclusions ~= nil then
		if type(exclusions) ~= "table" or #exclusions > 32 then return { ok = false, error = "proxy-request-invalid" } end
		-- A hole or a named key leaves an index without a name.
		for index = 1, TableUtil.count(exclusions) do
			local name = exclusions[index]
			if type(name) ~= "string" or not name:match("^[%a_][%w_]*$") then
				return { ok = false, error = "proxy-request-invalid" }
			end
			assert(ffi.C.unsetenv(name) == 0) -- Raised, it is a native failure.
		end
	end
	local resolver, backend, refusal = NativeRuntime.default_resolver(native)
	if not resolver then return { ok = false, error = refusal, backend = backend } end
	-- GProxyResolverGnome keeps only the "METHOD host" entries of a PAC answer
	-- and answers DIRECT, with no error, for a PAC it could not download (glib-
	-- networking 2.80, libproxy 0.5): a caller that asked gets the configured
	-- PAC evaluated here, complete, and is told when it could not be
	-- downloaded, so it walks the list and logs the unusable PAC as macOS and
	-- Windows do. Other backends name no PAC address this helper can read.
	if pac_timeout_ms and backend == "GProxyResolverGnome" then
		local pac_url = NativeRuntime.configured_pac_url(native)
		if pac_url then return pac_lookup(url, pac_url, pac_timeout_ms, backend) end
	end
	local error_slot = ffi.new("ErgoptiProxyError *[1]")
	local proxies = native.gio.g_proxy_resolver_lookup(resolver, url, nil, error_slot)
	local native_error = error_slot[0]
	local receipt = { ok = false, error = "proxy-lookup-failed", backend = backend }
	if not NativeRuntime.is_null(native, native_error) then
		receipt.native_error_code = tonumber(native_error.code)
		native.glib.g_error_free(native_error)
	end
	if not NativeRuntime.is_null(native, proxies) then
		local values = {}
		local valid = NativeRuntime.is_null(native, native_error)
		local index = 0
		while not NativeRuntime.is_null(native, proxies[index]) do
			local value = ffi.string(proxies[index])
			if #values >= limits.max_selections or #value > limits.max_proxy_bytes or value:find("[%z\r\n]") then
				valid = false
				break
			end
			values[#values + 1] = value
			index = index + 1
		end
		native.glib.g_strfreev(proxies)
		if valid and #values > 0 then
			receipt = {
				ok = true, proxies = values, backend = backend,
				acknowledgement = "native-selection",
				failure_provenance = "unavailable",
			}
		end
	end
	return receipt
end

--- Converts a native image stat to one bounded safe-integer receipt.
--- @param stat table|nil
--- @return table|nil
local function image_identity(stat)
	if type(stat) ~= "table" or type(stat.mtime) ~= "table" or type(stat.ctime) ~= "table" then return nil end
	local identity = {
		device = stat.dev, inode = stat.ino, size = stat.size,
		mtime_sec = stat.mtime.sec, mtime_nsec = stat.mtime.nsec,
		ctime_sec = stat.ctime.sec, ctime_nsec = stat.ctime.nsec,
	}
	for _, name in ipairs({ "device", "inode", "size", "mtime_sec", "mtime_nsec", "ctime_sec", "ctime_nsec" }) do
		local value = identity[name]
		if type(value) ~= "number" or value < 0 or value > 9007199254740991 or value % 1 ~= 0 then return nil end
	end
	if identity.mtime_nsec >= 1000000000 or identity.ctime_nsec >= 1000000000 then return nil end
	return identity
end

--- Matches the live owned image and planned path without claiming immutability.
--- @param uv table
--- @param image string
--- @param executable string
--- @return table|nil
local function observed_identity(uv, image, executable)
	local called, live, native_error, native_status = pcall(uv.fs_stat, image)
	if not called or native_error ~= nil or native_status ~= nil then return nil end
	live = image_identity(live)
	local planned, stat, stat_error, stat_status = pcall(uv.fs_stat, executable)
	if not planned or stat_error ~= nil or stat_status ~= nil then return nil end
	stat = image_identity(stat)
	if not live or not stat then return nil end
	for name, value in pairs(live) do if stat[name] ~= value then return nil end end
	return live
end

--- Observes the actual curl executable's version in an owned shell-free child.
--- The outer helper deadline owns this process group. The native event loop
--- retains the child until exit and its captured pipes/handles have closed.
--- @return table|nil capabilities Nothing is claimed for a curl it could not observe.
local function curl_capabilities()
	local uv = require("luv")
	local stdout, stderr = uv.new_pipe(false), uv.new_pipe(false)
	if not stdout or not stderr then
		if stdout then uv.close(stdout) end
		if stderr then uv.close(stderr) end
		uv.run()
		return nil
	end
	local output, bytes, code, exited = "", 0, nil, false
	local process, pid
	local function close(handle)
		if handle and not uv.is_closing(handle) then uv.close(handle) end
	end
	local function refuse()
		if pid and not exited then uv.kill(pid, "sigkill") end
		close(stdout)
		close(stderr)
	end
	-- The private runtime's curl, the one every request runs (settings/engine/preferences/owned_programs.lua).
	-- resolve(), not path(): stdout is this helper's receipt, and path() logs the
	-- source-run mode through a shim whose fallback prints to stdout here.
	process, pid = uv.spawn(require("settings.engine.preferences.owned_programs").resolve("curl"), {
		args = { "--disable", "--version" }, stdio = { nil, stdout, stderr },
	}, function(exit_code, signal)
		exited, code = true, signal == 0 and exit_code
		close(process)
	end)
	if not process or not pid then close(stdout); close(stderr); uv.run(); return nil end
	-- Observe the owned version child's actual native image, never a PATH guess.
	-- Wrapper interpreters/deleted images cannot admit new write-out features.
	local executable, executable_identity, executable_identity_exact
	local observed, value, native_error, native_status = pcall(uv.fs_readlink, "/proc/" .. tostring(pid) .. "/exe")
	if observed and native_error == nil and native_status == nil and type(value) == "string" and #value <= 4096
		and value:sub(1, 1) == "/" and value:match("/curl$") and not value:find("[%z\r\n]") then
		executable_identity = observed_identity(uv, "/proc/" .. tostring(pid) .. "/exe", value)
		if executable_identity then executable = value end
	end
	if not executable_identity and ExactIdentity then
		identity_owner = ExactIdentity.new(uv)
		local exact, planned = identity_owner:observe_owned_child(pid)
		if exact and identity_owner:is_settled() then
			executable_identity_exact, executable = exact, planned
		end
	end
	for _, stream in ipairs({ { stdout, true }, { stderr, false } }) do
		local pipe = stream[1]
		local is_output = stream[2]
		local accepted, err = uv.read_start(pipe, function(native_error, chunk)
			if native_error then refuse(); return end
			if not chunk then close(pipe); return end
			bytes = bytes + #chunk
			if bytes > 8192 then refuse(); return end
			if is_output then output = output .. chunk end
		end)
		if accepted == nil or accepted == false or err ~= nil then refuse() end
	end
	uv.run()
	local major, minor, patch = output:match("^curl (%d+)%.(%d+)%.(%d+) ")
	if code ~= 0 or not major then return nil end
	major, minor, patch = tonumber(major), tonumber(minor), tonumber(patch)
	return {
		version = string.format("%d.%d.%d", major, minor, patch),
		proxy_used = executable ~= nil and (major > 8 or (major == 8 and minor >= 7)),
		-- A curl that can answer a Negotiate (Kerberos) proxy challenge with the
		-- session's ticket, as Windows' WinHTTP does with the signed-in user
		-- (NET-002); a build without GSS-API would refuse the option outright.
		proxy_negotiate = output:match("\nFeatures:[^\n]*%f[%w]SPNEGO%f[%W]") ~= nil
			or output:match("\nFeatures:[^\n]*%f[%w]GSS%-API%f[%W]") ~= nil
			or output:match("\nFeatures:[^\n]*%f[%w]Kerberos%f[%W]") ~= nil,
		executable = executable,
		executable_observation = executable and "owned-child" or nil,
		executable_identity = executable and executable_identity or nil,
		executable_identity_exact = executable and executable_identity_exact or nil,
	}
end

-- Bounded stdin keeps the destination and any signed query out of argv, logs
-- and temporary files. The HTTP owner admits schemes before this native seam.
local bytes = io.stdin:read(65537)
local decoded, request = pcall(Json.decode, bytes)
if not decoded or type(request) ~= "table" or type(request.url) ~= "string"
	or request.url == "" or #bytes > 65536 or request.url:find("[%z\r\n]") then
	emit({ ok = false, error = "proxy-request-invalid" })
	os.exit(0)
end
-- A caller that passes pac_check_timeout_ms bounds the PAC download with it;
-- the parent adapter admits it against timings adapters.proxy_pac_download_max_ms.
local pac_check_ms = request.pac_check_timeout_ms
if pac_check_ms ~= nil and (type(pac_check_ms) ~= "number" or pac_check_ms < 1 or pac_check_ms % 1 ~= 0) then
	emit({ ok = false, error = "proxy-request-invalid" })
	os.exit(0)
end
local succeeded, receipt = pcall(lookup, request.url, request.environment_exclusions, pac_check_ms)
if succeeded and request.probe_curl == true then
	local probed, capabilities = pcall(curl_capabilities)
	receipt.curl_capabilities = probed and capabilities or { proxy_used = false }
end
emit(succeeded and receipt or { ok = false, error = "proxy-native-failed" })
