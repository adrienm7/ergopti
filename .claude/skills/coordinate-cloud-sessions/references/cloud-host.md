# Making a cloud container match CI

A cloud container starts as root, with an unpinned Node and often no Lua,
PowerShell or Wine. `verify-change` and `npm run test:js` refuse such a host
(`tools/test/lib/host-toolchain.cjs`), and without Wine the Windows driver's
suite is deferred. One script installs everything, about 30 s on an Ubuntu
24.04 image; run it again after a container is recycled, it skips what is there:

```bash
sudo bash tools/dev/install-cloud-host.sh
```

It installs the pinned Node, Lua 5.4 as `lua`, LuaJIT with luv, PowerShell,
the pinned Ruff, Go, makensis 3.10 (Ubuntu 24.04's own 3.09 writes another
installer stub than CI's), `secret-tool`, and Wine with the pinned AutoHotkey.
Each download is checked against a sha256; the versions no other file owns are
in `tools/dev/cloud-host-pins.json`.

It also creates the normal user `runner` that owns the checkout (`--user` names
another one). Never call that user `dev`: the drivers redact the account name
from their logs, which erases every « dev » channel name and turns gates red.

Run every gate and every commit as that user, with `/usr/local/bin` first on
`PATH`, `USER`, `LOGNAME`, `HOME` and `XDG_RUNTIME_DIR` set, and the proxy
variables and CA bundle passed through (`NODE_EXTRA_CA_CERTS`). Then `npm ci`
(never `--ignore-scripts`: it skips the hooks), `npm run doctor`, which names
what is still missing, and the repository-local identity from skill
`commit-and-push`. Root's own Git identity is the harness's, so never commit
as root.
