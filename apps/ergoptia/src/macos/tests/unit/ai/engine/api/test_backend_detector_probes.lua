--- tests/unit/ai/engine/api/test_backend_detector_probes.lua

--- ==============================================================================
--- MODULE: Backend Detector Probe Tests
--- DESCRIPTION:
--- Pins the order, caching and failure handling of the architecture and macOS
--- version probes, and the verdicts built on them.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")

--- Loads a fresh detector over a modelled Mac.
--- @param mac table { native, uname, sw_vers, homebrew, saved }; uname and
---     sw_vers are outputs, or a function to run instead.
--- @param check function Receives the detector and the probe counters.
local function with_mac(mac, check)
	local previous_hs = _G.hs
	helpers.with_fresh_modules({
		"ai.engine.api.backend_detector", "platform.system.info", "core.fs.adapters.storage",
		"core.logger.engine.logger", "tests.stubs.hs", "hs",
	}, function()
		local seen = { uname = 0, sw_vers = 0, homebrew = 0 }
		local hs_stub = require("tests.stubs.hs")
		hs_stub.__reset()
		hs_stub.processInfo = { processID = 7001, arch = mac.native }
		hs_stub.execute = function(command)
			local name = command == "/usr/bin/uname -m" and "uname"
				or command == "/usr/bin/sw_vers -productVersion" and "sw_vers"
			assert(name, "unexpected command: " .. command)
			seen[name] = seen[name] + 1
			local answer = mac[name]
			if type(answer) == "function" then return answer() end
			return answer
		end
		hs_stub.fs.attributes = function(path, mode)
			helpers.assert_eq(path, "/opt/homebrew")
			helpers.assert_eq(mode, "mode")
			seen.homebrew = seen.homebrew + 1
			return mac.homebrew
		end
		_G.hs = hs_stub
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.fs.adapters.storage"] = {
			get = function(key)
				helpers.assert_eq(key, "llm_backend")
				return mac.saved
			end,
			set = function(_, value)
				mac.saved = value
				return true
			end,
		}
		check(require("ai.engine.api.backend_detector"), seen)
	end)
	_G.hs = previous_hs
end

local function assert_support(Detector, supported, arch, major)
	local got, platform = Detector.mlx_support()
	helpers.assert_eq(got, supported)
	helpers.assert_eq(platform.arch, arch)
	helpers.assert_eq(platform.macos_major, major)
end

local function raising() error("spawn refused") end





-- =====================================
-- =====================================
-- ======= 1/ Architecture =============
-- =====================================
-- =====================================

helpers.describe("backend detector: architecture probe", function()
	helpers.it("trusts a native arm64 answer without forking", function()
		with_mac({ native = "arm64", sw_vers = "14.0\n" }, function(Detector, seen)
			assert_support(Detector, true, "arm64", 14)
			helpers.assert_eq(Detector.auto_default(), "mlx")
			helpers.assert_eq(seen.uname + seen.homebrew, 0)
		end)
	end)

	helpers.it("refuses MLX on a native x86_64 answer", function()
		with_mac({ native = "x86_64", sw_vers = "15.1\n" }, function(Detector, seen)
			assert_support(Detector, false, "x86_64", 15)
			helpers.assert_eq(Detector.auto_default(), "ollama")
			helpers.assert_eq(seen.uname + seen.homebrew, 0)
		end)
	end)

	helpers.it("asks uname once when the host does not say, and believes arm64", function()
		with_mac({ native = "i386", uname = "arm64\n", sw_vers = "14.0\n" }, function(Detector, seen)
			assert_support(Detector, true, "arm64", 14)
			helpers.assert_eq(Detector.auto_default(), "mlx")
			assert_support(Detector, true, "arm64", 14)
			helpers.assert_eq(seen.uname, 1)
			helpers.assert_eq(seen.homebrew, 0)
		end)
	end)

	helpers.it("believes a uname x86_64 over a Homebrew prefix", function()
		with_mac({ uname = "x86_64\n", sw_vers = "14.0\n", homebrew = "directory" }, function(Detector, seen)
			assert_support(Detector, false, "x86_64", 14)
			helpers.assert_eq(Detector.auto_default(), "ollama")
			helpers.assert_eq(seen.uname, 1)
			helpers.assert_eq(seen.homebrew, 0)
		end)
	end)

	for label, uname in pairs({
		["garbage"] = "mips\n",
		["no output"] = false,
		["a raising spawn"] = raising,
	}) do
		helpers.it("guesses from /opt/homebrew after " .. label .. " without reporting it as probed", function()
			with_mac({ uname = uname or nil, sw_vers = "14.0\n", homebrew = "directory" }, function(Detector, seen)
				helpers.assert_eq(Detector.auto_default(), "mlx")
				assert_support(Detector, true, nil, 14)
				helpers.assert_eq(seen.homebrew, 1)
				helpers.assert_eq(seen.uname, 1)
			end)
			with_mac({ uname = uname or nil, sw_vers = "14.0\n" }, function(Detector)
				helpers.assert_eq(Detector.auto_default(), "ollama")
				assert_support(Detector, true, nil, 14)
			end)
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 2/ macOS Version ============
-- =====================================
-- =====================================

helpers.describe("backend detector: macOS version probe", function()
	helpers.it("refuses the release below the floor", function()
		with_mac({ native = "arm64", sw_vers = "13.6.1\n" }, function(Detector, seen)
			helpers.assert_eq(Detector.MLX_MIN_MACOS_MAJOR, 14)
			helpers.assert_eq(Detector.auto_default(), "ollama")
			assert_support(Detector, false, "arm64", 13)
			helpers.assert_eq(seen.sw_vers, 1)
		end)
	end)

	for label, sw_vers in pairs({
		["unparseable output"] = "ProductVersion\n",
		["no output"] = false,
		["a raising spawn"] = raising,
	}) do
		helpers.it("probes once and lets the install try after " .. label, function()
			with_mac({ native = "arm64", sw_vers = sw_vers or nil }, function(Detector, seen)
				helpers.assert_eq(Detector.auto_default(), "ollama")
				assert_support(Detector, true, "arm64", nil)
				assert_support(Detector, true, "arm64", nil)
				helpers.assert_eq(seen.sw_vers, 1)
			end)
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 3/ Saved Preference =========
-- =====================================
-- =====================================

helpers.describe("backend detector: saved preference", function()
	helpers.it("honours every saved backend over the auto default", function()
		for _, backend in ipairs({ "mlx", "ollama", "api" }) do
			with_mac({ native = "x86_64", sw_vers = "14.0\n", saved = backend }, function(Detector, seen)
				helpers.assert_eq(Detector.effective_backend(nil), backend)
				helpers.assert_eq(seen.sw_vers, 0)
			end)
		end
	end)

	helpers.it("persists every known backend and nothing else", function()
		local mac = { native = "arm64" }
		with_mac(mac, function(Detector)
			for _, backend in ipairs({ "mlx", "ollama", "api" }) do
				helpers.assert_eq(Detector.set_backend(backend), true)
				helpers.assert_eq(mac.saved, backend)
			end
			helpers.assert_eq(Detector.set_backend(nil), false)
			helpers.assert_eq(mac.saved, "api")
		end)
	end)
end)
