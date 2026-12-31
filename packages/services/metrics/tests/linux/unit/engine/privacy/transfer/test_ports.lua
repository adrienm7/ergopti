--- tests/unit/metrics/engine/privacy/transfer/test_ports.lua

--- ==============================================================================
--- MODULE: Vault And Backup Ports Tests (Linux)
--- DESCRIPTION:
--- Answers for what the shared backup gets from this driver: its work folder,
--- the programs and children that copy, the private files, the folder listing
--- and what the metrics engine says.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.transfer_world")

local SIX_HOURS_MS = 6 * 60 * 60 * 1000 -- host-bound: the longest a copy of years of statistics may take

local function ports_of(body)
	World.with(function(Host, world, lines)
		body(Host.build(function() end), world, lines, Host)
	end)
end

helpers.describe("vault and backup host: the work folder", function()
	helpers.it("is a new private folder of the cache, named after this process", function()
		ports_of(function(ports, world)
			local path = ports.work_folder()
			helpers.assert_eq(path, "/cache/transfer-1-2-" .. string.rep("01", 8))
			helpers.assert_eq(World.last(world, "exec"),
				{ "/bin-of/mkdir -p </cache> && /bin-of/mkdir -m 700 <" .. path .. ">" })
		end)
	end)

	helpers.it("is refused without random bytes or when it cannot be made", function()
		ports_of(function(ports, world)
			world.no_random = true
			helpers.assert_eq(ports.work_folder(), nil)
			helpers.assert_eq(#world.calls, 0)
			world.no_random, world.answers.exec = false, false
			helpers.assert_eq(ports.work_folder(), nil)
		end)
	end)

	helpers.it("holds folders no one else can read", function()
		ports_of(function(ports, world)
			helpers.assert_eq(ports.make_folder("/cache/transfer-1-2-ab/files"), true)
			helpers.assert_eq(World.last(world, "exec"), { "/bin-of/mkdir -m 700 </cache/transfer-1-2-ab/files>" })
			world.answers.exec = false
			helpers.assert_eq(ports.make_folder("/cache/transfer-1-2-ab/files"), false)
		end)
	end)

	helpers.it("removes such a folder and no other, and says when it stays", function()
		ports_of(function(ports, world, lines)
			ports.remove_work("/cache/transfer-1-2-ab")
			helpers.assert_eq(World.last(world, "exec"), { "/bin-of/rm -rf </cache/transfer-1-2-ab>" })
			helpers.assert_eq(Isolated.count(lines, "warn"), 0)
			world.answers.exec = false
			ports.remove_work("/cache/transfer-1-2-ab")
			helpers.assert_eq(Isolated.count(lines, "warn", "could not be removed: /cache/transfer-1-2-ab."), 1)
			local calls = #world.calls
			local removed, why = pcall(ports.remove_work, "/cache/other")
			helpers.assert_eq(removed, false)
			helpers.assert_true(why:find("not a transfer work folder", 1, true) ~= nil, why)
			helpers.assert_throws(function() ports.remove_work("/config/metrics") end)
			helpers.assert_eq(#world.calls, calls)
		end)
	end)
end)

helpers.describe("vault and backup host: the steps that copy", function()
	helpers.it("run the script in a child with its arguments, off the event loop", function()
		ports_of(function(ports, world, lines)
			local answers = {}
			ports.run("the script", { "a b", "c" }, function(...) answers[#answers + 1] = { ... } end)
			helpers.assert_eq(world.spawned.program, "/bin-of/sh")
			helpers.assert_eq(world.spawned.argv, { "-c", "the script", "sh", "a b", "c" })
			helpers.assert_eq(world.spawned.options.timeout_ms, SIX_HOURS_MS)
			helpers.assert_eq(#answers, 0, "the answer waits for the child")
			world.spawned.finish({ ok = true, stdout = "out" })
			helpers.assert_eq(answers[1], { true, "out" })
			helpers.assert_eq(Isolated.count(lines, "error"), 0)
			world.spawned.finish({ ok = false, stdout = "", error = "exit 1", stderr = "no space left" })
			helpers.assert_eq(answers[2], { false, "" })
			helpers.assert_eq(Isolated.count(lines, "error", "exit 1): no space left"), 1)
		end)
	end)

	helpers.it("answer a refusal at once when the child cannot start", function()
		ports_of(function(ports, world, lines)
			world.refuse_spawn = true
			local answer
			ports.run("s", {}, function(...) answer = { ... } end)
			helpers.assert_eq(answer, { false, "" })
			helpers.assert_eq(Isolated.count(lines, "error", "could not start: no process."), 1)
		end)
	end)

	helpers.it("use the package's openssl and the system's other programs", function()
		ports_of(function(ports)
			helpers.assert_eq(ports.tool("openssl"), "</package/openssl>")
			helpers.assert_eq(ports.tool("tar"), "</bin-of/tar>")
		end)
	end)
end)

helpers.describe("vault and backup host: files and folders", function()
	helpers.it("writes private files and answers only a whole write as done", function()
		ports_of(function(ports, world)
			helpers.assert_eq(ports.write("/x", "text"), true)
			helpers.assert_eq(World.last(world, "replace"), { "/x", "text" })
			helpers.assert_eq(ports.write_state("state"), true)
			helpers.assert_eq(World.last(world, "replace"), { "/state/metrics_backup.json", "state" })
			world.answers.replace = false
			helpers.assert_eq(ports.write("/x", "text"), false)
			helpers.assert_eq(ports.write_state("state"), false)
			helpers.assert_eq(ports.read_state(), "kept state")
			helpers.assert_eq(World.last(world, "head")[1], "/state/metrics_backup.json")
		end)
	end)

	helpers.it("names this computer's folders and lists what one holds", function()
		ports_of(function(ports, world)
			helpers.assert_eq(ports.metrics_dir(), "/config/metrics")
			world.listing["/f"] = { { name = "a" }, { name = "b" } }
			helpers.assert_eq(ports.list("/f"), { "a", "b" })
			helpers.assert_eq({ ports.list("/unreadable") }, { {}, false })
			helpers.assert_eq(ports.size("/f/a"), 12)
		end)
	end)
end)

helpers.describe("vault and backup host: the engine and the vault", function()
	helpers.it("copies the settings as the updater does, and says who wrote the file", function()
		ports_of(function(ports, world)
			local refused, why = pcall(ports.copy_out, "/work")
			helpers.assert_eq(refused, false)
			helpers.assert_true(why:find("configuration backup is unavailable", 1, true) ~= nil, why)
			world.settings = { copy_out = function(folder) return "out " .. folder end, 
				holds_code = function(folder) return "code of " .. folder end,
				bring_in = function(folder, with_code) return "in " .. folder .. " " .. tostring(with_code) end }
			helpers.assert_eq({ ports.copy_out("/work"), ports.holds_code("/work"), ports.bring_in("/work", false) },
				{ "out /work", "code of /work", "in /work false" })
			helpers.assert_eq({ ports.app_version(), ports.cipher(), ports.system }, { "3.2.1", { "cipher" }, "linux" })
		end)
	end)

	helpers.it("answers what the attached engine and the vault say", function()
		ports_of(function(ports, world, lines, Host)
			local answered, why = pcall(ports.wanted)
			helpers.assert_eq(answered, false)
			helpers.assert_true(why:find("attached nothing", 1, true) ~= nil, why)
			local enabled, sealed = false, false
			Host.attach({ is_enabled = function() return enabled end, is_vault_sealed = function() return sealed end,
				vault_opened = function() end })
			helpers.assert_eq({ ports.wanted(), ports.is_sealed() }, { false, false })
			enabled, sealed = true, true
			helpers.assert_eq({ ports.wanted(), ports.is_sealed() }, { true, true })
			helpers.assert_eq(ports.is_sealing(), true)
			helpers.assert_eq(ports.read_mark(), "vault-9")
			helpers.assert_eq(ports.write_mark("vault-2"), true)
			helpers.assert_eq(World.last(world, "write_mark"), { "vault-2" })
			local done = function() end
			ports.reload(done)
			helpers.assert_eq(World.last(world, "reload"), { done })
			helpers.assert_eq(Host.keyring(), world.keyring)
			ports.log("a shared warning %s")
			helpers.assert_eq(Isolated.count(lines, "warn", "a shared warning %s [metrics.engine.transfer]"), 1)
			helpers.assert_true(ports.date():match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil)
			helpers.assert_true(ports.clock() >= os.time() - 1)
			helpers.assert_true(type(ports.now_ms()) == "number")
			helpers.assert_eq(ports.json.decode("[1]"), { 1 })
		end)
	end)
end)
