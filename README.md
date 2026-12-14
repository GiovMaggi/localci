# localci

Run your CI on your own Linux machine instead of GitHub Actions. It's free, has no minute or storage
quotas, and needs no account. Your cores do the work and caches stay warm, so it's fast.

- **Linux jobs** run in rootless **Podman** containers. Each stage starts from a clean copy of your
  working tree.
- **Windows jobs** run in a real **Windows VM**. The VM is a KVM virtual machine in a container
  ([dockur/windows](https://github.com/dockur/windows)) that localci sets up and manages for you.
- **Parallel stages**, a shared download cache (npm, pip, cargo, Go, Gradle, Electron), logs and
  build artifacts for every run, and a desktop notification when a run finishes.
- An optional **pre-push hook** runs the pipeline before every `git push`.

Works on **Arch-based** (Arch, CachyOS, Manjaro, EndeavourOS), **Fedora-based** (Fedora, RHEL,
Rocky, Alma, Nobara) and **Debian-based** (Debian, Ubuntu, Mint, Pop!_OS) distros.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/GiovMaggi/localci/main/install.sh | bash
```

The installer:
- installs Podman, git and OpenSSH with your package manager;
- gives your user rootless-container sub-IDs and KVM access;
- puts `localci` in `~/.local/bin`;
- runs `localci doctor` to check the setup.

Update later with `localci update`.

## Use

```sh
cd your-project
localci init           # creates .localci/ with an example pipeline (Node.js or generic)
localci run            # runs it
localci hook install   # optional: run it before every git push (skip once: git push --no-verify)
```

`localci run` shows a line per stage and, when a stage fails, the end of its log. Every run keeps
its logs and artifacts in `.localci/runs/<id>/`, and `.localci/runs/latest` points to the newest
run. That folder is added to `.gitignore`, and only the last 10 runs are kept.

| Command | What it does |
|---|---|
| `localci run [word...]` | run the pipeline, or only the stages whose name contains a word |
| `localci run -v` | stream every stage's output (stages then run one at a time) |
| `localci run -k` | keep going after a failed group |
| `localci run --require-windows` | require the Windows VM when the pipeline has Windows stages |
| `localci list` | show the stages, their runner and image |
| `localci logs [stage]` | the latest run's logs |
| `localci doctor` | check the setup |
| `localci clean` | delete the shared download cache |

## The pipeline: `.localci/`

Each stage is one script in `.localci/`:

```
.localci/
  10-linux.sh            # runs in a container
  10-windows-build.sh    # same number: runs in parallel with 10-linux
  20-fedora.sh           # runs after group 10 passed
  30-windows.ps1         # runs in the Windows VM
  linux.Containerfile    # a custom image for stages that use it
```

- **Order:** groups run in number order. Stages with the same number run in parallel. The run stops
  at the first failed group, unless you pass `-k`.
- **Clean start:** each stage gets its own copy of your working tree (tracked files plus untracked,
  non-ignored ones; uncommitted changes included). It runs as `bash -e`, so any failing command
  fails the stage.
- **Passing files on:** copy outputs into `$LOCALCI_ARTIFACTS` (`/artifacts` in containers). Later
  stages, and you, find them there.
- **Variables:** `CI=true`, `LOCALCI=1`, `LOCALCI_STAGE`, `LOCALCI_COMMIT`, `LOCALCI_BRANCH`.

You configure a stage with comments at the top of its script:

```sh
#!/bin/bash
# localci.image: docker.io/library/node:22-bookworm
# localci.timeout: 30m
npm ci
npm test
```

Use `# localci.containerfile: linux.Containerfile` to build a custom image from `.localci/`.
Use `# localci.runner: host` for a stage that runs directly on the host and
`# localci.devices: /dev/kvm /dev/fuse` to give a container access to specific devices.

Tool caches are shared between runs and projects through one Podman volume. That's why the second
run is much faster than the first.

## Windows VM (optional)

```sh
localci windows setup     # once: downloads and installs Windows 11 by itself (20-40 min)
```

During setup, localci:
- creates a Windows 11 VM (4 CPUs, 6 GB RAM, 64 GB disk; change these with `--cpus`, `--ram`,
  `--disk`, or pick another version with `--version 10`);
- installs OpenSSH Server, Node.js LTS and Git in the VM;
- sets up key-based SSH to it on `127.0.0.1:2222`.

After setup, `localci run` boots the VM when a pipeline has `.ps1` stages, copies the work tree and
artifacts into the VM, runs the stage in PowerShell, copies the artifacts back, and shuts the VM
down again. Set `LOCALCI_WINDOWS_KEEP=1` to leave it running.

For stages that test screenshots, installers, or graphical apps, add
`# localci.desktop: true` to run PowerShell in the VM's logged-in desktop session.

Without a VM, `.ps1` stages are skipped with a note. `--require-windows` (or
`LOCALCI_REQUIRE_WINDOWS=1`) makes a missing VM fail the run instead.

`localci windows status | start | stop | ssh | view | destroy`: `view` opens the VM's screen in
your browser.

The VM needs hardware virtualization (`/dev/kvm`). Use it only on your own machine for testing your
own software, and follow Microsoft's license terms for Windows.

## Telling an AI coding agent to use it

Paste this into your coding assistant in a project.

> This project uses **localci** for CI instead of GitHub Actions (it's installed: `localci --help`,
> docs: https://github.com/GiovMaggi/localci). Set up `.localci/` for this project: one stage script
> per CI job, `NN-name.sh` for Linux containers (pick the image with `# localci.image:` or a
> `.localci/*.Containerfile` with `# localci.containerfile:`, `# localci.runner: host` for stages
> that start containers themselves) and `NN-name.ps1` for Windows. Add `# localci.desktop: true`
> for stages that need the Windows desktop.
> Same NN runs in parallel. Pass build outputs between stages through `$LOCALCI_ARTIFACTS`. Cover
> what a real CI would: install, lint, tests, builds/packages for every platform we ship, and
> smoke-testing the built app where possible. If a `.github/workflows` CI exists, port every job to
> localci and switch the workflow to manual-only (`on: workflow_dispatch`). Then run `localci run`,
> fix anything that fails (in the project, not by weakening the CI), and install the pre-push hook
> with `localci hook install`. From now on, before every push or release, run `localci run` and only
> push when it passes; when it fails, read `.localci/runs/latest/logs/` and fix it.

## License

MIT
