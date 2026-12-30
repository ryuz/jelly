`timescale 1ns / 1ps
`default_nettype none

module tb_main;
    logic clk0 = 0;
    logic clk1 = 0;
    logic en0 = 0;
    logic en1 = 0;
    logic regcke0 = 0;
    logic regcke1 = 0;
    logic [1:0] we0 = 0;
    logic [1:0] we1 = 0;
    logic [2:0] addr0 = 0;
    logic [2:0] addr1 = 0;
    logic [15:0] din0 = 0;
    logic [15:0] din1 = 0;
    wire [15:0] old_dout0 [0:15];
    wire [15:0] old_dout1 [0:15];
    wire [15:0] new_dout0 [0:15];
    wire [15:0] new_dout1 [0:15];
    wire [15:0] hex_dout0, hex_dout1;
    wire [15:0] bin_dout0, bin_dout1;

    for ( genvar i = 0; i < 16; i++ ) begin : instances
        localparam MODE0 = i / 4 == 0 ? "WRITE_FIRST" :
                           i / 4 == 1 ? "READ_FIRST" :
                           i / 4 == 2 ? "NO_CHANGE" : "NORMAL";
        localparam MODE1 = i / 4 == 0 ? "NORMAL" :
                           i / 4 == 1 ? "NO_CHANGE" :
                           i / 4 == 2 ? "READ_FIRST" : "WRITE_FIRST";

        jelly2_ram_dualport
                #(
                    .ADDR_WIDTH(3), .DATA_WIDTH(16), .WE_WIDTH(2), .WORD_WIDTH(8),
                    .MEM_SIZE(6), .FILLMEM(1), .FILLMEM_DATA(16'hc35a),
                    .MODE0(MODE0), .MODE1(MODE1), .DOUT_REGS0(1'(i % 2)), .DOUT_REGS1(1'((i / 2) % 2))
                )
            old_ram
                (
                    .port0_clk(clk0), .port0_en(en0), .port0_regcke(regcke0),
                    .port0_we(we0), .port0_addr(addr0), .port0_din(din0), .port0_dout(old_dout0[i]),
                    .port1_clk(clk1), .port1_en(en1), .port1_regcke(regcke1),
                    .port1_we(we1), .port1_addr(addr1), .port1_din(din1), .port1_dout(old_dout1[i])
                );

        jelly3_ram_dualport
                #(
                    .ADDR_BITS(3), .DATA_BITS(16), .WE_BITS(2), .WORD_BITS(8),
                    .MEM_DEPTH(6), .FILLMEM(1), .FILLMEM_DATA(16'hc35a),
                    .MODE0(MODE0), .MODE1(MODE1), .DOUT_REG0(1'(i % 2)), .DOUT_REG1(1'((i / 2) % 2))
                )
            new_ram
                (
                    .port0_clk(clk0), .port0_en(en0), .port0_regcke(regcke0),
                    .port0_we(we0), .port0_addr(addr0), .port0_din(din0), .port0_dout(new_dout0[i]),
                    .port1_clk(clk1), .port1_en(en1), .port1_regcke(regcke1),
                    .port1_we(we1), .port1_addr(addr1), .port1_din(din1), .port1_dout(new_dout1[i])
                );
    end

    jelly3_ram_dualport
            #(
                .ADDR_BITS(3), .DATA_BITS(16), .MEM_DEPTH(6),
                .FILLMEM(1'b1), .FILLMEM_DATA(16'hc35a),
                .READMEMH(1'b1), .READMEM_FILE("../mem.memh")
            )
        hex_ram
            (
                .port0_clk(clk0), .port0_en(en0), .port0_regcke(regcke0),
                .port0_we(1'b0), .port0_addr(addr0), .port0_din(16'b0), .port0_dout(hex_dout0),
                .port1_clk(clk1), .port1_en(en1), .port1_regcke(regcke1),
                .port1_we(1'b0), .port1_addr(addr1), .port1_din(16'b0), .port1_dout(hex_dout1)
            );

    jelly3_ram_dualport
            #(
                .ADDR_BITS(3), .DATA_BITS(16), .MEM_DEPTH(6),
                .FILLMEM(1'b1), .FILLMEM_DATA(16'hc35a),
                .READMEMB(1'b1), .READMEM_FILE("../mem.memb")
            )
        bin_ram
            (
                .port0_clk(clk0), .port0_en(en0), .port0_regcke(regcke0),
                .port0_we(1'b0), .port0_addr(addr0), .port0_din(16'b0), .port0_dout(bin_dout0),
                .port1_clk(clk1), .port1_en(en1), .port1_regcke(regcke1),
                .port1_we(1'b0), .port1_addr(addr1), .port1_din(16'b0), .port1_dout(bin_dout1)
            );

