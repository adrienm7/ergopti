# Mutation lot: outside_lots_powershell_network

The Windows PowerShell scripts that choose a route, send the requests of the application, start the
local Ollama server and download its models. Branch `mutation/outside_lots_powershell_network`, from
`mutation/outside_lots_powershell`. Lane `powershell`, run on Linux over doubles of what only Windows has.

**Finished on 31 December: 100.00 %, 3,410 mutants out of 3,410, nothing left alive or not judged.**

    node tools/mutation/run.cjs tools/mutation/modules/outside_lots_powershell_network.mutation.json --check-equivalents

| Script                             | Mutants | Killed | Time limit | Equivalent |
| ---------------------------------- | ------: | -----: | ---------: | ---------: |
| `ergopti_network_routes.ps1`       |     883 |    873 |          2 |          8 |
| `ollama-runtime-launch.ps1`        |     660 |    651 |          0 |          9 |
| `ergopti_route_plan.ps1`           |     534 |    533 |          0 |          1 |
| `ergopti_managed_http_worker.ps1`  |     439 |    431 |          6 |          2 |
| `ergopti_winhttp_transport.ps1`    |     309 |    307 |          0 |          2 |
| `ollama-model-pull.ps1`            |     223 |    221 |          0 |          2 |
| `ergopti_system_proxy_worker.ps1`  |     176 |    174 |          0 |          2 |
| `ergopti_network_pac.ps1`          |     174 |    173 |          0 |          1 |
| `ergopti_native_proxy_ex.ps1`      |       6 |      6 |          0 |          0 |
| `ergopti_windows_proxy_config.ps1` |       6 |      6 |          0 |          0 |

The run kept 1,810 verdicts of the runs before it. A second reader tried to refute the first 33
equivalents: six became tests, the reasons of others were corrected, 27 are left.

## Repaired

- `ollama-runtime-launch.ps1`: when the disk was full while the launcher wrote its receipt, its
  erasure failed on an unknown variable and the half-written file stayed. Windows only: macOS and
  Linux have no such receipt.

Checks that repeated another one were removed from five scripts; no answer changes.

## What a later session needs to know

- `test-windows-route-plan.cjs` judges nothing in this lane: it also reads the text of
  `ollama-runtime-launch.ps1`, so it is red over the copies that note what they run. The
  `test_network_route_plan.ps1` and `test_network_relay_probe.ps1` tests judge that script.
- .NET reads an address made only of a text direction mark (U+200E) with an empty host: the
  checks for an empty host are not dead code.
- PowerShell keeps the first type it finds for a name. A double must be loaded before any script
  that names its type, or that script goes on with the real one without a word.

## To try on a real machine

No mutant waits for a real Windows. The doubles stand for WinHTTP, the PAC program, the relay hop and
the Ollama files, and the scripts changed: none of this was tried on Windows PowerShell 5.1.

- Windows: turn the local AI on, let the server start, download a small model.
- Windows: the same behind a PAC, then behind a proxy that asks for a Windows login.
- Windows: an address made of U+200E alone is refused by `Get-ErgoptiDestination` in Windows PowerShell 5.1.
