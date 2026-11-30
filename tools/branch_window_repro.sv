`timescale 1ns/1ps
`include "CoverMeter.vh"

module branch_window_repro;
  bit select_arm = 0;
  bit gated;
  int result;
  int rc;

  always @(select_arm) begin
    if (select_arm) result = 1;
    else result = 2;
  end

  initial begin
    gated = $test$plusargs("gated");
    if (gated) begin
      rc = $cm_coverage(`CM_STOP, `CM_SOURCE, `CM_HIER, "branch_window_repro");
      if (rc != `CM_NOERROR) $fatal(1, "coverage stop returned %0d", rc);
    end
    #1 select_arm = 1;
    #1;
    if (gated) begin
      rc = $cm_coverage(`CM_START, `CM_SOURCE, `CM_HIER, "branch_window_repro");
      if (rc != `CM_NOERROR) $fatal(1, "coverage start returned %0d", rc);
    end
    #1 select_arm = 0;
    #1 $finish;
  end
endmodule
