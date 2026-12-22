<div align="center">

<img src="landing/public/logo.png" width="148" alt="Container Desktop icon: a white container standing on a clear glass one" />

# Container Desktop

**The Mac app for Apple's container runtime.**

A native macOS app for [Apple's `container` runtime](https://github.com/apple/container): run, inspect, and manage containers, images, volumes, networks, and machines, launch whole Compose stacks, browse and edit the files inside a container, and bring your containers over from Docker with their data.

![macOS 26 Tahoe+](https://img.shields.io/badge/macOS-26%20Tahoe%2B-1d1d1f?logo=apple&logoColor=white)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-0a84ff)
![License](https://img.shields.io/badge/license-Apache%202.0-555)
[![Latest release](https://img.shields.io/github/v/release/marcelbaklouti/container-desktop?color=0a84ff&label=download)](https://github.com/marcelbaklouti/container-desktop/releases/latest)

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="landing/public/yard/hero-dark.webp" />
    <img src="landing/public/yard/hero.webp" width="620" alt="Six painted shipping containers stacked in three layers, each with the logo, image name, and port of one service" />
  </picture>
</p>

<p align="center">
  <a href="https://container-desktop.vercel.app"><b>See it move on the website</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/marcelbaklouti/container-desktop/releases/latest"><b>Download for macOS</b></a>
</p>

<p align="center">
  <img src="landing/public/screens/Container.png" width="900" alt="Container Desktop, the Containers view with live stats and the inspector" />
</p>

## Why Container Desktop

Apple's `container` runtime is fast and native, but it ships as a command-line tool. Container Desktop is the graphical surface it doesn't have: a real SwiftUI app (no Electron) that drives the same `container` CLI you already use, so everything you do in the app matches the terminal exactly. No accounts, no tracking, no license fees.

## Every container gets its own Linux kernel

Docker Desktop runs all containers inside one Linux virtual machine, so they share its kernel. Apple's runtime starts a small virtual machine for each container, with its own kernel and its own IP address. Container Desktop runs on top of that.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="landing/public/yard/kernels-dark.webp" />
    <img src="landing/public/yard/kernels.webp" width="620" alt="Six containers, each inside its own glass box on its own base labeled Its own Linux kernel" />
  </picture>
</p>

## Stacks, first class

Compose projects are not just labels here. Stacks are their own area in the sidebar: every project is one unit you can start, stop, and relaunch together, with per-service status at a glance.

- **Combined logs** stream from every service into one view, color-coded per service, with filtering, search, and a pop-out window.
- **Launch your compose file**: volumes, networks, dependency order, `build:` sections, profiles, `include`, `extends`, health checks, and variables from `.env`, with progress per service.
- **Services find each other by name**, as they do in Docker.
- **Docker-parity labels** mean stacks you started elsewhere group correctly too.

<p align="center">
  <img src="landing/public/screens/Stacks.png" width="900" alt="The Stacks area with a running project and combined per-service logs" />
</p>

## Leave Docker in an afternoon

Pick the containers or whole stacks you want, and Container Desktop recreates them on Apple's runtime with their images, settings, and the data in their volumes. Each original stops before its data is copied, so a database arrives in one piece. If anything goes wrong, the original runs in Docker again. Nothing in Docker is ever deleted.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="landing/public/yard/migration-dark.webp" />
    <img src="landing/public/yard/migration.webp" width="620" alt="Three stopped containers in Docker on the left, and their running copies on Apple’s runtime on the right" />
  </picture>
</p>

<p align="center">
  <img src="landing/public/screens/Migration.png" width="900" alt="The migration sheet listing Docker containers ready to move" />
</p>

## A Finder for the inside of your containers

Open any running container and look around as you would on your Mac. Folders unfold in place, columns sort, and a dot marks what changed since the image was built. Edit a config file and save it, press Space for Quick Look, or drag files in and out. Volumes open the same way.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="landing/public/yard/files-dark.webp" />
    <img src="landing/public/yard/files.webp" width="620" alt="An orange container with its long wall open. A config file has come out of a folder inside and shows a new line" />
  </picture>
</p>

<p align="center">
  <img src="landing/public/screens/Files.png" width="760" alt="The Files tab of a container window with changed files marked" />
</p>

## Crashed containers start again

Apple's runtime leaves a container stopped once its process ends. Container Desktop starts it again by the restart policy you choose: after 100 milliseconds, then after twice as long each time, up to a minute. This works while the app is open; the menu bar is enough.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="landing/public/yard/restart-dark.webp" />
    <img src="landing/public/yard/restart.webp" width="560" alt="Three running containers with green lamps. The one in front has just come back after a crash" />
  </picture>
</p>

## Everything you can do

- **Containers**: run with a full options sheet (ports, volumes, environment, networks, resources, and Intel images via Rosetta), inspect, duplicate into a prefilled Run sheet, or copy any container as a `container run` command. Paste a `docker run` command to fill in the sheet. Searchable logs with follow and save, live charts, a terminal, restart policies, and health checks.
- **Images**: search Docker Hub and choose a version, or pull by reference, build from a Dockerfile with live output, tag, push to any registry you are signed into, import and export tar archives, view history, and prune with confidence, because every image shows whether a container actually uses it.
- **Networks and volumes**: see real on-disk usage and exactly which containers use what. Browse, copy, back up, and restore volumes.
- **Machines**: complete, persistent Linux systems next to your containers. Create them with the CPU, memory, and image you want, change them later, and open a shell.
- **Kubernetes**: create a local cluster (needs `container` 1.8 or later).
- **Registries**: sign in once to pull and push private images.
- **Builder**: the build VM on screen, with status and one-click stop and start. Image builds boot it automatically when needed.
- **System**: daemon start and stop, local DNS domains so containers are reachable at `name.domain`, disk usage with a clear list of what can be freed, defaults for new containers, and the system log.
- **Menu bar and notifications**: live summary, quick actions per stack and container while the main window stays closed, and alerts when something exits unexpectedly.
- **Keyboard-first**: ⌘K goes to any container, stack, image, or volume, ⌘1 through ⌘9 switch areas, and ⌘N creates in every area.
- **Shortcuts and Spotlight**: start, stop, and restart containers from your own shortcuts.
- **Guided setup and verified updates**: missing the `container` CLI? The app installs Apple's signed release for you. Updates stage in the background and apply with one click, and the app only ever accepts packages signed and notarized by Apple.

<p align="center">
  <img src="landing/public/screens/Menubar.png" width="380" alt="The menu bar popover with per-stack and per-container quick actions" />
</p>

## What it does not do yet

- Restart policies and health checks are carried out by the app, so they pause while Container Desktop is not running.
- There is no Docker API, so tools that talk to the Docker engine directly still need Docker.

## Screenshots

| | |
| --- | --- |
| ![Docker Hub](landing/public/screens/Download.png) | ![Stats](landing/public/screens/Stats.png) |
| **Docker Hub**: find an image, pick a version, run it | **Stats**: processor, memory, network, and disk, live |
| ![Images](landing/public/screens/Images.png) | ![Machines](landing/public/screens/Machines.png) |
| **Images**: pull, build, push, import and export, history | **Machines**: complete Linux systems, with a shell |
| ![Networks](landing/public/screens/Networks.png) | ![Volumes](landing/public/screens/Volumes.png) |
| **Networks**: isolation with member lists | **Volumes**: real on-disk usage and cross-references |
| ![Go To](landing/public/screens/GoTo.png) | ![System](landing/public/screens/System.png) |
| **Go To**: ⌘K, a few letters, and you are there | **System**: storage, defaults, local domains, updates |

## Requirements

- **Apple Silicon** Mac
- **macOS 26 Tahoe** or later
- Apple's [`container`](https://github.com/apple/container) CLI (1.8.0 recommended, 1.0.0 or later works). Container Desktop can install and update it for you.

## Install

1. Download the latest **`.dmg`** from the [Releases page](https://github.com/marcelbaklouti/container-desktop/releases/latest).
2. Drag **Container Desktop** to your Applications folder and open it.
3. On first launch, if the `container` CLI isn't installed, Container Desktop offers to download and install Apple's official, signed release for you (with an administrator prompt). Then start the container system from the app or the menu bar.

Want something real to try immediately? Launch the [Meridian example stack](examples/meridian): Postgres with pgvector, Valkey, RabbitMQ, Meilisearch, RustFS, and Mailpit, all arm64 native, in one compose file.

## Not affiliated with Apple

Container Desktop is an independent, open-source project and is **not affiliated with, endorsed by, or sponsored by Apple Inc.** Apple, macOS, and Apple Silicon are trademarks of Apple Inc. The app is native in look and feel but does not use Apple's logo or trade dress.

## License

[Apache License 2.0](LICENSE). Product logos in the app identify the software in an image and belong to their owners; see [Third-Party Notices](THIRD-PARTY-NOTICES.md).

---

## For contributors

The app is a hand-maintained `Containers.xcodeproj` (Xcode 26.6, Swift 6, macOS 26 target). The landing page lives in [`landing/`](landing/) (Next.js). What changed in each version is in the [CHANGELOG](CHANGELOG.md).

```sh
# Build the app (CLI)
xcodebuild -project Containers.xcodeproj -scheme Containers -configuration Debug build CODE_SIGNING_ALLOWED=NO
# Tests
xcodebuild test -project Containers.xcodeproj -scheme Containers -destination 'platform=macOS'
```

Cutting a release, with Developer ID signing, notarization, the DMG, and the GitHub release the in-app updater reads, is documented in [`RELEASE.md`](RELEASE.md) and automated by [`scripts/release.sh`](scripts/release.sh).

### References

- Apple container: [repo](https://github.com/apple/container) · [releases](https://github.com/apple/container/releases) · [CLI reference](https://github.com/apple/container/blob/main/docs/command-reference.md) · [technical overview](https://github.com/apple/container/blob/main/docs/technical-overview.md)
- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (embedded PTY) · [Swift Charts](https://developer.apple.com/documentation/charts) · [Observation](https://developer.apple.com/documentation/observation)
- [Developer ID & notarization](https://developer.apple.com/developer-id/) · [create-dmg](https://github.com/create-dmg/create-dmg)
