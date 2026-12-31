--- tests/unit/clipboard/engine/test_history_custody.lua

--- ==============================================================================
--- MODULE: Clipboard History Custody (macOS)
--- DESCRIPTION:
--- Where the copies and their key are, over a real folder and the real openssl:
--- nothing readable on the disk, in the logs, in an argument of a program or in a
--- backup, a file changed or moved does not open, and forgetting leaves nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local lfs = require("lfs")
local World = require("tests.unit.clipboard.history_world")

local SECRET = "correct horse battery staple"
local PICTURE = "\137PNG\r\n\26\n" .. string.rep("pixels\0\255", 500)

--- Fails when a needle is in any of the texts.
local function assert_nowhere(texts, needles, where)
	for name, text in pairs(texts) do
		for _, needle in ipairs(needles) do
			helpers.assert_true(not text:find(needle, 1, true), where .. " holds what was copied: " .. tostring(name))
		end
	end
end

--- A world whose history holds one text and one picture, written to the disk.
local function with_history(run)
	World.with(nil, function(world)
		local Owner = require("clipboard.engine.history_owner")
		Owner.start(world.ports)
		world.see(SECRET)
		world.see({ [world.PNG] = PICTURE })
		world.tick()
		run(world, Owner)
	end)
end

--- Starts the driver again: new modules, same disk and same Keychain.
local function restart(world)
	require("clipboard.engine.history_owner").stop()
	for name in pairs(package.loaded) do
		if name:match("^clipboard%.engine%.history_") or name == "clipboard.adapters.history_files" then package.loaded[name] = nil end
	end
	local Owner = require("clipboard.engine.history_owner")
	Owner.start(world.ports)
	world.tick()
	return Owner
end

--- The text of one source of the launcher.
local function launcher(name)
	local sources = helpers.driver_root() .. "launcher/Sources/"
	for target in lfs.dir(sources) do
		local file = io.open(sources .. target .. "/" .. name, "rb")
		if file then
			local text = file:read("a")
			file:close()
			return text
		end
	end
	error("no source of the launcher is named " .. name)
end

--- The file of the only picture.
local function sealed_path(world)
	for path in pairs(World.files_under(world.home)) do
		if path:match("%.sealed$") then return path end
	end
	error("no picture on the disk")
end

--- The bytes of the only picture.
local function picture_of(world, Owner)
	local answer = "none"
	for _, clip in ipairs(Owner.service().history.clips) do
		if clip.picture then Owner.service():picture(clip.id, function(bytes) answer = bytes or "refused" end) end
	end
	world.tick()
	return answer
end

