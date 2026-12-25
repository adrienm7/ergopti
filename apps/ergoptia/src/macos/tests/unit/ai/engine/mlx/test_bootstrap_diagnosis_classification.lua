--- tests/unit/ai/engine/mlx/test_bootstrap_diagnosis_classification.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Diagnosis Classification
--- DESCRIPTION:
--- Feeds the classifier the lines uv, Python, macOS and the installer print, one
--- proof at a time, then the mixes that once named the wrong cause: a network
--- closing message over a real one, and a filter's refusal read as a file
--- permission.
--- ==============================================================================

local helpers = require("tests.helpers")
local Diagnosis = require("ai.engine.local_servers.mlx_bootstrap_diagnosis")

-- One line for each proof; none carries a second proof of its own kind.
local PROOFS = {
	{ "foreign_path", false, {
		"[MLX] ERROR: Refusing to remove '/Users/u/mlx-venv': not created by the installer.",
	} },
	{ "developer_tools", true, {
		"xcode-select: note: No developer tools were found, requesting install.",
		"The git command requires the Command Line Developer Tools.",
		"xcrun: fatal: Invalid active developer path (/Library/Developer/CommandLineTools)",
		"xcrun: error: unable to find utility \"clang\"",
	} },
	{ "unsupported", false, {
		"hint: mlx has no wheel for the current platform",
		"hint: mlx only has wheels for macosx_14_0_arm64",
		"/bin/sh: python3: Bad CPU type in executable",
		"tried: 'core.so' (have 'arm64', need 'x86_64': Incompatible architecture)",
		"tried: 'core.so' (Mach-O file, but is an incompatible file)",
	} },
	{ "gatekeeper", true, {
		"core.so: Library load disallowed by system policy",
		"core.so not valid for use in process: mapping process has no signature",
		"code signature invalid for core.so",
		"xattr: com.apple.quarantine is set",
		"Gatekeeper rejected core.so",
	} },
	{ "permission", true, {
		"touch: cache: Permission denied",
		"rm: cache: Operation not permitted",
		"failed to open cache (OS error 13)",
		"failed to open cache (OS error 1)",
		"PermissionError: [Errno 13] cache",
		"PermissionError: [Errno 1] cache",
		"open: EACCES cache",
		"unlink: EPERM cache",
		"mkdir: cache: Read-only file system",
		"failed to create cache (OS error 30)",
	} },
	{ "disk_full", true, {
		"write: No space left on device",
		"failed to write wheel (OS error 28)",
		"write: Disk quota exceeded",
	} },
	{ "import_failed", true, {
		"ModuleNotFoundError: mlx_lm",
		"ImportError: cannot import name 'load'",
		"/venv/bin/python: No module named mlx_lm",
		"[MLX] the packages do not import",
	} },
	{ "python", true, {
		"error: externally-managed-environment",
		"This Python installation is externally managed",
		"error: No interpreter found for Python 3.11",
		"/venv/bin/pip: bad interpreter",
		"dyld: Library not loaded: @rpath/libpython3.11.dylib",
		"dyld: Symbol not found: _PyExc",
	} },
}

helpers.describe("MLX diagnosis: one proof", function()
	helpers.it("names each kind from every line that proves it", function()
		for _, group in ipairs(PROOFS) do
			for _, line in ipairs(group[3]) do
				local cause = Diagnosis.classify({ "Resolved 4 packages", line, "[MLX] ERROR: installation failed." }, 3)
				helpers.assert_eq(cause.kind, group[1], line)
				helpers.assert_eq(cause.line, line)
				helpers.assert_eq(cause.repairable, group[2], line)
				helpers.assert_eq(cause.exit_code, 3)
			end
		end
	end)

	helpers.it("prefers the most specific kind, in whatever order the lines came", function()
		for first = 1, #PROOFS - 1 do
			local specific, general = PROOFS[first], PROOFS[first + 1]
			helpers.assert_eq(Diagnosis.classify({ specific[3][1], general[3][1] }).kind, specific[1])
			helpers.assert_eq(Diagnosis.classify({ general[3][1], specific[3][1] }).kind, specific[1])
		end
	end)

	helpers.it("quotes the last line that proves the kind", function()
		local cause = Diagnosis.classify({ "write a: No space left on device", "write b: No space left on device", "end" })
		helpers.assert_eq(cause.line, "write b: No space left on device")
		helpers.assert_eq(Diagnosis.classify({ "EPERM only" }).line, "EPERM only")
	end)

	helpers.it("blames the Python, not a supported Mac, for a missing wheel", function()
		local lines = { "hint: mlx has no wheel for the current platform" }
		local supported = Diagnosis.classify(lines, 1, { platform_supported = true, machine = "Apple silicon" })
		helpers.assert_eq(supported.kind, "python")
		helpers.assert_eq(supported.repairable, true)
		for _, answer in ipairs({ false, 1 }) do
			local cause = Diagnosis.classify(lines, 1, { platform_supported = answer, machine = "Intel" })
			helpers.assert_eq(cause.kind, "unsupported")
			helpers.assert_eq(cause.machine, "Intel")
		end
		helpers.assert_eq(Diagnosis.classify({ "EPERM" }, 1, { platform_supported = true }).kind, "permission")
	end)
end)

