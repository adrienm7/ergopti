--- tests/unit/dictionary/test_word_downloads_mutation.lua

--- ==============================================================================
--- MODULE: Word Downloads (Linux) — Exact Effects
--- DESCRIPTION:
--- What the files of words ask of this computer: the managed download and the
--- moment it counts as finished, the folder, the digest and the deletion, each
--- over a recorded owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local MODULE = "dictionary.engine.word_downloads"
local TAG = "dictionary.word_files"
local UNFOLLOWED = "its end is not told"
local DIGEST = string.rep("ab", 32)
local MODEL_DIGEST = string.rep("cd", 32)
local LISTED = { release_download = "https://example.org/{tag}/{asset}",
	languages = { { code = "fr", asset = "words-fr.gz", bytes = 10, sha256 = DIGEST,
		next_word = { asset = "next-word-fr.bin", bytes = 20, sha256 = MODEL_DIGEST } } } }
local Packed = require("dictionary.engine.words.packed")

--- Runs body with the module over recorded owners.
--- @param version string|nil The release that runs.
--- @param body function body(ports, world)
--- @param kind table|nil A kind of packed.lua, the words when nil.
local function with_ports(version, body, kind)
	local world = { files = {}, deleted = {}, commands = {}, digests = {}, asked = {}, delete_answer = true, run_answer = true }
	local logger, lines = Recorder.logger()
	world.lines = lines
	world.file_system = {
		read = function() end, write = function() end,
		exists = function(path) return world.files[path] ~= nil end,
		delete = function(path) world.deleted[#world.deleted + 1] = path; return world.delete_answer end,
	}
	world.move = function() end
	world.defer, world.later, world.arrived = function() end, function() end, function() end
	Recorder.with_modules({
		[MODULE] = false, ["core.logger.engine.shim"] = logger, ["core.fs.adapters.file_system"] = world.file_system,
		["dictionary.engine.word_files"] = { UNFOLLOWED = UNFOLLOWED,
			new = function(ports) world.ports = ports; return "word files" end },
		["core.network.adapters.http_client"] = { download = function(...)
			world.asked[#world.asked + 1] = { n = select("#", ...), ... }
			return world.download()
		end },
		["settings.engine.paths"] = { data = function(name) return "/data/" .. name end },
		["core.fs.adapters.file_digest"] = { sha256 = function(...) world.digests[#world.digests + 1] = { ... } end },
		["core.process.adapters.shell_runner"] = {
			quote = function(text) return "<" .. text .. ">" end,
			run = function(command) world.commands[#world.commands + 1] = command; return world.run_answer end,
		},
		["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end },
		["core.timing.engine.timings"] = { ms = function(section, name)
			return section == "adapters" and name == "word_files_timeout_ms" and 900 or nil
		end },
		["luv"] = { fs_stat = function(path) return world.files[path] end },
		["core.fs.engine.native_directory"] = { entries = function(dir) return world.folder and world.folder[dir] end },
		["core.fs.engine.no_replace_move"] = { move = world.move },
	}, function()
		world.answer = require(MODULE).files(LISTED, version, world.defer, world.later, world.arrived, kind or Packed.WORDS)
		body(world.ports, world)
	end)
end

--- A download in progress; `finish(result)` settles it, as the client does.
local function operation_double(settled, result)
	local operation = { settled = settled, result = result, accepts = true }
	function operation.is_settled(self) return self.settled end
	function operation.settled_result(self) return self.result end
	function operation.on_settled(self, listener) self.listener = listener; return self.accepts end
	return operation
end

--- Starts one download answered by `operation` and returns what the caller was told, in order.
local function fetched(ports, world, operation)
	local told = {}
	world.download = function() return true, operation end
	ports.fetch("https://example.org/a", "/data/a.part.gz", 10, function(...)
		told[#told + 1] = { n = select("#", ...), ... }
	end)
	return told
end





-- ================================
-- ================================
-- ======= 1/ This computer =======
-- ================================
-- ================================

local function register_computer()
	helpers.it("offers the files of the release that runs, kept in the private data folder", function()
		with_ports("1.2.3", function(ports, world)
			helpers.assert_eq(world.answer, "word files")
			helpers.assert_eq(ports.dir, "/data/dictionary/words")
			helpers.assert_eq(ports.offers, { { code = "fr", url = "https://example.org/v1.2.3/words-fr.gz", bytes = 10,
				sha256 = DIGEST, name = "words-fr-abababababababab.txt" } })
			for name, owner in pairs({ defer = world.defer, later = world.later, arrived = world.arrived, rename = world.move,
				read = world.file_system.read, write = world.file_system.write }) do
				helpers.assert_true(rawequal(ports[name], owner), name .. " must be its owner's")
			end
		end)
		with_ports(nil, function(ports) helpers.assert_eq(ports.offers, {}, "a build no release published") end)
	end)

	helpers.it("offers the next-word models of the release beside the words, as they come", function()
		with_ports("1.2.3", function(ports)
			helpers.assert_true(rawequal(ports.kind, Packed.MODELS), "the kind of the models")
			helpers.assert_eq(ports.offers, { { code = "fr", url = "https://example.org/v1.2.3/next-word-fr.bin",
				bytes = 20, sha256 = MODEL_DIGEST, name = "next-word-fr-cdcdcdcdcdcdcdcd.bin" } })
		end, Packed.MODELS)
	end)

	helpers.it("makes the folder with its parents, and says whether it could", function()
		with_ports("1.2.3", function(ports, world)
			helpers.assert_eq(ports.ensure_dir("/data/words"), true)
			world.run_answer = false
			helpers.assert_eq(ports.ensure_dir("/data/words"), false)
			helpers.assert_eq(world.commands[1], "/bin/mkdir -p </data/words> 2>/dev/null")
		end)
	end)

	helpers.it("lists the files of a folder only, and nothing of one that is not there", function()
		with_ports("1.2.3", function(ports, world)
			helpers.assert_eq(ports.list("/data/words"), nil)
			world.folder = { ["/data/words"] = { { kind = "file", name = "a" }, { kind = "directory", name = "b" }, 3,
				{ kind = "file", name = "c" } } }
			helpers.assert_eq(ports.list("/data/words"), { "a", "c" })
		end)
	end)

	helpers.it("measures a file, never a folder nor an absent path", function()
		with_ports("1.2.3", function(ports, world)
			world.files = { ["/a"] = { type = "file", size = 12 }, ["/b"] = { type = "directory", size = 4096 } }
			helpers.assert_eq({ ports.size("/a"), ports.size("/b") == nil, ports.size("/c") == nil }, { 12, true, true })
		end)
	end)

	helpers.it("digests a file under its own name and within its time", function()
		with_ports("1.2.3", function(ports, world)
			local function done() end
			ports.sha256("/a", done)
			helpers.assert_eq(world.digests, { { "/a", { timeout_ms = 900, owner = TAG }, done } })
		end)
	end)

	helpers.it("counts an absent file as deleted, and answers for one that is there", function()
		with_ports("1.2.3", function(ports, world)
			helpers.assert_eq({ ports.delete("/a"), world.deleted }, { true, {} })
			world.files["/a"] = {}
			helpers.assert_eq({ ports.delete("/a"), world.deleted }, { true, { "/a" } })
			world.delete_answer = false
			helpers.assert_eq(ports.delete("/a"), false)
		end)
	end)
end





-- =============================
-- =============================
-- ======= 2/ A download =======
-- =============================
-- =============================

local function register_download()
	helpers.it("asks the managed client over HTTPS, for no more than the bytes announced", function()
		with_ports("1.2.3", function(ports, world)
			fetched(ports, world, operation_double(false))
			local asked = world.asked[1]
			helpers.assert_eq({ asked[1], asked[2], asked[3], asked[4], type(asked[5]), asked.n }, { "https://example.org/a", {},
				"/data/a.part.gz", { timeout_ms = 900, max_download_bytes = 10, owner = TAG, https_only = true,
					failure_log_level = "caller" }, "function", 5 })
		end)
	end)

	helpers.it("says why a download was not admitted", function()
		with_ports("1.2.3", function(ports, world)
			for _, case in ipairs({
				{ function() error("no client", 0) end, "no client" }, { function() return false, {} end, "no reason" },
				{ function() return 1, {} end, "no reason" }, { function() return true, nil end, "no reason" },
				{ function() return false, operation_double(true, { error = "too many downloads" }) end, "too many downloads" },
			}) do
				world.download = case[1]
				local told = {}
				ports.fetch("https://example.org/a", "/a", 10, function(...) told[#told + 1] = { ... } end)
				helpers.assert_eq(told, { { false, "the download was not admitted: " .. case[2] } })
			end
		end)
	end)

	helpers.it("waits for the transfer to be settled, then tells its end once", function()
		with_ports("1.2.3", function(ports, world)
			local operation = operation_double(false, { ok = true, status = 200 })
			local told = fetched(ports, world, operation)
			helpers.assert_eq(told, {}, "an admission is not an end")
			operation.settled = 1
			operation.listener()
			helpers.assert_eq(told, {}, "nor is an unclear answer")
			operation.settled = true
			operation.listener()
			operation.listener()
			helpers.assert_eq(told, { { n = 1, true } })
			helpers.assert_eq(fetched(ports, world, operation_double(true, { ok = true, status = 200 })), { { n = 1, true } },
				"a transfer already settled ends at once")
			local mute = operation_double(false, { ok = true, status = 200 })
			mute.is_settled = function() error("gone", 0) end
			helpers.assert_eq(fetched(ports, world, mute), {})
		end)
	end)

	helpers.it("says why a settled transfer brought no file", function()
		with_ports("1.2.3", function(ports, world)
			for _, case in ipairs({
				{ { ok = true, status = 404 }, "404", false }, { { ok = false, status = 200 }, "200", false },
				{ { ok = 1, status = 200 }, "200", false }, { { ok = false, status = 0, error = "timeout" }, "timeout", false },
				{ 3, "no result" }, { nil, "no result" },
			}) do
				helpers.assert_eq(fetched(ports, world, operation_double(true, case[1])), { { n = case[3] == nil and 2 or 4, false, case[2],
					case[3], case[3] ~= nil and case[1].status or nil } }, case[2])
			end
			local mute = operation_double(true)
			mute.settled_result = function() error({}, 0) end
			helpers.assert_eq(fetched(ports, world, mute), { { n = 2, false, "no result" } })
		end)
	end)

	helpers.it("gives up a transfer it cannot follow, and says why", function()
		with_ports("1.2.3", function(ports, world)
			for _, accepts in ipairs({ "raises", false, 1 }) do
				local operation = operation_double(true, { ok = true, status = 200 })
				local cancelled = 0
				operation.accepts, operation.cancel = accepts, function() cancelled = cancelled + 1 end
				if accepts == "raises" then operation.on_settled = function() error("gone", 0) end end
				helpers.assert_eq(fetched(ports, world, operation), { { n = 2, false, UNFOLLOWED } }, tostring(accepts))
				helpers.assert_eq(cancelled, 1, tostring(accepts))
			end
		end)
	end)
end

helpers.describe("word downloads (Linux)", function()
	register_computer()
	register_download()
end)
