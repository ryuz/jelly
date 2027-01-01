// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// AXI4 N次元データ読み出しコア
//
//  s_ar で与えた N 次元の矩形領域を読み出して s_r に出力する.
//  次元 0 は連続アクセス(s_arstep[0] は無視)で, 次元 1 以上を
//  jelly3_address_generator_nd で 1 次元コマンドに展開して jelly3_axi4_read に渡す.
//  s_r には各次元の first/last を, 読み出し完了の s_c にも各次元の first/last を付与する.
module jelly3_axi4_read_nd
        #(
            parameter   int     N                = 1                ,

            parameter   bit     ARASYNC          = 1                ,
            parameter   bit     RASYNC           = 1                ,
            parameter   bit     CASYNC           = 1                ,

            parameter   int     BYTE_BITS        = 8                ,
            parameter   type    byte_t           = logic [BYTE_BITS-1:0],
            parameter   bit     BYPASS_GATE      = 0                ,   // 互換用 (未使用)
            parameter   bit     BYPASS_ALIGN     = 0                ,
            parameter   bit     ALLOW_UNALIGNED  = 0                ,

            parameter   bit     HAS_RFIRST       = 0                ,
            parameter   bit     HAS_RLAST        = 1                ,

            parameter   int     ADDR_BITS        = 32               ,   // m_axi4.ADDR_BITS と一致させること
            parameter   type    addr_t           = logic [ADDR_BITS-1:0],
            parameter   int     LEN_BITS         = 8                ,   // m_axi4.LEN_BITS と一致させること
            parameter   type    len_t            = logic [LEN_BITS-1:0],
            parameter   int     AXI4_ALIGN       = 12               ,   // 2^12 = 4k が境界
            parameter   int     AXI4_ARID        = 0                ,
            parameter   bit     [0:0]   AXI4_ARLOCK   = 1'b0        ,
            parameter   bit     [3:0]   AXI4_ARCACHE  = 4'b0001     ,
            parameter   bit     [2:0]   AXI4_ARPROT   = 3'b000      ,
            parameter   int     AXI4_ARQOS       = 0                ,
            parameter   bit     [3:0]   AXI4_ARREGION = 4'b0000     ,

            parameter   int     S_RDATA_BITS     = 32               ,
            parameter   type    s_rdata_t        = logic [S_RDATA_BITS-1:0],
            parameter   int     S_ARSTEP_BITS    = ADDR_BITS        ,
            parameter   type    s_arstep_t       = logic [S_ARSTEP_BITS-1:0],
            parameter   int     S_ARLEN_BITS     = 12               ,
            parameter   type    s_arlen_t        = logic [S_ARLEN_BITS-1:0],
            parameter   bit     S_ARLEN_OFFSET   = 1'b1             ,

            parameter   int     CAPACITY_BITS    = S_ARLEN_BITS     ,   // 内部キューイング用
            parameter   type    capacity_t       = logic [CAPACITY_BITS-1:0],

            parameter   bit     CONVERT_S_REG    = 0                ,

            parameter   int     RFIFO_PTR_BITS   = 9                ,
            parameter           RFIFO_RAM_TYPE   = "block"          ,
            parameter   bit     RFIFO_DOUT_REG   = 1                ,

            parameter   int     ARFIFO_PTR_BITS  = 4                ,
            parameter           ARFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     ARFIFO_DOUT_REG  = 0                ,

            parameter   int     SRFIFO_PTR_BITS  = 4                ,
            parameter           SRFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     SRFIFO_DOUT_REG  = 0                ,

            parameter   int     MRFIFO_PTR_BITS  = 4                ,
            parameter           MRFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     MRFIFO_DOUT_REG  = 0                ,

            parameter   int     RACKFIFO_PTR_BITS = 4               ,
            parameter           RACKFIFO_RAM_TYPE = "distributed"   ,
            parameter   bit     RACKFIFO_DOUT_REG = 0               ,
            parameter   bit     RACK_S_REG       = 0                ,
            parameter   bit     RACK_M_REG       = 1                ,

            parameter   int     CACKFIFO_PTR_BITS = 4               ,
            parameter           CACKFIFO_RAM_TYPE = "distributed"   ,
            parameter   bit     CACKFIFO_DOUT_REG = 0               ,
            parameter   bit     CACK_S_REG       = 0                ,
            parameter   bit     CACK_M_REG       = 0                ,

            parameter           DEVICE           = "RTL"            ,
            parameter           SIMULATION       = "false"          ,
            parameter           DEBUG            = "false"
        )
        (
            input   var logic                                   endian          ,

            input   var logic                                   s_arresetn      ,
            input   var logic                                   s_arclk         ,
            input   var addr_t                                  s_araddr        ,
            input   var len_t                                   s_arlen_max     ,
            input   var s_arstep_t [N-1:0]                      s_arstep        ,   // step0は無視(連続アクセスのみ)
            input   var s_arlen_t [N-1:0]                       s_arlen         ,
            input   var logic                                   s_arvalid       ,
            output  var logic                                   s_arready       ,

            input   var logic                                   s_rresetn       ,
            input   var logic                                   s_rclk          ,
            output  var s_rdata_t                               s_rdata         ,
            output  var logic   [N-1:0]                         s_rfirst        ,
            output  var logic   [N-1:0]                         s_rlast         ,
            output  var logic                                   s_rvalid        ,
            input   var logic                                   s_rready        ,

            input   var logic                                   s_cresetn       ,
            input   var logic                                   s_cclk          ,
            output  var logic   [N-1:0]                         s_cfirst        ,
            output  var logic   [N-1:0]                         s_clast         ,
            output  var logic                                   s_cvalid        ,
            input   var logic                                   s_cready        ,

            jelly3_axi4_if.mr                                   m_axi4
        );


    // ---------------------------------------------
    //  local parameter
    // ---------------------------------------------

    localparam  type    flag_t   = logic    [N-1:0];

    // r に first/last を付与するか
    localparam  bit     USE_RFLAG = HAS_RFIRST || HAS_RLAST;

    logic   m_reset;
    assign m_reset = ~m_axi4.aresetn;


    // ---------------------------------------------
    //  N-Dimension addressing
    // ---------------------------------------------

    // m_aclk 側にクロック載せ替え
    typedef struct packed {
        addr_t                  addr;
        len_t                   len_max;
        s_arstep_t [N-1:0]      step;
        s_arlen_t [N-1:0]       len;
    } ar_t;

    ar_t        arfifo_data;
    logic       arfifo_valid;
    logic       arfifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (ARASYNC            ),
                .PTR_BITS       (ARFIFO_PTR_BITS    ),
                .data_t         (ar_t               ),
                .RAM_TYPE       (ARFIFO_RAM_TYPE    ),
                .DOUT_REG       (ARFIFO_DOUT_REG    ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_ar
            (
                .s_reset        (~s_arresetn        ),
                .s_clk          (s_arclk            ),
                .s_cke          (1'b1               ),
                .s_data         ('{s_araddr, s_arlen_max, s_arstep, s_arlen}),
                .s_valid        (s_arvalid          ),
                .s_ready        (s_arready          ),
                .s_free_size    (                   ),
                .m_reset        (m_reset            ),
                .m_clk          (m_axi4.aclk        ),
                .m_cke          (1'b1               ),
                .m_data         (arfifo_data        ),
                .m_valid        (arfifo_valid       ),
                .m_ready        (arfifo_ready       ),
                .m_data_size    (                   )
            );


    // address generate
    typedef struct packed {
        s_arlen_t   len;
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
                    .STEP_BITS              ($bits(s_arstep_t)  ),
                    .step_t                 (s_arstep_t         ),
                    .LEN_BITS               ($bits(s_arlen_t)   ),
                    .len_t                  (s_arlen_t          ),
                    .LEN_OFFSET             (S_ARLEN_OFFSET     ),
                    .USER_BITS              ($bits(adrgen_user_t)),
                    .user_t                 (adrgen_user_t      ),
                    .S_REG                  (0                  )
                )
            u_address_generator_nd
                (
                    .reset                  (m_reset            ),
                    .clk                    (m_axi4.aclk        ),
                    .cke                    (1'b1               ),
                    .s_addr                 (arfifo_data.addr   ),
                    .s_step                 (arfifo_data.step[N-1:1]),
                    .s_len                  (arfifo_data.len [N-1:1]),
                    .s_user                 ('{arfifo_data.len[0], arfifo_data.len_max}),
                    .s_valid                (arfifo_valid       ),
                    .s_ready                (arfifo_ready       ),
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
        assign adrgen_addr   = arfifo_data.addr;
        assign adrgen_user   = '{arfifo_data.len[0], arfifo_data.len_max};
        assign adrgen_first  = '1;
        assign adrgen_last   = '1;
        assign adrgen_valid  = arfifo_valid;
        assign arfifo_ready  = adrgen_ready;
    end


    // コマンド分岐 (0:読み出しコア, 1:r フラグ, 2:c フラグ)
    typedef struct packed {
        addr_t      addr;
        s_arlen_t   len;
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
    //  1D read core
    // ---------------------------------------------

    s_rdata_t   read_rdata;
    logic       read_rfirst;
    logic       read_rlast;
    logic       read_rvalid;
    logic       read_rready;

    logic       read_cvalid;
    logic       read_cready;

    jelly3_axi4_read
            #(
                .ARASYNC                (0                      ),
                .RASYNC                 (RASYNC                 ),
                .CASYNC                 (CASYNC                 ),
                .BYTE_BITS              ($bits(byte_t)          ),
                .byte_t                 (byte_t                 ),
                .BYPASS_GATE            (0                      ),
                .BYPASS_ALIGN           (BYPASS_ALIGN           ),
                .ALLOW_UNALIGNED        (ALLOW_UNALIGNED        ),
                .HAS_RFIRST             (HAS_RFIRST             ),
                .HAS_RLAST              (USE_RFLAG              ),
                .ADDR_BITS              ($bits(addr_t)          ),
                .addr_t                 (addr_t                 ),
                .LEN_BITS               ($bits(len_t)           ),
                .len_t                  (len_t                  ),
                .AXI4_ALIGN             (AXI4_ALIGN             ),
                .AXI4_ARID              (AXI4_ARID              ),
                .AXI4_ARLOCK            (AXI4_ARLOCK            ),
                .AXI4_ARCACHE           (AXI4_ARCACHE           ),
                .AXI4_ARPROT            (AXI4_ARPROT            ),
                .AXI4_ARQOS             (AXI4_ARQOS             ),
                .AXI4_ARREGION          (AXI4_ARREGION          ),
                .S_RDATA_BITS           ($bits(s_rdata_t)       ),
                .s_rdata_t              (s_rdata_t              ),
                .S_ARLEN_BITS           ($bits(s_arlen_t)       ),
                .s_arlen_t              (s_arlen_t              ),
                .S_ARLEN_OFFSET         (S_ARLEN_OFFSET         ),
                .CAPACITY_BITS          ($bits(capacity_t)      ),
                .capacity_t             (capacity_t             ),
                .CONVERT_S_REG          (CONVERT_S_REG          ),
                .RFIFO_PTR_BITS         (RFIFO_PTR_BITS         ),
                .RFIFO_RAM_TYPE         (RFIFO_RAM_TYPE         ),
                .RFIFO_DOUT_REG         (RFIFO_DOUT_REG         ),
                .ARFIFO_PTR_BITS        (0                      ),
                .ARFIFO_RAM_TYPE        (ARFIFO_RAM_TYPE        ),
                .ARFIFO_DOUT_REG        (ARFIFO_DOUT_REG        ),
                .SRFIFO_PTR_BITS        (SRFIFO_PTR_BITS        ),
                .SRFIFO_RAM_TYPE        (SRFIFO_RAM_TYPE        ),
                .SRFIFO_DOUT_REG        (SRFIFO_DOUT_REG        ),
                .MRFIFO_PTR_BITS        (MRFIFO_PTR_BITS        ),
                .MRFIFO_RAM_TYPE        (MRFIFO_RAM_TYPE        ),
                .MRFIFO_DOUT_REG        (MRFIFO_DOUT_REG        ),
                .DEVICE                 (DEVICE                 ),
                .SIMULATION             (SIMULATION             ),
                .DEBUG                  (DEBUG                  )
            )
        u_axi4_read
            (
                .endian                 (endian                 ),

                .s_arresetn             (m_axi4.aresetn         ),
                .s_arclk                (m_axi4.aclk            ),
                .s_araddr               (cmd_data[0].addr       ),
                .s_arlen                (cmd_data[0].len        ),
                .s_arlen_max            (cmd_data[0].len_max    ),
                .s_arvalid              (cmd_valid[0]           ),
                .s_arready              (cmd_ready[0]           ),

                .s_rresetn              (s_rresetn              ),
                .s_rclk                 (s_rclk                 ),
                .s_rdata                (read_rdata             ),
                .s_rfirst               (read_rfirst            ),
                .s_rlast                (read_rlast             ),
                .s_rvalid               (read_rvalid            ),
                .s_rready               (read_rready            ),

                .s_cresetn              (s_cresetn              ),
                .s_cclk                 (s_cclk                 ),
                .s_cvalid               (read_cvalid            ),
                .s_cready               (read_cready            ),

                .m_axi4                 (m_axi4                 )
            );


    // ---------------------------------------------
    //  read data
    // ---------------------------------------------

    if ( USE_RFLAG ) begin : blk_rflag
        // r に各次元の first/last を付与 (read_rlast でコマンドを区切る)
        jelly3_stream_add_syncflag
                #(
                    .FIRST_BITS         (N                  ),
                    .LAST_BITS          (N                  ),
                    .USER_BITS          ($bits(s_rdata_t)   ),
                    .user_t             (s_rdata_t          ),
                    .HAS_FIRST          (HAS_RFIRST         ),
                    .HAS_LAST           (HAS_RLAST          ),
                    .S_REG              (RACK_S_REG         ),
                    .M_REG              (RACK_M_REG         ),
                    .ASYNC              (RASYNC             ),   // m_aclk -> s_rclk
                    .FIFO_PTR_BITS      (RACKFIFO_PTR_BITS  ),
                    .FIFO_RAM_TYPE      (RACKFIFO_RAM_TYPE  ),
                    .FIFO_DOUT_REG      (RACKFIFO_DOUT_REG  ),
                    .DEVICE             (DEVICE             ),
                    .SIMULATION         (SIMULATION         ),
                    .DEBUG              (DEBUG              )
                )
            u_stream_add_syncflag_r
                (
                    .reset              (~s_rresetn         ),
                    .clk                (s_rclk             ),
                    .cke                (1'b1               ),

                    .s_first            (read_rfirst        ),
                    .s_last             (read_rlast         ),
                    .s_user             (read_rdata         ),
                    .s_valid            (read_rvalid        ),
                    .s_ready            (read_rready        ),

                    .m_first            (                   ),
                    .m_last             (                   ),
                    .m_added_first      (s_rfirst           ),
                    .m_added_last       (s_rlast            ),
                    .m_user             (s_rdata            ),
                    .m_valid            (s_rvalid           ),
                    .m_ready            (s_rready           ),

                    .s_add_reset        (m_reset            ),
                    .s_add_clk          (m_axi4.aclk        ),
                    .s_add_cke          (1'b1               ),
                    .s_add_first        (cmd_data[1].first  ),
                    .s_add_last         (cmd_data[1].last   ),
                    .s_add_valid        (cmd_valid[1]       ),
                    .s_add_ready        (cmd_ready[1]       )
                );
    end
    else begin : blk_no_rflag
        assign s_rdata      = read_rdata;
        assign s_rfirst     = '0;
        assign s_rlast      = '0;
        assign s_rvalid     = read_rvalid;
        assign read_rready  = s_rready;
        assign cmd_ready[1] = 1'b1;
    end


    // ---------------------------------------------
    //  read ack
    // ---------------------------------------------

    // c に各次元の first/last を付与
    jelly3_stream_add_syncflag
            #(
                .FIRST_BITS         (N                  ),
                .LAST_BITS          (N                  ),
                .USER_BITS          (1                  ),
                .HAS_FIRST          (1                  ),
                .HAS_LAST           (1                  ),
                .S_REG              (CACK_S_REG         ),
                .M_REG              (CACK_M_REG         ),
                .ASYNC              (CASYNC             ),   // m_aclk -> s_cclk
                .FIFO_PTR_BITS      (CACKFIFO_PTR_BITS  ),
                .FIFO_RAM_TYPE      (CACKFIFO_RAM_TYPE  ),
                .FIFO_DOUT_REG      (CACKFIFO_DOUT_REG  ),
                .DEVICE             (DEVICE             ),
                .SIMULATION         (SIMULATION         ),
                .DEBUG              (DEBUG              )
            )
        u_stream_add_syncflag_c
            (
                .reset              (~s_cresetn         ),
                .clk                (s_cclk             ),
                .cke                (1'b1               ),

                .s_first            (1'b1               ),
                .s_last             (1'b1               ),
                .s_user             (1'b0               ),
                .s_valid            (read_cvalid        ),
                .s_ready            (read_cready        ),

                .m_first            (                   ),
                .m_last             (                   ),
                .m_added_first      (s_cfirst           ),
                .m_added_last       (s_clast            ),
                .m_user             (                   ),
                .m_valid            (s_cvalid           ),
                .m_ready            (s_cready           ),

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
