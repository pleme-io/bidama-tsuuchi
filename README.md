# bidama-tsuuchi

tsuuchi (通知): notification — a message to a person: composed, sent by mail once, and read back in a test

tsuuchi (通知): a blue bidama: notification — a message to a person: composed, sent by mail once, and read back in a test

## Use

In a project's Bluefile:

```
source("bidama-tsuuchi", "github:pleme-io/bidama-tsuuchi", "bidamas")
```

Then run `blue lock .` and load it from a `.b` file:

```
use("tsuuchi", ...)
```

## Develop

```
nix flake check
BLUE_PATH=bidamas blue test bidamas/tsuuchi/tsuuchi.b
```

`nix flake update blue` takes a new blue.

## Regenerate

The locks and the catalogue are generated, never edited:

```
blue lock . bidamas/*/
nix flake lock
nix run .#regen
```

`bidamas/`, `heni/`, `gen/test-beside.baseline`, `Bluefile.lock` and `flake.lock` belong to this repository; every other file is rendered by repo-forge from this repository's `(defrepo bidama-tsuuchi ...)` row in pleme-io/repo-forge `repos.lisp`; `repo-forge check --catalog repos.lisp --only bidama-tsuuchi` says where it drifted.

## History

Split from pleme-io/blue's `bidamas/tsuuchi` with its history.
