# CI runners

ClipKnot's workflows run on GitHub-hosted runners and on local self-hosted runners. This page says
which job runs where and how the local runners are set up.

## Which job runs where

| Workflow | Pull requests from this repository | Everything else | Why |
| --- | --- | --- | --- |
| [`ci.yml`](../.github/workflows/ci.yml) | Local macOS runners **and** `macos-15` (GitHub-hosted) | `macos-15` (GitHub-hosted): fork pull requests and pushes to `main` | Builds and tests the Swift package, so it needs macOS. |
| [`docs-drift.yml`](../.github/workflows/docs-drift.yml) | Local Linux runner | `ubuntu-latest` (GitHub-hosted): fork pull requests | Needs only Go and git. |
| [`release.yml`](../.github/workflows/release.yml) | `macos-15` (GitHub-hosted), always | | Signs `ClipKnot.app` with the release identity and publishes it. It uses the signing secrets and runs on a clean runner for every release. |

## Local runners

Both kinds are registered for this repository. A workflow selects them by label.

| Runners | Names | Labels | Select with |
| --- | --- | --- | --- |
| Linux container, 3 replicas | `dev-worker-tp-…` | `self-hosted`, `Linux`, `X64`, `local`, `laptop`, `docker`, `debian` | `[self-hosted, local, debian]` |
| macOS, 3 runners | `Mac-Studio-1`, `Mac-Studio-2`, `Mac-Studio-3` | `self-hosted`, `macOS`, `ARM64` | `[self-hosted, macOS]` |

`self-hosted`, the operating system and the architecture are set by the runner itself. The other
labels of the Linux runner come from `RUNNER_LABELS` below.

### Linux runner

The runner registers itself for this repository and takes one job at a time. Each replica is
ephemeral: after a single job it deregisters and the container restarts as a fresh runner, so no
workspace or tool cache survives between jobs.

```yaml
runner-clipknot:
  image: myoung34/github-runner:latest
  restart: unless-stopped
  deploy:
    replicas: 3
  environment:
    REPO_URL: "https://github.com/JtheGunner/clipknot"
    ACCESS_TOKEN: ${GITHUB_PAT_CLIPKNOT}
    RANDOM_RUNNER_SUFFIX: "true"
    RUNNER_NAME_PREFIX: "dev-worker-tp"
    RUNNER_LABELS: "local,laptop,docker,debian"
    EPHEMERAL: "true"
    DISABLE_AUTO_UPDATE: "true"
    RUNNER_WORKDIR: /tmp/runner
  volumes:
    - /var/run/docker.sock:/var/run/docker.sock
  tmpfs:
    - /tmp/runner:size=4g,exec
    - /opt/hostedtoolcache:exec
```

`GITHUB_PAT_CLIPKNOT` is read from the environment of the host and never committed. It is a
fine-grained personal access token limited to this repository with the repository permission
**Administration: Read and write**, which the runner needs to register itself.

`DISABLE_AUTO_UPDATE` is set, so the runner version only changes when the image is updated. Pull a
newer image regularly.

### macOS runners

The macOS runners run directly on a Mac, one launchd service per runner. They are not ephemeral:
they stay registered between jobs, so the workspace and the Homebrew state persist.

A job from `ci.yml` needs the Swift toolchain and [Homebrew](https://brew.sh) on the machine: it
installs `swift-format` with `brew` and builds and tests with `swift`. The runner service must have
Homebrew on its `PATH`. The tests also create and delete items in the Keychain of the user that runs
the service.

Two settings decide whether the job passes:

| Setting | Requirement | Failure otherwise |
| --- | --- | --- |
| Runner package | Use the `arm64` package on Apple silicon. | The `x64` package runs under Rosetta, and `swift build` fails with `xcrun: error: unable to load libxcrun ... missing compatible architecture`, because the Command Line Tools have no x86_64 slice. |
| `SessionCreate` in the service plist | Remove it. | `svc.sh install` writes `SessionCreate` into `~/Library/LaunchAgents/actions.runner.<owner>-<repo>.<name>.plist`. It starts the runner in a new security session without access to the login Keychain, so every Keychain test fails with `-25308` (`errSecInteractionNotAllowed`), even when the Keychain is unlocked. |

Install the runner as the user that stays logged in, then fix the plist. Run `svc.sh` without
`sudo`, so the service is a LaunchAgent in the `gui/<uid>` domain:

```sh
cd ~/Github/runner-1   # the runner directory
./svc.sh install && ./svc.sh start

plist=~/Library/LaunchAgents/actions.runner.JtheGunner-clipknot.Mac-Studio-1.plist
launchctl bootout gui/$(id -u) "$plist"
/usr/libexec/PlistBuddy -c "Delete :SessionCreate" "$plist"
launchctl bootstrap gui/$(id -u) "$plist"
```

Running `svc.sh install` again writes `SessionCreate` back, so repeat the fix after a reinstall. The
login Keychain must be unlocked, so the user needs to be logged in, for example through automatic
login.

## Pull requests from forks

This repository is public, so anyone can open a pull request from a fork. The workflows select the
runner from where the pull request comes from. For `docs-drift.yml`:

```yaml
runs-on: ${{ github.event.pull_request.head.repo.full_name == github.repository && fromJSON('["self-hosted","local","debian"]') || 'ubuntu-latest' }}
```

`ci.yml` also runs for pushes to `main`, which have no pull request, so it checks the event too. It
builds pull requests from this repository twice, with a matrix of check names:

| Check | Pull requests from this repository | Fork pull requests and pushes to `main` |
| --- | --- | --- |
| `build-test` | Local macOS runners | `macos-15` |
| `build-test-macos-15` | `macos-15` | Does not run |

```yaml
check: ${{ fromJSON(github.event_name == 'pull_request' && github.event.pull_request.head.repo.full_name == github.repository && '["build-test","build-test-macos-15"]' || '["build-test"]') }}
runs-on: ${{ matrix.check == 'build-test' && github.event_name == 'pull_request' && github.event.pull_request.head.repo.full_name == github.repository && fromJSON('["self-hosted","macOS"]') || 'macos-15' }}
```

The local runners and `macos-15` have different Swift compilers. Pushes to `main` build only on
`macos-15`, so the second run shows before the merge what that older compiler rejects. The ruleset of
`main` requires `build-test`; renaming that check needs the ruleset changed too.

Only pull requests from this repository run on the local runners. Everything else runs only on
GitHub-hosted runners, so code from outside never runs on the local machines.

> [!WARNING]
> The Linux runner container mounts the Docker socket of the host. A job on it can start containers
> with access to the host, which is effectively root access. The macOS runners run jobs as the
> user that owns the runner service. Never run untrusted code on either.

## Adding a job

1. If the job runs on Linux, use the `docs-drift.yml` expression. If it needs macOS, use the `ci.yml`
   `runs-on` expression without the `matrix.check` condition. For a workflow that never runs for
   fork pull requests (for example `push` to `main`), the label set alone is enough.
2. Keep jobs that use secrets, such as signing keys or tokens, on a GitHub-hosted runner.
3. Add the job to the table at the top of this page.

Never give a job that runs for fork pull requests a self-hosted label.

## When a runner is offline

A job that asks for a local runner waits in the queue until one comes online. This happens when the
laptop is off, the containers are stopped or the Macs are asleep. A workflow expression cannot tell
whether a runner is online, so there is no automatic fallback. To run a stuck pull request anyway,
change its `runs-on` to the GitHub-hosted runner in that pull request.
