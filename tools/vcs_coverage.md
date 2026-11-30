# GenFull VCS 覆盖率

从 VexRiscv 项目根目录执行。需要已生成的 GenFull RTL、`PATH` 中的 VCS、RISC-V GCC 和 Python 3，以及同一工作区内的 `openc910/smart_run/vcs_coverage`。

```bash
bash tools/vcs_coverage/run.sh build out/build
bash tools/vcs_coverage/run.sh run out/build case0 \
  --asm /path/to/case0.S --out-dir out/simulations/case0
bash tools/vcs_coverage/run.sh report out/build case1 \
  --asm /path/to/case1.S --out-dir out/simulations/case1
```

`build` 生成 `simv`、共享 `coverage.vdb` 和 `points.xz`。每次仿真复用这三份产物，在用例目录保存实际编译的 `program.S`、`hits.bin`、ELF、内存镜像和日志。`report` 额外导出逐点 `coverage.csv`、模块和实例 `summary.csv`、实例子树 `subtree-summary.csv`。脚本在仿真和导出成功后才发布指定目录，拒绝覆盖已有目录。失败时打印临时目录供排查。

有名用例可省略 `--out-dir`，默认写入 `<build>/runs/<CASE>`。`CASE` 也用作 VCS 测试名，每个构建内已保留原生数据的测试名需唯一。内置用例 `smoke` 和 `mmu` 可省略 `--asm`。直接传入程序路径且省略 `--out-dir` 时，结果写入 `<build>/runs/run.*`。

省略 `BUILD_DIR` 时取 `COVERAGE_BUILD_DIR`，再回退到 `tools/install/vcs-coverage/genfull`。如果尚未构建，`report` 会先构建。RTL 或编译配置变化后使用新目录，避免混用位图和点表。构建时可用 `COVERAGE_RTL` 指向另一份 GenFull RTL。

汇编从 `0x80000000` 开始执行，通过向 `0xF00FFF20` 写零报告通过。当前测试台的指令镜像上限为 64 个 32 位字，接受 `.S`、`.s`、`.elf` 和 Verilog `$readmemh` 格式的 `.mem`。汇编和 ELF 使用 `CROSS_COMPILE` 工具链前缀，默认为 `riscv64-unknown-elf-`。

## 点表与统计口径

编译和运行均使用 VCS `-cm line+branch+cond+tgl+fsm`，采集整个仿真（含复位）中 `genfull_compare_tb.dut` 及其后代的原生覆盖率。位图、点表格式和统计由参考 DUT 的 `index.py` 实现。每位表示一个原生覆盖点是否命中。`coverage.csv` 保留命中和未命中的点、实例路径、源码位置与点描述。`summary.csv` 中的模块统计对同形状实例的位图取 OR。`subtree-summary.csv` 按实例子树累加各指标的命中数与总点数，零分母用空值表示。PreCov 可用逐点 CSV 作为 `coverage_scope: "subtree"` 标签输入。URG 的 Line 百分比按语句统计，位图的 Line 分母按 VCS 原生基本块统计。

```bash
bash tools/vcs_coverage/run.sh report smoke \
  --instance genfull_compare_tb.dut.dataCache_1 --keep-vdb

build=tools/install/vcs-coverage/genfull
index=../openc910/smart_run/vcs_coverage/index.py
# 使用命令打印的路径与 VCS 测试名设置 bitmap 和 test_name。
python3 "$index" verify "$build/points.xz" "$bitmap" "$build/coverage.vdb" "$test_name"
python3 "$index" vectors "$build/points.xz" "$bitmap" --module DataCache --module-union
python3 "$index" query "$build/points.xz" "$bitmap" \
  --instance genfull_compare_tb.dut --include-descendants > coverage.csv
```

默认在导出位图后清理本次测试的原生 VDB 运行数据。`--keep-vdb` 保留这些数据，供 `verify` 或 URG 使用。批量采集只需运行 `run`，逐点 CSV 可以按需从共享点表和位图重建。

现有 Sv32 定向用例需要测试台页表数据和显式零初始化。用单独的构建保存该配置。

```bash
COVERAGE_INITREG=zero bash tools/vcs_coverage/run.sh build tools/install/vcs-coverage/genfull-zero
bash tools/vcs_coverage/run.sh report tools/install/vcs-coverage/genfull-zero mmu
```
