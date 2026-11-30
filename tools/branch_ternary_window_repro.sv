`timescale 1ns/1ps
`include "CoverMeter.vh"

module branch_ternary_window_dut (
  input logic select_arm,
  input logic [3:0] payload,
  output logic [3:0] value
);
  wire [3:0] selected = select_arm ? 4'hf : payload;
  always @(*) begin
    if (select_arm) value = selected ^ 4'h1;
    else value = selected;
  end
endmodule

module branch_ternary_window_repro;
  bit select_arm;
  bit [3:0] payload;
  wire [3:0] value;
  branch_ternary_window_dut dut (select_arm, payload, value);

`ifdef COUNT_CONDITION
  localparam int METRIC = `CM_CONDITION;
`else
  localparam int METRIC = `CM_SOURCE;
`endif

  initial begin
    bit gated;
    gated = !$test$plusargs("ungated");
    if (gated && $cm_coverage(`CM_STOP, METRIC, `CM_HIER, "branch_ternary_window_repro.dut") != `CM_NOERROR)
      $fatal(1, "failed to stop coverage");
    #2;
    if ($test$plusargs("before_gate")) select_arm = 1;
    #1;
    select_arm = 0;
    #2;
    if (gated && $cm_coverage(`CM_START, METRIC, `CM_HIER, "branch_ternary_window_repro.dut") != `CM_NOERROR)
      $fatal(1, "failed to start coverage");
    #5;
    if ($test$plusargs("payload")) payload = 4'h5;
    if ($test$plusargs("selector")) select_arm = 1;
    #1;
    if (value !== (select_arm ? 4'he : payload)) $fatal(1, "incorrect mux output");
    $finish;
  end
endmodule