helpers.describe("where the clipboard history is kept on macOS", function()
	helpers.it("writes nothing readable, in a folder of the user's alone", function()
		with_history(function(world, Owner)
			local files = World.files_under(world.home)
			local count = 0
			for _ in pairs(files) do count = count + 1 end
			helpers.assert_eq(count, 2, "the lines and the picture are on the disk")
			assert_nowhere(files, { SECRET, "pixels", "Notes", world.keys["clipboard-history"] }, "a file")
			helpers.assert_eq(lfs.attributes(Owner.folder(), "permissions"), "rwx------")
			helpers.assert_eq(lfs.attributes(Owner.folder() .. "/pictures", "permissions"), "rwx------")
			helpers.assert_eq(lfs.attributes(sealed_path(world), "permissions"), "rw-------")
		end)
	end)

	helpers.it("gives the key to a program on its input only", function()
		with_history(function(world, Owner)
			picture_of(world, restart(world))
			local key = world.keys[Owner.KEY_ENTRY]
			helpers.assert_eq(#key, 64)
			helpers.assert_true(#world.children >= 2, "a picture was sealed and opened")
			for _, child in ipairs(world.children) do
				helpers.assert_true(child.input:find(key, 1, true) ~= nil, "control: the key is on the input")
				for _, argument in ipairs(child.arguments) do
					helpers.assert_true(not argument:find(key, 1, true), "the key is in an argument")
				end
			end
		end)
	end)

	helpers.it("reads everything back after a restart, and logs none of it", function()
		with_history(function(world)
			local Owner = restart(world)
			helpers.assert_eq(world.texts(), { "[picture]", SECRET })
			helpers.assert_eq(picture_of(world, Owner), PICTURE)
			helpers.assert_true(#world.logs > 4, "control: the logs are recorded")
			assert_nowhere(world.logs, { SECRET, "pixels", "com.apple.Notes" }, "a log line")
		end)
	end)
end)

helpers.describe("what the clipboard history refuses or forgets on macOS", function()
	helpers.it("does not open a picture changed on the disk, or given another's place", function()
		with_history(function(world)
			local Owner = restart(world)
			local path = sealed_path(world)
			local whole = World.bytes_of(path)
			local file = assert(io.open(path, "wb"))
			file:write(whole:sub(1, 40), string.char(whole:byte(41) ~ 1), whole:sub(42))
			file:close()
			local children = #world.children
			helpers.assert_eq(picture_of(world, Owner), "refused")
			helpers.assert_eq(#world.children, children, "it is refused before anything is decrypted")
			file = assert(io.open(Owner.folder() .. "/pictures/9.sealed", "wb"))
			file:write(whole)
			file:close()
			local answer = "none"
			local Cipher = require("clipboard.engine.history_cipher")
			local files = require("clipboard.adapters.history_files").new({ folder = Owner.folder(), pictures = "pictures",
				digest = Cipher.digest })
			files.pictures.open(9, Owner.service().key, function(bytes) answer = bytes end)
			helpers.assert_eq(answer, nil)
		end)
	end)

	helpers.it("forgets the files, the pictures and the key, and starts again with another", function()
		with_history(function(world, Owner)
			local key = world.keys[Owner.KEY_ENTRY]
			Owner.service():forget()
			helpers.assert_eq(World.files_under(world.home), {})
			helpers.assert_true(world.keys[Owner.KEY_ENTRY] ~= key, "the key that opened them is gone")
			helpers.assert_eq(world.texts(), {})
			world.tick()
			helpers.assert_eq(restart(world).service().history.clips, {})
		end)
	end)

	helpers.it("does not bring back what it forgot when neither its file nor its key could be deleted", function()
		with_history(function(world, Owner)
			local ports = Owner.service().ports
			local delete, forget = ports.delete, ports.keys.forget
			ports.delete = function() return false end
			ports.keys.forget = function(done) done(false) end
			Owner.service():forget()
			helpers.assert_eq(#Owner.service().history.clips, 0, "they do not come back")
			ports.delete, ports.keys.forget = delete, forget
			world.tick()
			Owner = restart(world)
			helpers.assert_eq(#Owner.service().history.clips, 0, "the next write took the place of the file")
		end)
	end)

	helpers.it("writes at the stop what a refused write left", function()
		with_history(function(world, Owner)
			local ports = Owner.service().ports
			local write = ports.write
			ports.write = function() return false end
			helpers.assert_eq(Owner.service():save(), false)
			ports.write = write
			Owner.service():clear()
			Owner.service().ports.cancel(Owner.service().saving)
			Owner.service().saving = nil
			Owner = restart(world)
			helpers.assert_eq(#Owner.service().history.clips, 0, "the stop wrote what the refused write could not")
		end)
	end)

	helpers.it("forgets when turned off, and a picture still being written goes too", function()
		World.with(nil, function(world)
			local Owner = require("clipboard.engine.history_owner")
			Owner.start(world.ports)
			world.see({ [world.PNG] = PICTURE })
			helpers.assert_eq(#world.queue, 1, "control: openssl is still at work")
			local state = Owner.current_values()
			state.clipboard_history_enabled = false
			Owner.apply_state(state)
			world.tick()
			helpers.assert_eq(World.files_under(world.home), {})
			helpers.assert_eq(world.keys[Owner.KEY_ENTRY], nil)
		end)
	end)
end)

helpers.describe("a clipboard history that cannot be read or kept on macOS", function()
	helpers.it("stays in memory when the Keychain refuses, and leaves the file alone", function()
		with_history(function(world)
			local before = World.files_under(world.home)
			world.keychain_refusal = "keychain_locked"
			local Owner = restart(world)
			world.see("later")
			world.tick()
			helpers.assert_eq(world.texts(), { "later" })
			helpers.assert_eq(Owner.service():usage().reason, "keychain_locked")
			helpers.assert_eq(World.files_under(world.home), before)
			world.keychain_refusal = nil
			Owner.service():unlock()
			world.tick()
			helpers.assert_eq(world.texts(), { "later", "[picture]", SECRET })
		end)
	end)

	helpers.it("never writes over a history it could not read", function()
		with_history(function(world)
			local before = World.files_under(world.home)
			world.unreadable = true
			require("clipboard.engine.history_owner").stop()
			-- The rules are read through the same port: only the history fails here.
			local files = require("clipboard.adapters.history_files").new({
				folder = require("clipboard.engine.history_owner").folder(), pictures = "pictures", digest = function() end })
			helpers.assert_eq(pcall(files.read, "history"), false)
			helpers.assert_eq(pcall(files.write, "history", "empty"), false)
			world.unreadable = false
			helpers.assert_eq(World.files_under(world.home), before)
		end)
	end)

	helpers.it("lies outside what is backed up, exported and reported", function()
		World.with(nil, function(world)
			local folder = require("clipboard.engine.history_owner").folder()
			local AppDirs = require("core.fs.engine.app_dirs")
			local function covered(root)
				local whole = world.home .. "/" .. root
				return folder:sub(1, #whole + 1) == whole .. "/" or whole:sub(1, #folder + 1) == folder .. "/"
			end
			helpers.assert_true(covered(AppDirs.macos.support_relative), "control: the support folder holds it")
			-- What a backup, an export and a synchronization take, what a report takes, and the cache.
			for _, root in ipairs({ AppDirs.config.macos_relative, AppDirs.macos.relative, AppDirs.macos.cache_relative }) do
				helpers.assert_true(not covered(root), root .. " would carry the history away")
			end
		end)
	end)
end)

helpers.describe("clipboard history on macOS: the uninstall that erases everything", function()
	helpers.it("goes with the application when the uninstall erases everything", function()
		with_history(function(world, Owner)
			local folder, held = Owner.folder(), false
			local erased = require("menu.ui.transactions.uninstall").data_locations({
				get_config_dir = function() return world.home .. "/config" end,
				get_logs_dir = function() return world.home .. "/logs" end,
				cache_dir = function() return world.home .. "/cache" end,
			}, world.home).folders
			for _, root in ipairs(erased) do held = held or folder:sub(1, #root + 1) == root .. "/" end
			helpers.assert_true(held, "its files are in a folder that is erased")
		end)
	end)

	helpers.it("erases the entry of its key", function()
		with_history(function(world, Owner)
			helpers.assert_not_nil(world.keys[Owner.KEY_ENTRY], "control: the key is in the Keychain")
		end)
		-- The launcher keeps every entry under one service, by account; the uninstall
		-- names the service alone, so no account is left.
		local kept = launcher("KeychainTokenWorker.swift"):match("func query%(account: String%).-\n\t}")
		helpers.assert_contains(kept, "kSecAttrService: kKeychainTokenService")
		local deleted = launcher("UninstallWorker.swift"):match("SecItemDelete%(%[(.-)%]")
		helpers.assert_contains(deleted, "kSecAttrService: kKeychainTokenService")
		helpers.assert_nil(deleted:find("kSecAttrAccount", 1, true), "an account would leave the others behind")
	end)
end)
