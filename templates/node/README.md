# This project's CI (localci)

One script per stage, run by `localci run`:

- `NN-name.sh` runs in a container (header `# localci.image:` or `# localci.containerfile:`), or on
  the host with `# localci.runner: host` (for stages that start their own containers).
- `NN-name.ps1` runs in the localci Windows VM.
- Same `NN` = run in parallel. Groups run in order and stop at the first failure.
- Each stage starts from a clean copy of the working tree. Pass files on with `$LOCALCI_ARTIFACTS`.
- Logs and artifacts: `.localci/runs/latest/`.
