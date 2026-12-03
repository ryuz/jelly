// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


module jelly3_jfive_multiplier
        #(
            parameter   int     XLEN        = 32                        ,
            parameter   type    rval_t      = logic [XLEN-1:0]          ,
            parameter           DEVICE      = "RTL"                     ,
            parameter           SIMULATION  = "false"                   ,
            parameter           DEBUG       = "false"                   
        )
        (
            input   var logic           reset       ,
            input   var logic           clk         ,
            input   var logic           cke0        ,
            input   var logic           cke1        ,

            // input
            input   var logic           s_hi        ,
            input   var logic           s_rs1_u     ,
            input   var logic           s_rs2_u     ,
            input   var rval_t          s_rs1_val   ,
            input   var rval_t          s_rs2_val   ,

            // output
            output  var rval_t          m_rd_val    
        );

    localparam  int  RS_EXT_BITS = $bits(rval_t) + 1                ;
    localparam  type rs_ext_t    = logic   signed [RS_EXT_BITS-1:0] ;
    localparam  int  RD_EXT_BITS = $bits(rs_ext_t) * 2              ;
    localparam  type rd_ext_t    = logic   signed [RD_EXT_BITS-1:0] ;


    // ------------------------------------
    //   stage 0
    // ------------------------------------

    rs_ext_t    rs1_ext;
    rs_ext_t    rs2_ext;
    assign rs1_ext = s_rs1_u ? rs_ext_t'({1'b0, s_rs1_val}) : rs_ext_t'($signed(s_rs1_val));
    assign rs2_ext = s_rs2_u ? rs_ext_t'({1'b0, s_rs2_val}) : rs_ext_t'($signed(s_rs2_val));

    logic       st0_hi      ;
    rd_ext_t    st0_rd_val  ;

    always_ff @(posedge clk) begin
        if ( reset ) begin
           st0_hi     <= 'x;
           st0_rd_val <= 'x;
        end
        else if ( cke0 ) begin
           st0_hi     <= s_hi;
           st0_rd_val <= rs1_ext * rs2_ext;
        end
    end

    // ------------------------------------
    //  stage 1
    // ------------------------------------

    logic       st1_hi      ;
    rd_ext_t    st1_rd_val  ;
    always_ff @(posedge clk) begin
        if ( cke1 ) begin
           st1_hi     <= st0_hi     ;
           st1_rd_val <= st0_rd_val ;
        end
    end


    // ------------------------------------
    //  output
    // ------------------------------------
    
    assign m_rd_val = st1_hi ? rval_t'(st1_rd_val >> $bits(rval_t)) : rval_t'(st1_rd_val);


endmodule


`default_nettype wire


// End of file
