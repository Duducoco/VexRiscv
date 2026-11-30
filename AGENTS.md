# Repository Guidelines

## Project Structure

VexRiscv is a configurable RISC-V CPU written in Scala with SpinalHDL. The pipeline and services live under `src/main/scala/vexriscv/`, CPU features under `src/main/scala/vexriscv/plugin/`, and CPU and SoC configurations under `src/main/scala/vexriscv/demo/`. Scala test suites live in `src/test/scala/`, and Verilator harnesses and firmware fixtures live in `src/test/cpp/`. Regression and board build scripts are in `scripts/`. See `README.md` and `doc/` for setup and integration instructions, and `assets/` for supporting media.

## Build and Development

Use JDK 11 to match GitHub Actions. Install sbt for Scala builds and put Verilator on `PATH` for simulation. Initialize the repository submodules with `git submodule update --init --recursive`.

- `sbt compile` compiles the Scala and SpinalHDL sources.
- `sbt "runMain vexriscv.demo.GenFull"` generates Verilog for the full CPU configuration.
- `sbt "+test:compile"` compiles tests for both configured Scala versions.
- `make -C scripts/regression regression_random_baremetal` runs the bare-metal regression target used in CI. The same directory provides Dhrystone, machine-mode OS, and Linux targets.

## Coding Style and Naming

Use two spaces for Scala indentation and match nearby SpinalHDL code. Use `UpperCamelCase` for types, `lowerCamelCase` for methods and values, and the `Plugin` suffix for CPU plugins, as in `MstatushPlugin`. Keep file names aligned with their primary classes and follow the surrounding signal naming conventions.

## Testing

Follow the existing ScalaTest `AnyFunSuite` patterns and use names that identify the feature or workload, such as `TestIndividualFeatures` or `FpuTest`. Run `sbt "testOnly vexriscv.TestIndividualFeatures"` for the configuration regression suite. Record `VEXRISCV_REGRESSION_SEED` and use `VEXRISCV_REGRESSION_TEST_ID` to rerun a failing configuration. Test the affected configuration and include a directed check for changed hardware behavior.

## Commits and Pull Requests

Keep commit subjects brief and specific. Recent history uses component prefixes and imperative subjects, such as `Add tests for mstatush`. In pull requests, describe the change and affected CPU or SoC configurations, link related issues when available, and report the commands and regression results reviewers can reproduce.
