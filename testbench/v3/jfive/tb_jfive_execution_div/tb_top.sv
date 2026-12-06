`timescale 1ns / 1ps
`default_nettype none

module tb_top;
    logic clk = 1'b0;
    logic reset = 1'b1;
    logic cke = 1'b1;
    always #5 clk = ~clk;

    logic        s_valid = 1'b0;
    logic        s_ready;
    logic        s_div = 1'b0;
    logic        s_load = 1'b0;
    logic        s_div_rem = 1'b0;
    logic        s_div_u = 1'b0;
    logic        s_rd_en = 1'b0;
    logic [4:0]  s_rd_idx = '0;
    logic [31:0] s_pc = '0;
    logic [31:0] s_rs1_val = '0;
    logic [31:0] s_rs2_val = '0;
    logic [31:0] s_rd_val = '0;
    logic [1:0]  dbus_rvalid = '0;
    logic [1:0]  dbus_rready;
    logic        wb_rd_en;
    logic [4:0]  wb_rd_idx;
    logic [31:0] wb_rd_val;
    logic [31:0] wb_pc;
    logic [9:0]  busy_rd_en;
    logic [9:0][4:0] busy_rd_idx;
    int writes [32];
    int accepts [32];
    bit saw_collision = 1'b0;

    jelly3_jfive_execution #(.THREADS(1), .ENABLE_DIV(1)) dut (
        .reset, .clk, .cke,
        .busy_id(), .busy_rd_en, .busy_rd_idx,
        .branch_id(), .branch_pc(), .branch_old_pc(), .branch_instr(), .branch_valid(),
        .wb_id(), .wb_pc, .wb_instr(), .wb_rd_en, .wb_rd_idx, .wb_rd_val,
        .dbus_aaddr(), .dbus_awrite(), .dbus_aread(), .dbus_avalid(),
        .dbus_aready(2'b11), .dbus_wstrb(), .dbus_wdata(), .dbus_wvalid(),
        .dbus_wready(2'b11), .dbus_rdata({32'b0, 32'h12345678}),
        .dbus_rvalid, .dbus_rready,
        .s_id(1'b0), .s_phase(1'b0), .s_pc, .s_instr(s_pc),
        .s_rd_en, .s_rd_idx, .s_rd_val,
        .s_rs1_en(1'b1), .s_rs1_idx(5'd1), .s_rs1_val,
        .s_rs2_en(1'b1), .s_rs2_idx(5'd2), .s_rs2_val,
        .s_offset(1'b0), .s_adder(s_load), .s_slt(1'b0), .s_logical(1'b0),
        .s_shifter(1'b0), .s_mul(1'b0), .s_div, .s_load, .s_store(1'b0),
        .s_branch(1'b0), .s_csr(1'b0), .s_adder_sub(1'b0),
        .s_adder_imm_en(1'b0), .s_adder_imm_val('0), .s_slt_unsigned(1'b0),
        .s_logical_mode('0), .s_logical_imm_en(1'b0), .s_logical_imm_val('0),
        .s_shifter_arithmetic(1'b0), .s_shifter_left(1'b0),
        .s_shifter_imm_en(1'b0), .s_shifter_imm_val('0),
        .s_mul_hi(1'b0), .s_mul_rs1_u(1'b0), .s_mul_rs2_u(1'b0),
        .s_div_rem, .s_div_u, .s_branch_mode('0), .s_branch_pc('0),
        .s_mem_size(2'b10), .s_mem_unsigned(1'b0), .s_csr_mode('0),
        .s_csr_csr('0), .s_csr_imm_en(1'b0), .s_csr_imm_val('0),
        .s_valid, .s_ready
    );

    always @(posedge clk) begin
        if (!reset && cke) begin
            if (dut.divider_valid && dut.load_valid[0]) begin
                saw_collision = 1'b1;
                if (dut.divider_ready) $fatal(1, "divider must wait for load writeback");
            end
            if (dut.u_jfive_divider.s_valid && dut.u_jfive_divider.s_ready) begin
                accepts[dut.st0_rd_idx]++;
            end
            if (wb_rd_en) begin
                writes[wb_rd_idx]++;
                case (wb_rd_idx)
                5'd3: if (wb_rd_val !== 32'd3 || wb_pc !== 32'd12) $fatal(1, "DIV result");
                5'd4: if (wb_rd_val !== 32'h12345678) $fatal(1, "ALU result");
                5'd5: if (wb_rd_val !== 32'hffffffff || wb_pc !== 32'd20) $fatal(1, "DIV by zero");
                5'd6: if (wb_rd_val !== 32'd99) $fatal(1, "second ALU result");
                5'd7: if (wb_rd_val !== 32'hfffffffe) $fatal(1, "REM result");
                5'd8: if (wb_rd_val !== 32'h12345678) $fatal(1, "load result");
                5'd9: if (wb_rd_val !== 32'd5) $fatal(1, "contended DIV result");
                5'd10: if (wb_rd_val !== 32'h80000000) $fatal(1, "DIV overflow");
                5'd11: if (wb_rd_val !== 32'h7fffffff) $fatal(1, "DIVU result");
                5'd12: if (wb_rd_val !== 32'd1) $fatal(1, "REMU result");
                default: $fatal(1, "unexpected write rd=%0d", wb_rd_idx);
                endcase
            end
        end
    end

    task automatic send(input logic div, input logic rem_op, input logic unsigned_op,
                        input logic [4:0] rd, input logic rd_en,
                        input logic [31:0] a, input logic [31:0] b,
                        input logic [31:0] value);
        @(negedge clk);
        s_valid = 1'b1;
        s_div = div;
        s_load = 1'b0;
        s_div_rem = rem_op;
        s_div_u = unsigned_op;
        s_rd_en = rd_en;
        s_rd_idx = rd;
        s_pc = 32'(rd * 4);
        s_rs1_val = a;
        s_rs2_val = b;
        s_rd_val = value;
        do @(posedge clk); while (!s_ready || !cke);
        @(negedge clk);
        s_valid = 1'b0;
    endtask

    initial begin
        repeat (3) @(negedge clk);
        reset = 1'b0;
        send(1, 0, 0, 3, 1, 10, 3, 0);
        send(0, 0, 0, 4, 1, 0, 0, 32'h12345678);
        send(1, 0, 0, 5, 1, -7, 0, 0);
        send(0, 0, 0, 6, 1, 0, 0, 99);
        send(1, 1, 0, 7, 1, -8, 3, 0);
        send(1, 0, 1, 0, 0, 8, 2, 0);
        @(negedge clk);
        s_valid = 1'b1;
        s_div = 1'b0;
        s_load = 1'b1;
        s_rd_en = 1'b1;
        s_rd_idx = 5'd8;
        s_pc = 32'd32;
        s_rs1_val = '0;
        s_rs2_val = '0;
        do @(posedge clk); while (!s_ready || !cke);
        @(negedge clk);
        s_valid = 1'b0;
        s_load = 1'b0;
        send(1, 0, 0, 9, 1, 20, 4, 0);
        wait (dut.u_jfive_divider.u_integer_divider.fix);
        @(negedge clk);
        dbus_rvalid[0] = 1'b1;
        do @(posedge clk); while (!dbus_rready[0]);
        @(negedge clk);
        dbus_rvalid[0] = 1'b0;
        send(1, 0, 0, 10, 1, 32'h80000000, -1, 0);
        send(1, 0, 1, 11, 1, 32'hffffffff, 2, 0);
        send(1, 1, 1, 12, 1, 32'hffffffff, 2, 0);
        repeat (100) @(posedge clk);
        for (int i = 3; i <= 12; i++) begin
            if (writes[i] != 1) $fatal(1, "rd %0d write count %0d", i, writes[i]);
        end
        if (writes[0] != 0 || accepts[0] != 1 || accepts[3] != 1 ||
            accepts[5] != 1 || accepts[7] != 1 || accepts[9] != 1 ||
            accepts[10] != 1 || accepts[11] != 1 || accepts[12] != 1)
            $fatal(1, "divider accept counts");
        if (!saw_collision) $fatal(1, "load/divider collision was not exercised");
        if (busy_rd_en != '0) $fatal(1, "busy flags remain set");
        $display("execution divider ALL-OK");
        $finish;
    end

    initial begin
        #20000;
        $fatal(1, "timeout");
    end
endmodule

`default_nettype wire
