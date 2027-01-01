# Swift, administrator rights: where to resume

Branch `mutation/swift-rights`, stopped on 2027-01-01 to save tokens. Figures and causes: [swift.md](swift.md).

1. Join this branch into `mutation/swift-fin`, then ask for a Mac run: the repairs of the second run
   (53025582974) are green on Linux only.
2. Read the `VHIDReport*` classes of that run first: most have never run on a Mac.
3. State on Linux: 97.65 %, 229 lines in `swift.survivors.tsv` (30 survived, 199 not reached).
4. Expected to fall on a Mac: the access lists, `InstallOwner` 29 and 31, `InstallWorker` 135 and 297.
5. Left to a build signed by the project: `InstallOwner` 22, `PublisherIdentity` 256.
6. Not explained: `InstalledPhysicalSourceTests` once gave 77 for 70 on a Mac; green since.
7. Delete this file once the Mac run is read.