helpers.describe("MLX diagnosis: named path", function()
	helpers.it("reads the path in each form the tools quote it", function()
		for line, path in pairs({
			["failed to open `/Users/u/a b/file`: EACCES"] = "/Users/u/a b/file",
			["PermissionError: [Errno 13] x: '/Users/u/a b'"] = "/Users/u/a b",
			["EPERM \"/Users/u/a b\" kept"] = "/Users/u/a b",
			["EPERM dlopen(/venv/core.so, 0x0002)"] = "/venv/core.so",
			["mkdir: /Users/u/a b: Permission denied"] = "/Users/u/a b",
			["mkdir: /Users/u/a:permission denied"] = "/Users/u/a",
			["rm: /Users/u/a: Operation not permitted"] = "/Users/u/a",
			["rm: /Users/u/b: operation not permitted"] = "/Users/u/b",
			["touch: /Volumes/x: Read-only file system"] = "/Volumes/x",
			["touch: /Volumes/y: read-only file system"] = "/Volumes/y",
			["touch: /Volumes/x : Read-only file system"] = "/Volumes/x",
		}) do
			local cause = Diagnosis.classify({ line })
			helpers.assert_eq(cause.kind, "permission", line)
			helpers.assert_eq(cause.path, path, line)
		end
	end)

	helpers.it("names no path when the line holds none", function()
		helpers.assert_nil(Diagnosis.classify({ "touch: cache: Permission denied" }).path)
	end)
end)

helpers.describe("MLX diagnosis: download failures", function()
	helpers.it("answers an unknown network failure for each download line, and quotes it", function()
		for _, line in ipairs({
			"curl: (35) SSL connect error", "HTTP 403 Forbidden", "HTTP/1.1 502 Bad Gateway",
			"invalid peer certificate: BadSignature", "SSL: CERTIFICATE_VERIFY_FAILED certificate verify failed",
			"tls: UnknownIssuer", "407 Proxy Authentication Required", "error: Failed to download mlx",
			"error: Failed to fetch the index", "error sending request for url", "Could not resolve host",
			"Could not connect to server", "Connection refused", "Connection reset by peer",
			"Network is unreachable", "No route to host", "tcp connect error", "operation timed out",
			"Request failed after 3 retries", "dns error",
		}) do
			local cause = Diagnosis.classify({ "Resolved", line, "stopped" }, 1)
			helpers.assert_eq(cause, { kind = "network_unknown", line = line, exit_code = 1, repairable = true }, line)
		end
	end)

	helpers.it("quotes the last of several download lines", function()
		helpers.assert_eq(Diagnosis.classify({ "dns error a", "dns error b", "stopped" }).line, "dns error b")
	end)

	helpers.it("does not read a refused connection as a file permission", function()
		local refusal = "tcp connect error: Operation not permitted (os error 1)"
		helpers.assert_eq(Diagnosis.classify({ refusal }).kind, "network_unknown")
		helpers.assert_eq(Diagnosis.classify({ "dns error", "mkdir: /cache: Permission denied" }).kind, "permission")
		helpers.assert_eq(Diagnosis.classify({ "dns error", "No space left on device" }).kind, "disk_full")
	end)
end)

helpers.describe("MLX diagnosis: nothing recognized", function()
	helpers.it("keeps the last printed line and the exit code", function()
		helpers.assert_eq(Diagnosis.classify({ "first", "last", "" }, "137"),
			{ kind = "exit", line = "last", exit_code = 137, repairable = true })
		helpers.assert_eq(Diagnosis.classify({ "only", 7 }, "signal"), { kind = "exit", line = "only", repairable = true })
	end)

	helpers.it("survives missing lines, missing context and lines of another type", function()
		helpers.assert_eq(Diagnosis.classify(nil, 2, nil), { kind = "exit", exit_code = 2, repairable = true })
		helpers.assert_eq(Diagnosis.classify("text", 2, "context"), { kind = "exit", exit_code = 2, repairable = true })
		helpers.assert_eq(Diagnosis.classify({ "EPERM", 7 }).kind, "permission")
		helpers.assert_eq(Diagnosis.classify({ "dns error", 7 }).kind, "network_unknown")
	end)
end)

