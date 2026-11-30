`timescale 1ns/1ps
`ifdef VCS_POST_RESET_BRANCH
`include "CoverMeter.vh"
`elsif VCS_POST_RESET_TOGGLE
`include "CoverMeter.vh"
`elsif VCS_POST_RESET_CONDITION
`include "CoverMeter.vh"
`endif
module genfull_compare_tb;
  reg clk = 0;
  reg reset = 1;
  always #5 clk = ~clk;
  wire i_valid, d_valid, d_write;
  wire [31:0] i_address, d_address, d_data;
  reg [31:0] rom [0:63];
  reg [31:0] fetch_address = 0;
  reg [3:0] remaining = 0;
  wire [2:0] d_size;
  reg [31:0] data_address = 0;
  reg [3:0] data_remaining = 0;
  reg [31:0] data_response;
  bit mmu_test;
  bit saw_root, saw_leaf, saw_data;
  always @(*) begin
    case (data_address)
      32'h80001c00: data_response = 32'h20000801;
      32'h80002000: data_response = 32'h20000cd3;
      32'h80003000: data_response = 32'h12345678;
      default: data_response = 0;
    endcase
  end
  string image;

`ifdef VCS_POST_RESET_BRANCH
  initial begin
    int gate_delay_ps = 99000;
    if ($test$plusargs("branch_post_reset")) begin
      if ($value$plusargs("branch_gate_ps=%d", gate_delay_ps) && gate_delay_ps <= 0)
        $fatal(1, "branch_gate_ps must be positive");
      if ($cm_coverage(`CM_STOP, `CM_SOURCE, `CM_HIER, "genfull_compare_tb.dut") != `CM_NOERROR)
        $fatal(1, "failed to stop DUT source coverage");
      #(gate_delay_ps * 1ps);
      if ($cm_coverage(`CM_START, `CM_SOURCE, `CM_HIER, "genfull_compare_tb.dut") != `CM_NOERROR)
        $fatal(1, "failed to start DUT source coverage");
    end
  end
`endif

`ifdef VCS_POST_RESET_TOGGLE
  initial begin
    if ($test$plusargs("toggle_post_reset")) begin
      if ($cm_coverage(`CM_STOP, `CM_TOGGLE, `CM_HIER, "genfull_compare_tb.dut") != `CM_NOERROR)
        $fatal(1, "failed to stop DUT toggle coverage");
      #99;
      if ($cm_coverage(`CM_START, `CM_TOGGLE, `CM_HIER, "genfull_compare_tb.dut") != `CM_NOERROR)
        $fatal(1, "failed to start DUT toggle coverage");
    end
  end
`endif

`ifdef VCS_POST_RESET_CONDITION
  initial begin
    if ($test$plusargs("condition_post_reset")) begin
      if ($cm_coverage(`CM_STOP, `CM_CONDITION, `CM_HIER, "genfull_compare_tb.dut") != `CM_NOERROR)
        $fatal(1, "failed to stop DUT condition coverage");
      #99;
      if ($cm_coverage(`CM_START, `CM_CONDITION, `CM_HIER, "genfull_compare_tb.dut") != `CM_NOERROR)
        $fatal(1, "failed to start DUT condition coverage");
    end
  end
`endif

  VexRiscv dut (
    .clk(clk), .reset(reset), .debugReset(reset),
    .timerInterrupt(1'b0), .externalInterrupt(1'b0), .softwareInterrupt(1'b0),
    .debug_bus_cmd_valid(1'b0), .debug_bus_cmd_payload_wr(1'b0),
    .debug_bus_cmd_payload_address(8'b0), .debug_bus_cmd_payload_data(32'b0),
    .iBus_cmd_valid(i_valid), .iBus_cmd_ready(remaining == 0),
    .iBus_cmd_payload_address(i_address), .iBus_rsp_valid(remaining != 0),
    .iBus_rsp_payload_data(rom[fetch_address[7:2]]), .iBus_rsp_payload_error(1'b0),
    .dBus_cmd_ready(data_remaining == 0), .dBus_cmd_valid(d_valid), .dBus_cmd_payload_wr(d_write),
    .dBus_cmd_payload_address(d_address), .dBus_cmd_payload_data(d_data),
    .dBus_cmd_payload_size(d_size), .dBus_rsp_valid(data_remaining != 0),
    .dBus_rsp_payload_last(data_remaining == 1), .dBus_rsp_payload_data(data_response),
    .dBus_rsp_payload_error(1'b0)
  );

  initial begin
    if ($test$plusargs("wave")) begin
      $dumpfile("genfull.vcd");
      $dumpvars(0, genfull_compare_tb);
    end
    mmu_test = $test$plusargs("mmu");
    if (!$value$plusargs("image=%s", image)) $fatal(1, "missing +image");
    for (int index = 0; index < 64; index++) rom[index] = 32'h00000013;
    $readmemh(image, rom);
    repeat (10) @(negedge clk);
    reset = 0;
    repeat (1000) @(negedge clk);
    $fatal(1, "timeout");
  end

  always @(posedge clk) if (!reset) begin
    if (remaining != 0) begin
      remaining <= remaining - 1;
      fetch_address <= fetch_address + 4;
    end else if (i_valid) begin
      fetch_address <= i_address;
      remaining <= 8;
    end
    if (data_remaining != 0) begin
      data_remaining <= data_remaining - 1;
      data_address <= data_address + 4;
    end else if (d_valid && !d_write && mmu_test) begin
      case (d_address)
        32'h80001c00: saw_root <= 1;
        32'h80002000: saw_leaf <= 1;
        32'h80003000: saw_data <= 1;
        default: $fatal(1, "unexpected data read %h", d_address);
      endcase
      data_address <= d_address;
      data_remaining <= d_size == 5 ? 8 : 1;
    end else if (d_valid) begin
      if (!d_write || d_address != 32'hf00fff20 || d_data != 0)
        $fatal(1, "unexpected data command %h %h", d_address, d_data);
      if (mmu_test && !(saw_root && saw_leaf && saw_data))
        $fatal(1, "missing page-table or translated data read");
      $display("GENFULL PASS at %0t", $time);
      if (mmu_test) begin
        fork
          begin #21; $finish; end
        join_none
      end else begin
        // Let the last rising edge settle before either simulator writes coverage.
        #1;
        $finish;
      end
    end
  end
endmodule
