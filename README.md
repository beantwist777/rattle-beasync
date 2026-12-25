# beasync

`beasync`, an async runtime for the language Rattle, with its tests and an example. Its layout and rules are those of a package of
[fundamentals](https://github.com/rattlebell/fundamentals), except for what is named below.

| Path                   | What it holds                                                        |
| ---------------------- | -------------------------------------------------------------------- |
| `packages/beasync`     | the package; its [README](packages/beasync/README.md) has the API    |
| `tests`                | the test program, private: one module for each part of the package   |
| `examples/echo_server` | a TCP server, private                                                |
| `scripts/check.sh`     | the one check: packs, builds, and runs all of the above              |

## Checking it

```sh
scripts/check.sh
```

It needs `bell`, and Docker on any machine that is not x86-64 Linux. It builds without proofs. The proofs are checked by
`bell check` in `tests/`, which needs x86-64 Linux, Bazel, and the proof kit (`bell toolchain install --proof-kit`).

## Where it departs from the rules of fundamentals

- **The name has no scope.** A package of fundamentals is named `rattlebell__<folder>`.
- **The root is in the Rust dialect,** so its functions are unconfined: timers, sockets, and threads are IO.
- **One `unsafe` block,** in `src/descriptor.rt`: it takes ownership of a descriptor that Linux has just opened. `std` has no
  safe way to do that, and its `TcpStream::connect` blocks.
