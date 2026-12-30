// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// Dualport-RAM
module jelly3_ram_dualport
        #(
            parameter   int     ADDR_BITS    = 10                           ,
            parameter   type    addr_t       = logic [ADDR_BITS-1:0]        ,
            parameter   int     WE_BITS      = 1                            ,
            parameter   type    we_t         = logic [WE_BITS-1:0]          ,
            parameter   int     DATA_BITS    = 32                           ,
            parameter   type    data_t       = logic [DATA_BITS-1:0]        ,
            parameter   int     WORD_BITS    = $bits(data_t) / $bits(we_t)  ,
            parameter   type    word_t       = logic [WORD_BITS-1:0]        ,
            parameter   int     MEM_DEPTH    = 2 ** $bits(addr_t)           ,
            parameter           RAM_TYPE     = "block"                      ,
            parameter   bit     DOUT_REG0    = 1'b0                         ,
            parameter   bit     DOUT_REG1    = 1'b0                         ,
            parameter           MODE0        = "NO_CHANGE"                  ,
            parameter           MODE1        = "NO_CHANGE"                  ,
            parameter   bit     FILLMEM      = 1'b0                         ,
            parameter   data_t  FILLMEM_DATA = '0                           ,
            parameter   bit     READMEMB     = 1'b0                         ,
            parameter   bit     READMEMH     = 1'b0                         ,
            parameter           READMEM_FILE = ""                           ,
            parameter           DEVICE       = "RTL"                        ,
            parameter           SIMULATION   = "false"                      ,
            parameter           DEBUG        = "false"
        )
        (
            input   var logic   port0_clk   ,
            input   var logic   port0_en    ,
            input   var logic   port0_regcke,
            input   var we_t    port0_we    ,
            input   var addr_t  port0_addr  ,
            input   var data_t  port0_din   ,
            output  var data_t  port0_dout  ,

            input   var logic   port1_clk   ,
            input   var logic   port1_en    ,
            input   var logic   port1_regcke,
            input   var we_t    port1_we    ,
            input   var addr_t  port1_addr  ,
            input   var data_t  port1_din   ,
            output  var data_t  port1_dout
        );

    // verilator lint_off MULTIDRIVEN
    (* ram_style = RAM_TYPE *)
    logic [$bits(data_t)-1:0] mem [0:MEM_DEPTH-1];

    logic [$bits(data_t)-1:0] tmp_port0_dout;
    logic [$bits(data_t)-1:0] tmp_port1_dout;

    for ( genvar i = 0; i < $bits(we_t); i++ ) begin : loop_we
        always_ff @(posedge port0_clk) begin
            if ( port0_en ) begin
                if ( port0_we[i] ) begin
                    mem[port0_addr][i*$bits(word_t) +: $bits(word_t)] <= port0_din[i*$bits(word_t) +: $bits(word_t)];
                    if ( 256'(MODE0) == 256'("WRITE_FIRST") ) begin
                        tmp_port0_dout[i*$bits(word_t) +: $bits(word_t)] <= port0_din[i*$bits(word_t) +: $bits(word_t)];
                    end
                end
                if ( 256'(MODE0) == 256'("READ_FIRST") ||
                     ((256'(MODE0) == 256'("WRITE_FIRST") || 256'(MODE0) == 256'("NORMAL")) && !port0_we[i]) ) begin
                    tmp_port0_dout[i*$bits(word_t) +: $bits(word_t)] <= mem[port0_addr][i*$bits(word_t) +: $bits(word_t)];
                end
            end
        end

        always_ff @(posedge port1_clk) begin
            if ( port1_en ) begin
                if ( port1_we[i] ) begin
                    mem[port1_addr][i*$bits(word_t) +: $bits(word_t)] <= port1_din[i*$bits(word_t) +: $bits(word_t)];
                    if ( 256'(MODE1) == 256'("WRITE_FIRST") ) begin
                        tmp_port1_dout[i*$bits(word_t) +: $bits(word_t)] <= port1_din[i*$bits(word_t) +: $bits(word_t)];
                    end
                end
                if ( 256'(MODE1) == 256'("READ_FIRST") ||
                     ((256'(MODE1) == 256'("WRITE_FIRST") || 256'(MODE1) == 256'("NORMAL")) && !port1_we[i]) ) begin
                    tmp_port1_dout[i*$bits(word_t) +: $bits(word_t)] <= mem[port1_addr][i*$bits(word_t) +: $bits(word_t)];
                end
            end
        end
    end

    if ( 256'(MODE0) == 256'("NO_CHANGE") ) begin : blk_no_change0
        always_ff @(posedge port0_clk) begin
            if ( port0_en && ~|port0_we ) begin
                tmp_port0_dout <= mem[port0_addr];
            end
        end
    end
    else if ( 256'(MODE0) != 256'("WRITE_FIRST") &&
              256'(MODE0) != 256'("READ_FIRST") &&
              256'(MODE0) != 256'("NORMAL") ) begin : blk_invalid_mode0
        initial begin
            $display("!!![ERROR]!!! jelly3_ram_dualport: MODE0 parameter error");
            $stop();
        end
    end

    if ( 256'(MODE1) == 256'("NO_CHANGE") ) begin : blk_no_change1
        always_ff @(posedge port1_clk) begin
            if ( port1_en && ~|port1_we ) begin
                tmp_port1_dout <= mem[port1_addr];
            end
        end
    end
    else if ( 256'(MODE1) != 256'("WRITE_FIRST") &&
              256'(MODE1) != 256'("READ_FIRST") &&
              256'(MODE1) != 256'("NORMAL") ) begin : blk_invalid_mode1
        initial begin
            $display("!!![ERROR]!!! jelly3_ram_dualport: MODE1 parameter error");
            $stop();
        end
    end
    // verilator lint_on MULTIDRIVEN

    if ( DOUT_REG0 ) begin : blk_dout_reg0
        logic [$bits(data_t)-1:0] reg_dout;
        always_ff @(posedge port0_clk) begin
            if ( port0_regcke ) begin
                reg_dout <= tmp_port0_dout;
            end
        end
        assign port0_dout = reg_dout;
    end
    else begin : blk_dout0
        assign port0_dout = tmp_port0_dout;
    end

    if ( DOUT_REG1 ) begin : blk_dout_reg1
        logic [$bits(data_t)-1:0] reg_dout;
        always_ff @(posedge port1_clk) begin
            if ( port1_regcke ) begin
                reg_dout <= tmp_port1_dout;
            end
        end
        assign port1_dout = reg_dout;
    end
    else begin : blk_dout1
        assign port1_dout = tmp_port1_dout;
    end

    initial begin
        if ( FILLMEM ) begin
            for ( int i = 0; i < MEM_DEPTH; i++ ) begin
                mem[i] = FILLMEM_DATA;
            end
        end
        if ( READMEMB ) begin
            $display("readmemb:%s", READMEM_FILE);
            $readmemb(READMEM_FILE, mem);
        end
        if ( READMEMH ) begin
            $display("readmemh:%s", READMEM_FILE);
            $readmemh(READMEM_FILE, mem);
        end
    end

endmodule


`default_nettype wire


// End of file