`ifdef VERILATOR
    typedef logic [2:0] test_addr_t;
    typedef logic [1:0] test_we_t;
    typedef struct packed {logic [7:0] upper, lower;} test_data_t;
    typedef logic [7:0] test_word_t;
    test_data_t typed_dout0, typed_dout1;

    jelly3_ram_dualport
            #(
                .addr_t(test_addr_t), .we_t(test_we_t), .data_t(test_data_t), .word_t(test_word_t),
                .MEM_DEPTH(6), .FILLMEM(1'b1), .FILLMEM_DATA(16'hc35a),
                .MODE0("WRITE_FIRST"), .MODE1("NORMAL")
            )
        typed_ram
            (
                .port0_clk(clk0), .port0_en(en0), .port0_regcke(regcke0),
                .port0_we(we0), .port0_addr(addr0), .port0_din(din0), .port0_dout(typed_dout0),
                .port1_clk(clk1), .port1_en(en1), .port1_regcke(regcke1),
                .port1_we(we1), .port1_addr(addr1), .port1_din(din1), .port1_dout(typed_dout1)
            );
`endif

    initial begin
        en0 = 1;
        en1 = 1;
        addr0 = 0;
        addr1 = 5;
        #1;
        clk0 = 1;
        clk1 = 1;
        #1;
        if ( hex_dout0 !== 16'h1234 || hex_dout1 !== 16'habcd ||
             bin_dout0 !== 16'h1234 || bin_dout1 !== 16'habcd ) begin
            $fatal(1, "readmem initialization failed: hex %h/%h bin %h/%h",
                   hex_dout0, hex_dout1, bin_dout0, bin_dout1);
        end
        clk0 = 0;
        clk1 = 0;

        for ( int cycle = 0; cycle < 2000; cycle++ ) begin
            en0 = 1'($urandom);
            en1 = 1'($urandom);
            regcke0 = 1'($urandom);
            regcke1 = 1'($urandom);
            we0 = 2'($urandom);
            we1 = 2'($urandom);
            addr0 = 3'($urandom_range(0, 5));
            addr1 = 3'($urandom_range(0, 5));
            din0 = 16'($urandom);
            din1 = 16'($urandom);
            #1;
            if ( cycle % 2 == 0 ) clk0 = 1;
            else                   clk1 = 1;
            #1;
            for ( int i = 0; i < 16; i++ ) begin
                if ( old_dout0[i] !== new_dout0[i] || old_dout1[i] !== new_dout1[i] ) begin
                    $fatal(1, "cycle=%0d case=%0d: port0 %h/%h port1 %h/%h",
                           cycle, i, old_dout0[i], new_dout0[i], old_dout1[i], new_dout1[i]);
                end
            end
`ifdef VERILATOR
            if ( typed_dout0 !== new_dout0[0] || typed_dout1 !== new_dout1[0] ) begin
                $fatal(1, "type parameter override failed at cycle %0d", cycle);
            end
`endif
            clk0 = 0;
            clk1 = 0;
        end
        $display("PASS: jelly3 RAM matches jelly2 RAM for all modes and output register combinations");
        $finish;
    end
endmodule

`default_nettype wire