helpers.describe("MLX diagnosis: typed network receipt", function()
	--- The shared contract over the canonical policy, with its calls kept.
	local function contract()
		local Failure = require("core.network.engine.failure")
		local policy
		local real = Failure.canonical_loader(helpers.shared, function(path)
			local file = assert(io.open(path, "r"))
			local text = file:read("a")
			file:close()
			policy = require("core.text.engine.json").decode(text)
			return text
		end)()
		local calls = {}
		return { classify = function(...)
			calls[#calls + 1] = table.pack(...)
			return real.classify(...)
		end }, policy, calls
	end

	--- Builds the receipt that satisfies the first rule of one cause.
	local function receipt_of(policy, cause)
		for _, rule in ipairs(policy.rules) do
			if rule.cause == cause then
				local receipt = {}
				for field, values in pairs(rule.when) do receipt[field] = values[1] end
				return receipt
			end
		end
		error("the policy has no rule for " .. cause)
	end

	helpers.it("takes the cause from the receipt and not from the lines", function()
		local network, policy, calls = contract()
		for cause, kind in pairs({ certificate = "certificate", proxy = "proxy", offline = "offline", disk = "disk_full" }) do
			local receipt = receipt_of(policy, cause)
			local result = Diagnosis.classify({ "EPERM" }, "1", { network_receipt = receipt, network_contract = network })
			helpers.assert_eq(result.kind, kind)
			helpers.assert_eq(result.exit_code, 1)
			helpers.assert_eq(result.repairable, true)
			helpers.assert_eq(result.network_report.cause, cause)
			helpers.assert_eq(result.network_report.message_key, policy.causes[cause].message_key)
			helpers.assert_eq(result.line, nil)
			helpers.assert_eq(calls[#calls], { n = 2, receipt, {} })
		end
	end)

	helpers.it("names an unproven receipt an unknown network failure", function()
		local network = contract()
		helpers.assert_eq(Diagnosis.classify({}, 1, { network_receipt = {}, network_contract = network }).kind, "network_unknown")
	end)

	helpers.it("refuses a receipt without the shared contract", function()
		for _, broken in ipairs({ false, "contract", {} }) do
			local ok, failure = pcall(Diagnosis.classify, {}, 1, { network_receipt = {}, network_contract = broken or nil })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "needs the initialized shared network contract")
		end
	end)
end)

helpers.describe("MLX diagnosis: refused connection", function()
	local REFUSAL = "Caused by: Operation not permitted"

	helpers.it("needs a failed download beside the refusal", function()
		for _, download in ipairs({
			"error sending request for url", "Failed to download mlx", "Request failed after 3 retries",
			"tcp connect error", "client error (Connect)", "<urlopen error>", "Failed to fetch", "curl: (7) refused",
		}) do
			helpers.assert_eq(Diagnosis.refused_connection({ download, REFUSAL }), REFUSAL, download)
			helpers.assert_eq(Diagnosis.refused_connection({ REFUSAL, download }), REFUSAL, download)
		end
		helpers.assert_nil(Diagnosis.refused_connection({ REFUSAL }))
		helpers.assert_nil(Diagnosis.refused_connection({ "Failed to fetch", "dns error" }))
	end)

	helpers.it("reads each form of the refusal and returns the last one", function()
		for _, refusal in ipairs({ REFUSAL, "Operation not permitted", "denied (OS error 1)", "[Errno 1] denied" }) do
			helpers.assert_eq(Diagnosis.refused_connection({ "Failed to fetch", "[Errno 1] first", refusal, "end" }), refusal)
		end
	end)

	helpers.it("skips a refusal that names a file, and lines of another type", function()
		helpers.assert_nil(Diagnosis.refused_connection({ "Failed to fetch", "rm: /cache: Operation not permitted" }))
		helpers.assert_eq(Diagnosis.refused_connection({ 7, "Failed to fetch", REFUSAL, "rm: /cache: Operation not permitted", 7 }), REFUSAL)
	end)
end)
