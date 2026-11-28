# CI runners

Clipkeep's workflows run on two kinds of runners: GitHub-hosted runners and a local self-hosted
runner. This page says which job runs where and how the local runner is set up.

## Which job runs where

| Workflow | Runner | Why |
| --- | --- | --- |
| [`ci.yml`](../.github/workflows/ci.yml) | `macos-15` (GitHub-hosted) | Builds and tests the Swift package with macOS tooling. |
| [`release.yml`](../.github/workflows/release.yml) | `macos-15` (GitHub-hosted) | Signs the app with a Keychain identity and needs macOS. |
| [`docs-drift.yml`](../.github/workflows/docs-drift.yml) | Local runner for pull requests from this repository, `ubuntu-latest` for fork pull requests | Needs only Go and git, so it runs on Linux. |

The local runner is a Linux container. A job that needs macOS, the Keychain or signing cannot move
there and stays on a GitHub-hosted macOS runner.

## The local runner

The runner registers itself for this repository and takes one job at a time. Three replicas run in
parallel. Each one is ephemeral: after a single job it deregisters and the container restarts as a
fresh runner, so no workspace or tool cache survives between jobs.

| Label | Meaning |
| --- | --- |
| `self-hosted`, `Linux`, `X64` | Set by the runner itself. |
| `local`, `laptop`, `docker`, `debian` | Set by `RUNNER_LABELS` below. |

Select it in a workflow with `runs-on: [self-hosted, local, debian]`.

### Compose service

```yaml
runner-clipkeep:
  image: myoung34/github-runner:latest
  restart: unless-stopped
  deploy:
    replicas: 3
  environment:
    REPO_URL: "https://github.com/JtheGunner/clipkeep"
    ACCESS_TOKEN: ${GITHUB_PAT_CLIPKEEP}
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

`GITHUB_PAT_CLIPKEEP` is read from the environment of the host and never committed. It is a
fine-grained personal access token limited to this repository with the repository permission
**Administration: Read and write**, which the runner needs to register itself.

`DISABLE_AUTO_UPDATE` is set, so the runner version only changes when the image is updated. Pull a
newer image regularly.

## Pull requests from forks

This repository is public, so anyone can open a pull request from a fork. The workflow selects the
runner from where the pull request comes from:

```yaml
runs-on: ${{ github.event.pull_request.head.repo.full_name == github.repository && fromJSON('["self-hosted","local","debian"]') || 'ubuntu-latest' }}
```

Pull requests from this repository run on the local runner. Pull requests from a fork run on
`ubuntu-latest`, so code from outside never runs on the local machine.

> [!WARNING]
> The runner container mounts the Docker socket of the host. A job on it can start containers with
> access to the host, which is effectively root access. Never run untrusted code there.

## Adding a job

1. If the job runs on Linux, use the expression above, or `runs-on: [self-hosted, local, debian]` for
   a workflow that never runs for fork pull requests (for example `push` to `main`).
2. If the job needs macOS, keep it on a GitHub-hosted macOS runner.
3. Add the job to the table at the top of this page.

Do not give a job that handles secrets or runs for fork pull requests the self-hosted label.

## When the runner is offline

A job that asks for the local runner waits in the queue until a runner comes online. This happens
when the laptop is off or the containers are stopped. A workflow expression cannot tell whether a
runner is online, so there is no automatic fallback. To run a stuck pull request anyway, change its
`runs-on` to `ubuntu-latest` in that pull request.
