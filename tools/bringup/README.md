# bringup

`bringup` converts the legacy HTML manuals of OCaml 3.07 to 4.11, as produced by
Hevea and ocamldoc, to the layout of the 5.5 manual. It adds sidebar navigation,
moves `libref/` and `compilerlibref/` to `api/`, installs the 5.5 stylesheet,
scripts, and logo, and builds the searchable API index. Each build is verified
before it replaces anything; see `ROLLOUT.md` for what the verification checks.

## Requirements

- an opam switch with OCaml 5.3 or later
- `node` in `PATH`: verification syntax-checks the generated `api/index.js`
- `git` and `tar`, for `--from-git`

## Build

```sh
cd tools/bringup
opam install --deps-only .
opam exec -- dune build
opam exec -- dune test
```

The executable is `tools/bringup/_build/default/bin/main.exe`. Builds must run
inside the repository: the tool finds the repository root by looking for
`5.5/manual.css`, unless `--reference-root` is given. `--verify` runs from
anywhere.

## Usage

The examples run from the repository root, with
`B=tools/bringup/_build/default/bin/main.exe`.

Rebuild a version in place from the raw manual on `main` (3.12 to 4.11):

```sh
$B --version 4.11 --from-git main --in-place
```

Build into another directory instead (default: `_bringup_out/VERSION`):

```sh
$B --version 4.11 --from-git main --dst /tmp/out/4.11
```

Verify an existing tree:

```sh
$B --verify 4.11
```

When verification fails, nothing is replaced: the tool lists the problems and
keeps the staged output in `.bringup-stage-PID/` next to the destination.

### 3.07 to 3.11

These versions are not on `main`. Their raw source is the official HTML
archive kept in each version directory, plus the release notes and reference
manual files next to it:

```sh
v=3.08
src=$(mktemp -d)
tar -xzf "$v/ocaml-$v-refman.html.tar.gz" -C "$src"
mv "$src/htmlman" "$src/$v"
cp -r "$v/notes" "$src/$v/"
cp "$v"/ocaml-$v-refman.* "$src/$v/"
$B --version $v --src "$src/$v" --dst "$v"
```

## Checking reproducibility

The output is deterministic. Rebuilding from the same source reproduces the
committed tree byte for byte, which is the regression check for any change to
the tool:

```sh
$B --version 4.11 --from-git main --dst /tmp/check/4.11
diff -r 4.11 /tmp/check/4.11
```
