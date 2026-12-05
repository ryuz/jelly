// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


module jelly3_jfive_execution_arbiter
        #(
            parameter   int     N           = 4                                 ,
            parameter   int     XLEN        = 32                                ,
            parameter   int     THREADS     = 4                                 ,
            parameter   int     ID_BITS     = THREADS > 1 ? $clog2(THREADS) : 1 ,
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
            input  var id_t     [N-1:0]         s_id        ,
            input  var pc_t     [N-1:0]         s_pc        ,
            input  var instr_t  [N-1:0]         s_instr     ,
            input  var logic    [N-1:0]         s_rd_en     ,
            input  var ridx_t   [N-1:0]         s_rd_idx    ,
            input  var rval_t   [N-1:0]         s_rd_val    ,
            input  var logic    [N-1:0]         s_valid     ,
            output var logic    [N-1:0]         s_ready     ,

            output  var id_t                    m_id        ,
            output  var pc_t                    m_pc        ,
            output  var instr_t                 m_instr     ,
            output  var logic                   m_rd_en     ,
            output  var ridx_t                  m_rd_idx    ,
            output  var rval_t                  m_rd_val    
        );

    
    always_comb begin
        s_ready  = '0   ;
        m_id     = 'x   ;
        m_pc     = 'x   ;
        m_instr  = 'x   ;
        m_rd_en  = 1'b0 ;
        m_rd_idx = 'x   ;
        m_rd_val = 'x   ;
        for ( int i = 0; i < N; i++ ) begin
            if ( s_valid[i] ) begin
                m_id     = s_id    [i];
                m_pc     = s_pc    [i];
                m_instr  = s_instr [i];
                m_rd_en  = s_rd_en [i];
                m_rd_idx = s_rd_idx[i];
                m_rd_val = s_rd_val[i];
                s_ready[i] = 1'b1;
                break;
            end
        end
    end

endmodule


`default_nettype wire


// End of file
