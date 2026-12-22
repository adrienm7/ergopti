# Making a cloud container match CI

A cloud container starts as root, with an unpinned Node and often no Lua or
PowerShell. `verify-change` and `npm run test:js` refuse such a host
(`tools/test/lib/host-toolchain.cjs`); fix the host instead of reading its
reds. This recipe worked on 2026-12-21 (Ubuntu 24.04 image).

```bash
# Node exactly as pinned
v="$(cat .node-version)"
curl -fsSLO "https://nodejs.org/dist/v${v}/node-v${v}-linux-x64.tar.xz"
tar -xJf "node-v${v}-linux-x64.tar.xz" -C /opt

# Lua 5.4 as `lua`, LuaJIT for the Linux lane, PowerShell 7
apt-get install -y lua5.4 luajit
ln -sf /usr/bin/lua5.4 /usr/local/bin/lua
# pwsh: the linux-x64 tarball of a PowerShell 7 release, linked as /usr/local/bin/pwsh

# Ruff exactly as pinned by the formatter
python3 -m venv /opt/rv && /opt/rv/bin/pip install ruff==0.15.8

# A normal user that owns the checkout, with USER and LOGNAME set
useradd -m -s /bin/bash dev
chown -R dev:dev "$PWD"
```

Run every gate and every commit as that user, with the pinned Node and Ruff
first on `PATH`, `USER`/`LOGNAME`/`HOME` set, and the proxy variables and CA
bundle passed through (`NODE_EXTRA_CA_CERTS`). Then `npm ci` (never
`--ignore-scripts`: it skips the hooks), check `git config core.hooksPath`
prints `.husky`, and set the repository-local identity from skill
`commit-and-push`. Root's own Git identity is the harness's, so never commit
as root.
