# mgem-packages

Build recipes for the programs that [MGEM](https://github.com/YardQuit/mgem), a
desktop for Hyprland, rests on and that Fedora does not have in the version it
needs: Hyprland and its libraries, Quickshell, and Gliff.

There is no program code here. Each program is fetched from its own release,
checked against a checksum and built into RPMs for Fedora 45. MGEM's own programs
are not here either: each has a repository with its code and its own recipe.

## What is published

GitHub builds the packages and publishes them as an image,
`ghcr.io/yardquit/mgem-packages`, that holds only files:

| Folder | What is in it |
| --- | --- |
| `/rpms` | The programs and libraries to install |
| `/devel` | Headers and tools, for building a plugin that fits this Hyprland |

The tag stands for everything that goes into the packages, Fedora's version of Qt
among it, and `./scripts/packages-key.sh` prints it. Another recipe takes them so:

```dockerfile
COPY --from=ghcr.io/yardquit/mgem-packages:<tag> /rpms /rpms
```

## Files

| File | What it does |
| --- | --- |
| `packages/sources` | Every program with its version, address and checksum, in the order they are built |
| `packages/cmake-project.spec` | The recipe for all programs built with CMake |
| `packages/gliff.spec` | The recipe for Gliff, which is written in Rust |
| `packages/build-requires` | What Fedora has to provide for building |
| `packages/build-rpms.sh` | Fetches, checks and builds all of it |

## Build

Podman is all that is needed:

```bash
./scripts/build.sh
./tests/install.sh localhost/mgem-packages:<tag>
```

The second installs the packages in a fresh Fedora, starts the programs and builds
a small plugin.

## New versions

`./scripts/bump-sources.sh hyprland`, `quickshell` or `gliff` moves that group in
`packages/sources` to the newest releases. Build and test before pushing it.

## License

The recipes are under the [MIT license](LICENSE) and began in
[Niwaniwa](https://github.com/YardQuit/niwaniwa). Each program keeps its own.
