# dotfiles

Each top-level directory except `misc`, `utilities` and `tests` is a stow package, linked into `~` by `install.sh`.

## install.sh

- After changing `install.sh`, run `tests/install_test.sh`. It links configs into a scratch home and never runs sudo, so it is safe to run anywhere.
- Every step must be safe to rerun on a machine that is already set up: check before installing, and report a problem instead of stopping the run.
- A new stow package goes in `PACKAGES` and in the component that sets it up; a new component goes in `COMPONENTS` and in the usage text.
