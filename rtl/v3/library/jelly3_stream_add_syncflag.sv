// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// ストリームに同期フラグを付与する
//  s_add ストリームから受け取ったフラグを, s ストリームの first/last に付与する.
//  s ストリームの last で s_add を 1 つ消費する.
module jelly3_stream_add_syncflag
        #(
            parameter   int     FIRST_BITS     = 1                          ,
            parameter   type    first_t        = logic [FIRST_BITS-1:0]     ,
            parameter   int     LAST_BITS      = 1                          ,
            parameter   type    last_t         = logic [LAST_BITS-1:0]      ,
            parameter   int     USER_BITS      = 1                          ,
            parameter   type    user_t         = logic [USER_BITS-1:0]      ,
            parameter   bit     HAS_FIRST      = 1                          ,
            parameter   bit     HAS_LAST       = 1                          ,
            parameter   first_t DEFAULT_FIRST  = '0                         ,
            parameter   last_t  DEFAULT_LAST   = '0                         ,
            parameter   bit     S_REG          = 0                          ,
            parameter   bit     M_REG          = 0                          ,
            parameter   bit     ASYNC          = 0                          ,
            parameter   int     FIFO_PTR_BITS  = 4                          ,
            parameter           FIFO_RAM_TYPE  = "distributed"              ,
            parameter   bit     FIFO_DOUT_REG  = 0                          ,
            parameter   int     FIFO_S_SYNC_FF = 2                          ,
            parameter   int     FIFO_M_SYNC_FF = 2                          ,
            parameter           DEVICE         = "RTL"                      ,
            parameter           SIMULATION     = "false"                    ,
            parameter           DEBUG          = "false"
        )
        (
            input   var logic       reset           ,
            input   var logic       clk             ,
            input   var logic       cke             ,

            input   var logic       s_first         ,
            input   var logic       s_last          ,
            input   var user_t      s_user          ,
            input   var logic       s_valid         ,
            output  var logic       s_ready         ,

            output  var logic       m_first         ,
            output  var logic       m_last          ,
            output  var first_t     m_added_first   ,
            output  var last_t      m_added_last    ,
            output  var user_t      m_user          ,
            output  var logic       m_valid         ,
            input   var logic       m_ready         ,

            input   var logic       s_add_reset     ,
            input   var logic       s_add_clk       ,
            input   var logic       s_add_cke       ,
            input   var first_t     s_add_first     ,
            input   var last_t      s_add_last      ,
            input   var logic       s_add_valid     ,
            output  var logic       s_add_ready
        );


    // ---------------------------------
    //  slave FF
    // ---------------------------------

    typedef struct packed {
        logic       first;
        logic       last;
        user_t      user;
    } s_t;

    logic       ff_s_first;
    logic       ff_s_last;
    user_t      ff_s_user;
    logic       ff_s_valid;
    logic       ff_s_ready;

    jelly3_stream_ff
            #(
                .data_t         (s_t                ),
                .S_REG          (S_REG              ),
                .M_REG          (0                  )
            )
        u_stream_ff_s
            (
                .reset          (reset              ),
                .clk            (clk                ),
                .cke            (cke                ),
                .s_data         ('{s_first, s_last, s_user}),
                .s_valid        (s_valid            ),
                .s_ready        (s_ready            ),
                .m_data         ('{ff_s_first, ff_s_last, ff_s_user}),
                .m_valid        (ff_s_valid         ),
                .m_ready        (ff_s_ready         )
            );


    // ---------------------------------
    //  flag FIFO
    // ---------------------------------

    typedef struct packed {
        first_t     first;
        last_t      last;
    } flag_t;

    first_t     fifo_first;
    last_t      fifo_last;
    logic       fifo_valid;
    logic       fifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (ASYNC              ),
                .PTR_BITS       (FIFO_PTR_BITS      ),
                .data_t         (flag_t             ),
                .S_SYNC_FF      (FIFO_S_SYNC_FF     ),
                .M_SYNC_FF      (FIFO_M_SYNC_FF     ),
                .RAM_TYPE       (FIFO_RAM_TYPE      ),
                .DOUT_REG       (FIFO_DOUT_REG      ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo
            (
                .s_reset        (s_add_reset        ),
                .s_clk          (s_add_clk          ),
                .s_cke          (s_add_cke          ),
                .s_data         ('{s_add_first, s_add_last}),
                .s_valid        (s_add_valid        ),
                .s_ready        (s_add_ready        ),
                .s_free_size    (                   ),

                .m_reset        (reset              ),
                .m_clk          (clk                ),
                .m_cke          (cke                ),
                .m_data         ('{fifo_first, fifo_last}),
                .m_valid        (fifo_valid         ),
                .m_ready        (fifo_ready         ),
                .m_data_size    (                   )
            );


    // ---------------------------------
    //  connection
    // ---------------------------------

    logic       ff_m_first;
    logic       ff_m_last;
    first_t     ff_m_added_first;
    last_t      ff_m_added_last;
    user_t      ff_m_user;
    logic       ff_m_valid;
    logic       ff_m_ready;

    assign fifo_ready       = ff_m_ready && ff_s_valid && ff_s_last;

    assign ff_m_first       = HAS_FIRST ? ff_s_first : 1'b0;
    assign ff_m_last        = HAS_LAST  ? ff_s_last  : 1'b0;
    assign ff_m_added_first = ff_m_first ? fifo_first : DEFAULT_FIRST;
    assign ff_m_added_last  = ff_m_last  ? fifo_last  : DEFAULT_LAST;
    assign ff_m_user        = ff_s_user;
    assign ff_m_valid       = ff_s_valid && fifo_valid;

    assign ff_s_ready       = ff_m_ready && fifo_valid;


    // ---------------------------------
    //  master FF
    // ---------------------------------

    typedef struct packed {
        logic       first;
        logic       last;
        first_t     added_first;
        last_t      added_last;
        user_t      user;
    } m_t;

    jelly3_stream_ff
            #(
                .data_t         (m_t                ),
                .S_REG          (0                  ),
                .M_REG          (M_REG              )
            )
        u_stream_ff_m
            (
                .reset          (reset              ),
                .clk            (clk                ),
                .cke            (cke                ),
                .s_data         ('{ff_m_first, ff_m_last, ff_m_added_first, ff_m_added_last, ff_m_user}),
                .s_valid        (ff_m_valid         ),
                .s_ready        (ff_m_ready         ),
                .m_data         ('{m_first, m_last, m_added_first, m_added_last, m_user}),
                .m_valid        (m_valid            ),
                .m_ready        (m_ready            )
            );

endmodule


`default_nettype wire


// end of file
