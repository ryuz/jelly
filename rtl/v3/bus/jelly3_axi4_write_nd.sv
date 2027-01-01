// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// AXI4 N次元データ書き込みコア
//
//  s_aw で与えた N 次元の矩形領域に s_w のデータを書き込む.
//  次元 0 は連続アクセス(s_awstep[0] は無視)で, 次元 1 以上を
//  jelly3_address_generator_nd で 1 次元コマンドに展開して jelly3_axi4_write に渡す.
//  s_w 側は jelly3_stream_gate でコマンドの長さに合わせて補正
//  (WDETECTOR_ENABLE 時は first/last による読み飛ばし/パディング) する.
//  B 応答には各次元の first/last を付与して s_b に返す.
module jelly3_axi4_write_nd
        #(
            parameter   int     N                = 1                ,

            parameter   bit     AWASYNC          = 1                ,
            parameter   bit     WASYNC           = 1                ,
            parameter   bit     BASYNC           = 1                ,

            parameter   int     BYTE_BITS        = 8                ,
            parameter   type    byte_t           = logic [BYTE_BITS-1:0],
            parameter   bit     BYPASS_GATE      = 0                ,
            parameter   bit     BYPASS_ALIGN     = 0                ,
            parameter   bit     WDETECTOR_ENABLE = 1                ,
            parameter   bit     ALLOW_UNALIGNED  = 0                ,

            parameter   bit     HAS_WSTRB        = 0                ,
            parameter   bit     HAS_WFIRST       = 0                ,
            parameter   bit     HAS_WLAST        = 0                ,

            parameter   int     ADDR_BITS        = 32               ,   // m_axi4.ADDR_BITS と一致させること
            parameter   type    addr_t           = logic [ADDR_BITS-1:0],
            parameter   int     LEN_BITS         = 8                ,   // m_axi4.LEN_BITS と一致させること
            parameter   type    len_t            = logic [LEN_BITS-1:0],
            parameter   int     AXI4_ALIGN       = 12               ,   // 2^12 = 4k が境界
            parameter   int     AXI4_AWID        = 0                ,
            parameter   bit     [0:0]   AXI4_AWLOCK   = 1'b0        ,
            parameter   bit     [3:0]   AXI4_AWCACHE  = 4'b0001     ,
            parameter   bit     [2:0]   AXI4_AWPROT   = 3'b000      ,
            parameter   int     AXI4_AWQOS       = 0                ,
            parameter   bit     [3:0]   AXI4_AWREGION = 4'b0000     ,

            parameter   int     S_WDATA_BITS     = 32               ,
            parameter   type    s_wdata_t        = logic [S_WDATA_BITS-1:0],
            parameter   int     S_WSTRB_BITS     = S_WDATA_BITS / BYTE_BITS,
            parameter   type    s_wstrb_t        = logic [S_WSTRB_BITS-1:0],
            parameter   int     S_AWSTEP_BITS    = ADDR_BITS        ,
            parameter   type    s_awstep_t       = logic [S_AWSTEP_BITS-1:0],
            parameter   int     S_AWLEN_BITS     = ADDR_BITS        ,
            parameter   type    s_awlen_t        = logic [S_AWLEN_BITS-1:0],
            parameter   bit     S_AWLEN_OFFSET   = 1'b1             ,

            parameter   int     CAPACITY_BITS    = ADDR_BITS        ,   // 内部キューイング用
            parameter   type    capacity_t       = logic [CAPACITY_BITS-1:0],

            parameter   bit     CONVERT_S_REG    = 0                ,

            parameter   int     WFIFO_PTR_BITS   = 9                ,
            parameter           WFIFO_RAM_TYPE   = "block"          ,
            parameter   bit     WFIFO_DOUT_REG   = 1                ,

            parameter   int     AWFIFO_PTR_BITS  = 4                ,
            parameter           AWFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     AWFIFO_DOUT_REG  = 0                ,

            parameter   int     BFIFO_PTR_BITS   = 4                ,
            parameter           BFIFO_RAM_TYPE   = "distributed"    ,
            parameter   bit     BFIFO_DOUT_REG   = 0                ,

            parameter   int     SWFIFO_PTR_BITS  = 4                ,
            parameter           SWFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     SWFIFO_DOUT_REG  = 0                ,

            parameter   int     MBFIFO_PTR_BITS  = 4                ,
            parameter           MBFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     MBFIFO_DOUT_REG  = 0                ,

            parameter   int     WDATFIFO_PTR_BITS = 4               ,
            parameter           WDATFIFO_RAM_TYPE = "distributed"   ,
            parameter   bit     WDATFIFO_DOUT_REG = 0               ,
            parameter   bit     WDAT_S_REG       = 0                ,
            parameter   bit     WDAT_M_REG       = 1                ,

            parameter   int     BACKFIFO_PTR_BITS = 4               ,
            parameter           BACKFIFO_RAM_TYPE = "distributed"   ,
            parameter   bit     BACKFIFO_DOUT_REG = 0               ,
            parameter   bit     BACK_S_REG       = 0                ,
            parameter   bit     BACK_M_REG       = 1                ,

            parameter           DEVICE           = "RTL"            ,
            parameter           SIMULATION       = "false"          ,
            parameter           DEBUG            = "false"
        )
        (
            input   var logic                                   endian          ,

            input   var logic                                   s_awresetn      ,
            input   var logic                                   s_awclk         ,
            input   var addr_t                                  s_awaddr        ,
            input   var len_t                                   s_awlen_max     ,
            input   var s_awstep_t [N-1:0]                      s_awstep        ,   // step0は無視(連続アクセスのみ)
            input   var s_awlen_t [N-1:0]                       s_awlen         ,
            input   var logic                                   s_awvalid       ,
            output  var logic                                   s_awready       ,

            input   var logic                                   s_wresetn       ,
            input   var logic                                   s_wclk          ,
            input   var s_wdata_t                               s_wdata         ,
            input   var s_wstrb_t                               s_wstrb         ,
            input   var logic   [N-1:0]                         s_wfirst        ,
            input   var logic   [N-1:0]                         s_wlast         ,
            input   var logic                                   s_wvalid        ,
            output  var logic                                   s_wready        ,

            input   var logic                                   wskip           ,
            input   var logic   [N-1:0]                         wdetect_first   ,
            input   var logic   [N-1:0]                         wdetect_last    ,
            input   var logic                                   wpadding_en     ,
            input   var s_wdata_t                               wpadding_data   ,
            input   var s_wstrb_t                               wpadding_strb   ,

            input   var logic                                   s_bresetn       ,
            input   var logic                                   s_bclk          ,
            output  var logic   [N-1:0]                         s_bfirst        ,
            output  var logic   [N-1:0]                         s_blast         ,
            output  var logic                                   s_bvalid        ,
            input   var logic                                   s_bready        ,

            jelly3_axi4_if.mw                                   m_axi4
        );


    // ---------------------------------------------
    //  local parameter
    // ---------------------------------------------

    localparam  type    flag_t   = logic    [N-1:0];

    logic   m_reset;
    assign m_reset = ~m_axi4.aresetn;


    // ---------------------------------------------
    //  N-Dimension addressing
    // ---------------------------------------------

    // m_aclk 側にクロック載せ替え
    typedef struct packed {
        addr_t                  addr;
        len_t                   len_max;
        s_awstep_t [N-1:0]      step;
        s_awlen_t [N-1:0]       len;
    } aw_t;

    aw_t        awfifo_data;
    logic       awfifo_valid;
    logic       awfifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (AWASYNC            ),
                .PTR_BITS       (AWFIFO_PTR_BITS    ),
                .data_t         (aw_t               ),
                .RAM_TYPE       (AWFIFO_RAM_TYPE    ),
                .DOUT_REG       (AWFIFO_DOUT_REG    ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_aw
            (
                .s_reset        (~s_awresetn        ),
                .s_clk          (s_awclk            ),
                .s_cke          (1'b1               ),
                .s_data         ('{s_awaddr, s_awlen_max, s_awstep, s_awlen}),
                .s_valid        (s_awvalid          ),
                .s_ready        (s_awready          ),
                .s_free_size    (                   ),
                .m_reset        (m_reset            ),
                .m_clk          (m_axi4.aclk        ),
                .m_cke          (1'b1               ),
                .m_data         (awfifo_data        ),
                .m_valid        (awfifo_valid       ),
                .m_ready        (awfifo_ready       ),
                .m_data_size    (                   )
            );


    // address generate
    typedef struct packed {
        s_awlen_t   len;
        len_t       len_max;
    } adrgen_user_t;

    addr_t          adrgen_addr;
    adrgen_user_t   adrgen_user;
    flag_t          adrgen_first;
    flag_t          adrgen_last;
    logic           adrgen_valid;
    logic           adrgen_ready;

    if ( N >= 2 ) begin : blk_adrgen_nd
        // 2D以上のアドレッシング
        jelly3_address_generator_nd
                #(
                    .N                      (N-1                ),
                    .ADDR_BITS              ($bits(addr_t)      ),
                    .addr_t                 (addr_t             ),
                    .STEP_BITS              ($bits(s_awstep_t)  ),
                    .step_t                 (s_awstep_t         ),
                    .LEN_BITS               ($bits(s_awlen_t)   ),
                    .len_t                  (s_awlen_t          ),
                    .LEN_OFFSET             (S_AWLEN_OFFSET     ),
                    .USER_BITS              ($bits(adrgen_user_t)),
                    .user_t                 (adrgen_user_t      ),
                    .S_REG                  (0                  )
                )
            u_address_generator_nd
                (
                    .reset                  (m_reset            ),
                    .clk                    (m_axi4.aclk        ),
                    .cke                    (1'b1               ),
                    .s_addr                 (awfifo_data.addr   ),
                    .s_step                 (awfifo_data.step[N-1:1]),
                    .s_len                  (awfifo_data.len [N-1:1]),
                    .s_user                 ('{awfifo_data.len[0], awfifo_data.len_max}),
                    .s_valid                (awfifo_valid       ),
                    .s_ready                (awfifo_ready       ),
                    .m_addr                 (adrgen_addr        ),
                    .m_first                (adrgen_first[N-1:1]),
                    .m_last                 (adrgen_last [N-1:1]),
                    .m_user                 (adrgen_user        ),
                    .m_valid                (adrgen_valid       ),
                    .m_ready                (adrgen_ready       )
                );
        assign adrgen_first[0] = 1'b1;
        assign adrgen_last [0] = 1'b1;
    end
    else begin : blk_1d
        assign adrgen_addr   = awfifo_data.addr;
        assign adrgen_user   = '{awfifo_data.len[0], awfifo_data.len_max};
        assign adrgen_first  = '1;
        assign adrgen_last   = '1;
        assign adrgen_valid  = awfifo_valid;
        assign awfifo_ready  = adrgen_ready;
    end


    // コマンド分岐 (0:書き込みコア, 1:データ補正, 2:B応答フラグ)
    typedef struct packed {
        addr_t      addr;
        s_awlen_t   len;
        len_t       len_max;
        flag_t      first;
        flag_t      last;
    } cmd_t;

    cmd_t   [2:0]   cmd_data;
    logic   [2:0]   cmd_valid;
    logic   [2:0]   cmd_ready;

    jelly3_stream_broadcast
            #(
                .NUM            (3                  ),
                .data_t         (cmd_t              ),
                .S_REG          (0                  ),
                .M_REG          (1                  )
            )
        u_stream_broadcast_cmd
            (
                .reset          (m_reset            ),
                .clk            (m_axi4.aclk        ),
                .cke            (1'b1               ),
                .s_data         ('{adrgen_addr, adrgen_user.len, adrgen_user.len_max, adrgen_first, adrgen_last}),
                .s_valid        (adrgen_valid       ),
                .s_ready        (adrgen_ready       ),
                .m_data         (cmd_data           ),
                .m_valid        (cmd_valid          ),
                .m_ready        (cmd_ready          )
            );


    // ---------------------------------------------
    //  1D write core
    // ---------------------------------------------

    s_wdata_t                       write_wdata;
    s_wstrb_t                       write_wstrb;
    flag_t                          write_wfirst;
    flag_t                          write_wlast;
    logic                           write_wvalid;
    logic                           write_wready;

    logic                           write_bvalid;
    logic                           write_bready;

    jelly3_axi4_write
            #(
                .AWASYNC                (0                      ),
                .WASYNC                 (WASYNC                 ),
                .BASYNC                 (BASYNC                 ),
                .BYTE_BITS              ($bits(byte_t)          ),
                .byte_t                 (byte_t                 ),
                .BYPASS_GATE            (BYPASS_GATE            ),
                .BYPASS_ALIGN           (BYPASS_ALIGN           ),
                .ALLOW_UNALIGNED        (ALLOW_UNALIGNED        ),
                .HAS_WSTRB              (HAS_WSTRB              ),
                .HAS_WFIRST             (HAS_WFIRST             ),
                .HAS_WLAST              (HAS_WLAST              ),
                .ADDR_BITS              ($bits(addr_t)          ),
                .addr_t                 (addr_t                 ),
                .LEN_BITS               ($bits(len_t)           ),
                .len_t                  (len_t                  ),
                .AXI4_ALIGN             (AXI4_ALIGN             ),
                .AXI4_AWID              (AXI4_AWID              ),
                .AXI4_AWLOCK            (AXI4_AWLOCK            ),
                .AXI4_AWCACHE           (AXI4_AWCACHE           ),
                .AXI4_AWPROT            (AXI4_AWPROT            ),
                .AXI4_AWQOS             (AXI4_AWQOS             ),
                .AXI4_AWREGION          (AXI4_AWREGION          ),
                .S_WDATA_BITS           ($bits(s_wdata_t)       ),
                .s_wdata_t              (s_wdata_t              ),
                .S_WSTRB_BITS           ($bits(s_wstrb_t)       ),
                .s_wstrb_t              (s_wstrb_t              ),
                .S_AWLEN_BITS           ($bits(s_awlen_t)       ),
                .s_awlen_t              (s_awlen_t              ),
                .S_AWLEN_OFFSET         (S_AWLEN_OFFSET         ),
                .CAPACITY_BITS          ($bits(capacity_t)      ),
                .capacity_t             (capacity_t             ),
                .CONVERT_S_REG          (CONVERT_S_REG          ),
                .WFIFO_PTR_BITS         (WFIFO_PTR_BITS         ),
                .WFIFO_RAM_TYPE         (WFIFO_RAM_TYPE         ),
                .WFIFO_DOUT_REG         (WFIFO_DOUT_REG         ),
                .AWFIFO_PTR_BITS        (0                      ),
                .AWFIFO_RAM_TYPE        (AWFIFO_RAM_TYPE        ),
                .AWFIFO_DOUT_REG        (AWFIFO_DOUT_REG        ),
                .BFIFO_PTR_BITS         (BFIFO_PTR_BITS         ),
                .BFIFO_RAM_TYPE         (BFIFO_RAM_TYPE         ),
                .BFIFO_DOUT_REG         (BFIFO_DOUT_REG         ),
                .SWFIFO_PTR_BITS        (SWFIFO_PTR_BITS        ),
                .SWFIFO_RAM_TYPE        (SWFIFO_RAM_TYPE        ),
                .SWFIFO_DOUT_REG        (SWFIFO_DOUT_REG        ),
                .MBFIFO_PTR_BITS        (MBFIFO_PTR_BITS        ),
                .MBFIFO_RAM_TYPE        (MBFIFO_RAM_TYPE        ),
                .MBFIFO_DOUT_REG        (MBFIFO_DOUT_REG        ),
                .DEVICE                 (DEVICE                 ),
                .SIMULATION             (SIMULATION             ),
                .DEBUG                  (DEBUG                  )
            )
        u_axi4_write
            (
                .endian                 (endian                 ),

                .s_awresetn             (m_axi4.aresetn         ),
                .s_awclk                (m_axi4.aclk            ),
                .s_awaddr               (cmd_data[0].addr       ),
                .s_awlen                (cmd_data[0].len        ),
                .s_awlen_max            (cmd_data[0].len_max    ),
                .s_awvalid              (cmd_valid[0]           ),
                .s_awready              (cmd_ready[0]           ),

                .s_wresetn              (s_wresetn              ),
                .s_wclk                 (s_wclk                 ),
                .s_wdata                (write_wdata            ),
                .s_wstrb                (write_wstrb            ),
                .s_wfirst               (write_wfirst[0]        ),
                .s_wlast                (write_wlast[0]         ),
                .s_wvalid               (write_wvalid           ),
                .s_wready               (write_wready           ),

                .s_bresetn              (s_bresetn              ),
                .s_bclk                 (s_bclk                 ),
                .s_bvalid               (write_bvalid           ),
                .s_bready               (write_bready           ),

                .m_axi4                 (m_axi4                 )
            );


    // ---------------------------------------------
    //  write data
    // ---------------------------------------------

    // サイズに合わせてデータ補正
    typedef struct packed {
        s_wstrb_t                   strb;
        s_wdata_t                   data;
    } w_t;

    w_t     write_w;

    jelly3_stream_gate
            #(
                .N                  (N                  ),
                .BYPASS             (BYPASS_GATE        ),
                .DETECTOR_ENABLE    (WDETECTOR_ENABLE   ),
                .DATA_BITS          ($bits(w_t)         ),
                .data_t             (w_t                ),
                .LEN_BITS           ($bits(s_awlen_t)   ),
                .len_t              (s_awlen_t          ),
                .LEN_OFFSET         (S_AWLEN_OFFSET     ),
                .USER_BITS          (1                  ),
                .S_REG              (WDAT_S_REG         ),
                .M_REG              (WDAT_M_REG         ),
                .ASYNC              (WASYNC             ),
                .FIFO_PTR_BITS      (WDATFIFO_PTR_BITS  ),
                .FIFO_DOUT_REG      (WDATFIFO_DOUT_REG  ),
                .FIFO_RAM_TYPE      (WDATFIFO_RAM_TYPE  )
            )
        u_stream_gate
            (
                .reset              (~s_wresetn         ),
                .clk                (s_wclk             ),
                .cke                (1'b1               ),

                .skip               (wskip              ),
                .detect_first       (wdetect_first      ),
                .detect_last        (wdetect_last       ),
                .padding_en         (wpadding_en        ),
                .padding_data       ('{wpadding_strb, wpadding_data}),

                .s_first            (s_wfirst           ),
                .s_last             (s_wlast            ),
                .s_data             ('{s_wstrb, s_wdata}),
                .s_valid            (s_wvalid           ),
                .s_ready            (s_wready           ),

                .m_first            (write_wfirst       ),
                .m_last             (write_wlast        ),
                .m_data             (write_w            ),
                .m_user             (                   ),
                .m_valid            (write_wvalid       ),
                .m_ready            (write_wready       ),

                .s_permit_reset     (m_reset            ),
                .s_permit_clk       (m_axi4.aclk        ),
                .s_permit_cke       (1'b1               ),
                .s_permit_first     (cmd_data[1].first  ),
                .s_permit_last      (cmd_data[1].last   ),
                .s_permit_len       (cmd_data[1].len    ),
                .s_permit_user      (1'b0               ),
                .s_permit_valid     (cmd_valid[1]       ),
                .s_permit_ready     (cmd_ready[1]       )
            );

    assign write_wstrb = write_w.strb;
    assign write_wdata = write_w.data;


    // ---------------------------------------------
    //  write ack
    // ---------------------------------------------

    // B 応答に各次元の first/last を付与
    jelly3_stream_add_syncflag
            #(
                .FIRST_BITS         (N                  ),
                .LAST_BITS          (N                  ),
                .USER_BITS          (1                  ),
                .HAS_FIRST          (1                  ),
                .HAS_LAST           (1                  ),
                .S_REG              (BACK_S_REG         ),
                .M_REG              (BACK_M_REG         ),
                .ASYNC              (BASYNC             ),   // m_aclk -> s_bclk
                .FIFO_PTR_BITS      (BACKFIFO_PTR_BITS  ),
                .FIFO_RAM_TYPE      (BACKFIFO_RAM_TYPE  ),
                .FIFO_DOUT_REG      (BACKFIFO_DOUT_REG  ),
                .DEVICE             (DEVICE             ),
                .SIMULATION         (SIMULATION         ),
                .DEBUG              (DEBUG              )
            )
        u_stream_add_syncflag_b
            (
                .reset              (~s_bresetn         ),
                .clk                (s_bclk             ),
                .cke                (1'b1               ),

                .s_first            (1'b1               ),
                .s_last             (1'b1               ),
                .s_user             (1'b0               ),
                .s_valid            (write_bvalid       ),
                .s_ready            (write_bready       ),

                .m_first            (                   ),
                .m_last             (                   ),
                .m_added_first      (s_bfirst           ),
                .m_added_last       (s_blast            ),
                .m_user             (                   ),
                .m_valid            (s_bvalid           ),
                .m_ready            (s_bready           ),

                .s_add_reset        (m_reset            ),
                .s_add_clk          (m_axi4.aclk        ),
                .s_add_cke          (1'b1               ),
                .s_add_first        (cmd_data[2].first  ),
                .s_add_last         (cmd_data[2].last   ),
                .s_add_valid        (cmd_valid[2]       ),
                .s_add_ready        (cmd_ready[2]       )
            );

endmodule


`default_nettype wire


// end of file
