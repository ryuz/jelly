// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// Async Dualport-RAM
module jelly3_ram_async_dualport
        #(
            parameter   int     ADDR_BITS    = 8                            ,
            parameter   type    addr_t       = logic    [ADDR_BITS-1:0]     ,
            parameter   int     DATA_BITS    = 1                            ,
            parameter   type    data_t       = logic    [DATA_BITS-1:0]     ,
            parameter   int     MEM_DEPTH    = 2 ** $bits(addr_t)           ,
            parameter           RAM_TYPE     = "distributed"                ,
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
            // port0 (read/write)
            input   var logic       port0_clk ,
            input   var logic       port0_we  ,
            input   var addr_t      port0_addr,
            input   var data_t      port0_din ,
            output  var data_t      port0_dout,

            // port1 (read only)
            input   var addr_t      port1_addr,
            output  var data_t      port1_dout
        );

    // memory
    (* ram_style = RAM_TYPE *)
    logic   [$bits(data_t)-1:0] mem [0:MEM_DEPTH-1];

    // port0 (read/write)
    always_ff @ ( posedge port0_clk ) begin
        if ( port0_we ) begin
            mem[port0_addr] <= port0_din;
        end
    end
    assign port0_dout = mem[port0_addr];

    // port1 (read only)
    assign port1_dout = mem[port1_addr];

    // initialize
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
