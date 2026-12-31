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

The programs are these packages:

| Package | What is in it |
| --- | --- |
| `mgem-hyprland` | Hyprland with its libraries, dialogs and desktop portal, for MGEM alone |
| `quickshell`, `cpptrace` | Quickshell and a library it needs |
| `gliff` | Gliff |

`mgem-hyprland` keeps to the folder `/usr/lib64/mgem/hyprland`. It adds no entry to the
login screen and no command to the usual places, so a Hyprland from elsewhere, older or
newer, can be installed, updated and removed beside it. The commands are in `bin` there.
A plugin finds the headers of `mgem-hyprland-devel` with
`PKG_CONFIG_PATH=/usr/lib64/mgem/hyprland/lib64/pkgconfig:/usr/lib64/mgem/hyprland/share/pkgconfig`.
It takes the place of `hyprland-0.57.2-1.mgem` and the libraries, dialogs and portal that
this repository built with it before, and of no other package.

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
| `packages/mgem-hyprland.spec` | Makes one package of Hyprland and what belongs to it |
| `packages/mgem-hyprland.release` | Its release number, and the sum of what went into it |
| `packages/patches/<name>/` | Changes to a program built with CMake |
| `packages/build-requires` | What Fedora has to provide for building |
| `packages/build-rpms.sh` | Fetches, checks and builds all of it |
| `scripts/check-security.sh` | Looks for security faults in the pinned versions |

## Build

Podman is all that is needed:

```bash
./scripts/build.sh
./tests/release.sh
./tests/install.sh localhost/mgem-packages:<tag>
./tests/beside.sh localhost/mgem-packages:<tag>
```

`release.sh` checks how the release number of `mgem-hyprland` is kept. `install.sh`
installs the packages in a fresh Fedora, starts the programs and builds
a small plugin. `beside.sh` installs, updates and removes a made-up Hyprland from elsewhere
beside MGEM's, in either order, and checks that neither changes the other.

## New versions

`./scripts/bump-sources.sh hyprland`, `quickshell` or `gliff` moves that group in
`packages/sources` to the newest releases. Build and test before pushing it.

`mgem-hyprland` gets a new release number each time, as `mgem-frame` in MGEM asks for that
very build and has to be built again. For `hyprland` the command above sees to it. After a
change by hand of a part, a patch or a spec the build stops until you run
`./scripts/raise-release.sh`. Run it too in the cases that the build cannot tell by itself:
when Fedora has a new version of a library that Hyprland links to, such as a new number in
a name like `libinput.so.10`, and after a change in `packages/build-requires` or in the
options for `rpmbuild` in `packages/build-rpms.sh` that alters the package.

## Security notices

Each night GitHub runs `./scripts/check-security.sh`, which needs only curl, jq and the
network. It asks each program's repository for its security advisories, asks
[OSV](https://osv.dev) about the pinned version, and reads the notes of newer releases for
words of a security fix. Each new hit becomes an issue, assigned to the repository's owner,
and is not opened again once closed. A run that cannot ask one of the places fails, and
GitHub mails that too. Silence is no proof that a version is sound: many faults are never
recorded. `./tests/security.sh` checks the two scripts on made-up answers.

GitHub switches off scheduled workflows, the nightly build as well, in a public repository
with no activity for 60 days. They are switched on again on the Actions page.

## License

The recipes are under the [MIT license](LICENSE) and began in
[Niwaniwa](https://github.com/YardQuit/niwaniwa). Each program keeps its own.
