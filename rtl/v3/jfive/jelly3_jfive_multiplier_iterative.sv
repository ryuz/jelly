// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


module jelly3_jfive_multiplier_iterative
        #(
            parameter   int     XLEN        = 32                                ,
            parameter   int     ID_BITS     = 4                                 ,
            parameter   type    id_t        = logic         [ID_BITS-1:0]       ,
            parameter   int     PC_BITS     = 32                                ,
            parameter   type    pc_t        = logic         [PC_BITS-1:0]       ,
            parameter   int     INSTR_BITS  = 32                                ,
            parameter   type    instr_t     = logic         [INSTR_BITS-1:0]    ,
            parameter   type    ridx_t      = logic         [4:0]               ,
            parameter   type    rval_t      = logic signed  [XLEN-1:0]          ,
            parameter           DEVICE      = "RTL"                             ,
            parameter           SIMULATION  = "false"                           ,
            parameter           DEBUG       = "false"                           
        )
        (
            input   var logic                   reset               ,
            input   var logic                   clk                 ,
            input   var logic                   cke                 ,

            // execution
            output  var id_t                    busy_id             ,
            output  var logic                   busy_rd_en          ,
            output  var ridx_t                  busy_rd_idx         ,

            // input
            input   var id_t                    s_id                ,
            input   var pc_t                    s_pc                ,
            input   var instr_t                 s_instr             ,
            input   var logic                   s_hi                ,
            input   var logic                   s_rs1_u             ,
            input   var logic                   s_rs2_u             ,
            input   var rval_t                  s_rs1_val           ,
            input   var rval_t                  s_rs2_val           ,
            input   var logic                   s_rd_en             ,
            input   var ridx_t                  s_rd_idx            ,
            input   var logic                   s_valid             ,
            output  var logic                   s_ready             ,

            // output
            output  var id_t                    m_id                ,
            output  var pc_t                    m_pc                ,
            output  var instr_t                 m_instr             ,
            output  var logic                   m_rd_en             ,
            output  var ridx_t                  m_rd_idx            ,
            output  var rval_t                  m_rd_val            ,
            output  var logic                   m_valid             ,
            input   var logic                   m_ready             
        );

    // multiplier
    localparam  int     PRODUCT_BITS = $bits(rval_t) * 2        ;
    localparam  type    product_t    = logic [PRODUCT_BITS-1:0] ;
    product_t   m_product   ;
    logic       m_hi        ;
    jelly3_integer_multiplier
            #(
                .USER_BITS      ($bits({
                                    s_id    ,
                                    s_pc    ,
                                    s_instr ,
                                    s_hi    ,
                                    s_rd_en ,
                                    s_rd_idx
                                })),
                .DATA0_BITS     ($bits(rval_t)  ),
                .DATA1_BITS     ($bits(rval_t)  ),
                .DEVICE         (DEVICE         ),
                .SIMULATION     (SIMULATION     ),
                .DEBUG          (DEBUG          )
            )
        u_integer_multiplier
            (
                .reset          (reset          ),
                .clk            (clk            ),
                .cke            (cke            ),

                .s_user         ({
                                    s_id        ,
                                    s_pc        ,
                                    s_instr     ,
                                    s_hi        ,
                                    s_rd_en     ,
                                    s_rd_idx    
                                }),
                .s_signed0      (~s_rs1_u       ),
                .s_signed1      (~s_rs2_u       ),
                .s_data0        (s_rs1_val      ),
                .s_data1        (s_rs2_val      ),
                .s_valid        (s_valid        ),
                .s_ready        (s_ready        ),
                
                .m_user         ({
                                    m_id    ,
                                    m_pc    ,
                                    m_instr ,
                                    m_hi    ,
                                    m_rd_en ,
                                    m_rd_idx
                                }),
                .m_data         (m_product      ),
                .m_valid        (m_valid        ),
                .m_ready        (m_ready        )
            );

    assign m_rd_val = m_hi ? m_product >> $bits(rval_t) : m_product;

    // busy (書き込み予約されているレジスタ)
    always_ff @(posedge clk) begin
        if (reset) begin
            busy_id     <= 'x;
            busy_rd_en  <= 1'b0;
            busy_rd_idx <= 'x;
        end
        else if ( cke ) begin
            if ( m_valid && m_ready ) begin
                busy_id     <= 'x      ;
                busy_rd_en  <= 1'b0    ;
                busy_rd_idx <= 'x      ;
            end
            if ( s_valid && s_ready ) begin
                busy_id     <= s_id    ;
                busy_rd_en  <= s_rd_en ;
                busy_rd_idx <= s_rd_idx;
            end
        end
    end

endmodule


`default_nettype wire

// End of file
