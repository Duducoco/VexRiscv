# VexRiscv Submodule Guidelines

## Project Structure

- `src/main/scala/vexriscv/` contains the SpinalHDL CPU pipeline, services, plugins (`plugin/`), and configurations (`demo/`, including `GenFull.scala`).
- `src/test/scala/` and `src/test/cpp/` contain ScalaTest suites and Verilator C++ harnesses.
- `tools/install/sbt/` provides the local `sbt` installation (gitignored), and root `VexRiscv.v` holds the generated `GenFull` RTL fallback.

## Workspace Integration (`PreCov-Lab`)

- Unified VCS compilation (`genfull_corpus_tb.dut`), simulation, and binary coverage collection live in workspace `../dv/vcs/VexRiscv/run.sh` (using `dv/out/builds/VexRiscv/rtl/VexRiscv.v` when `GENFULL_RTL` is set).
- Regenerate `GenFull` Verilog when needed via `./tools/install/sbt/bin/sbt "runMain vexriscv.demo.GenFull"`.

## Coding Style

- Use two-space Scala indentation, `UpperCamelCase` for types, `lowerCamelCase` for methods/values, and the `Plugin` suffix for CPU plugins.
