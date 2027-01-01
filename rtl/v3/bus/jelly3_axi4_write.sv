// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// AXI4 データ書き込みコア
//
//  s_aw でアドレスと長さ(S側データ幅単位)を受け取り, s_w のデータを
//  m_axi4 に書き込む. 書き込み完了(コマンド単位)を s_b で通知する.
//
//   - S 側データ幅(S_WDATA_BITS)はバイト単位で任意. M 側は m_axi4 の幅(2のべき乗)
//   - データ幅変換は W FIFO の手前で行う
//   - W FIFO に書き込み済みのデータ量の範囲でのみ AW を発行する
//   - バーストは s_awlen_max+1 ビート以下に分割し, さらに 2^AXI4_ALIGN 境界で分割する
//     (境界は何度跨いでもよい)
module jelly3_axi4_write
        #(
            parameter   bit     AWASYNC          = 1                ,
            parameter   bit     WASYNC           = 1                ,
            parameter   bit     BASYNC           = 1                ,

            parameter   int     BYTE_BITS        = 8                ,
            parameter   type    byte_t           = logic [BYTE_BITS-1:0],
            parameter   bit     BYPASS_GATE      = 1                ,   // s_w の長さ管理を省略 (HAS_WLAST=0 かつ ALLOW_UNALIGNED=0 の時のみ有効)
            parameter   bit     BYPASS_ALIGN     = 0                ,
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
            parameter   int     S_AWLEN_BITS     = 10               ,
            parameter   type    s_awlen_t        = logic [S_AWLEN_BITS-1:0],
            parameter   bit     S_AWLEN_OFFSET   = 1'b1             ,

            parameter   int     CAPACITY_BITS    = S_AWLEN_BITS     ,   // 内部キューイング用 (M 側ビート数)
            parameter   type    capacity_t       = logic [CAPACITY_BITS-1:0],

            parameter   bit     CONVERT_S_REG    = 0                ,

            parameter   int     WFIFO_PTR_BITS   = 9                ,
            parameter           WFIFO_RAM_TYPE   = "block"          ,
            parameter   bit     WFIFO_DOUT_REG   = 1                ,

            parameter   int     AWFIFO_PTR_BITS  = 4                ,   // AWASYNC=0 で 0 を指定すると FIFO を省略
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

            parameter           DEVICE           = "RTL"            ,
            parameter           SIMULATION       = "false"          ,
            parameter           DEBUG            = "false"
        )
        (
            input   var logic                       endian      ,

            input   var logic                       s_awresetn  ,
            input   var logic                       s_awclk     ,
            input   var addr_t                      s_awaddr    ,
            input   var s_awlen_t                   s_awlen     ,
            input   var len_t                       s_awlen_max ,
            input   var logic                       s_awvalid   ,
            output  var logic                       s_awready   ,

            input   var logic                       s_wresetn   ,
            input   var logic                       s_wclk      ,
            input   var s_wdata_t                   s_wdata     ,
            input   var s_wstrb_t                   s_wstrb     ,
            input   var logic                       s_wfirst    ,
            input   var logic                       s_wlast     ,
            input   var logic                       s_wvalid    ,
            output  var logic                       s_wready    ,

            input   var logic                       s_bresetn   ,
            input   var logic                       s_bclk      ,
            output  var logic                       s_bvalid    ,
            input   var logic                       s_bready    ,

            jelly3_axi4_if.mw                       m_axi4
        );


    // ---------------------------------
    //  local parameter
    // ---------------------------------

    localparam  int     M_NUM        = m_axi4.STRB_BITS;
    localparam  int     M_DATA_SIZE  = $clog2(M_NUM);
    localparam  int     S_NUM        = $bits(s_wstrb_t);
    localparam  int     ALIGN_BITS   = M_DATA_SIZE > 0 ? M_DATA_SIZE : 1;

    localparam  type    align_t      = logic    [ALIGN_BITS-1:0];

    // ALLOW_UNALIGNED 時はゲートで長さとアライメントを管理する必要がある
    localparam  bit     GATE_BYPASS  = BYPASS_GATE && !HAS_WLAST && !ALLOW_UNALIGNED;

    initial begin
        if ( m_axi4.ADDR_BITS != $bits(addr_t) ) $error("ERROR: m_axi4.ADDR_BITS != ADDR_BITS");
        if ( m_axi4.LEN_BITS  != $bits(len_t) ) $error("ERROR: m_axi4.LEN_BITS != LEN_BITS");
        if ( m_axi4.BYTE_BITS != $bits(byte_t) ) $error("ERROR: m_axi4.BYTE_BITS != BYTE_BITS");
        if ( $bits(s_wdata_t) != S_NUM * $bits(byte_t) ) $error("ERROR: S_WDATA_BITS != S_WSTRB_BITS * BYTE_BITS");
    end

    logic   m_reset;
    assign m_reset = ~m_axi4.aresetn;

    addr_t  addr_mask;
    assign addr_mask = ALLOW_UNALIGNED ? '0 : addr_t'((1 << M_DATA_SIZE) - 1);


    // ---------------------------------
    //  AW : s_awclk -> m_aclk
    // ---------------------------------

    typedef struct packed {
        addr_t      addr;
        s_awlen_t   len;
        len_t       len_max;
    } aw_t;

    aw_t        awfifo_data;
    logic       awfifo_valid;
    logic       awfifo_ready;

    if ( !AWASYNC && AWFIFO_PTR_BITS == 0 ) begin : blk_aw_bypass
        // 同期かつ FIFO 不要の場合は素通し
        assign awfifo_data  = '{s_awaddr & ~addr_mask, s_awlen, s_awlen_max};
        assign awfifo_valid = s_awvalid;
        assign s_awready    = awfifo_ready;
    end
    else begin : blk_aw_fifo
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
                    .s_data         ('{s_awaddr & ~addr_mask, s_awlen, s_awlen_max}),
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
    end


    // S 側の長さを M 側のビート数に変換
    typedef struct packed {
        len_t       len_max;
        s_awlen_t   s_len;
    } adrcnv_user_t;

    addr_t          adrcnv_addr;
    align_t         adrcnv_align;
    capacity_t      adrcnv_len;
    adrcnv_user_t   adrcnv_user;
    logic           adrcnv_valid;
    logic           adrcnv_ready;

    jelly3_address_width_convert
            #(
                .ALLOW_UNALIGNED    (ALLOW_UNALIGNED    ),
                .ADDR_BITS          ($bits(addr_t)      ),
                .addr_t             (addr_t             ),
                .USER_BITS          ($bits(adrcnv_user_t)),
                .user_t             (adrcnv_user_t      ),
                .S_UNIT             (S_NUM              ),
                .M_UNIT_SIZE        (M_DATA_SIZE        ),
                .S_LEN_BITS         ($bits(s_awlen_t)   ),
                .s_len_t            (s_awlen_t          ),
                .S_LEN_OFFSET       (S_AWLEN_OFFSET     ),
                .M_LEN_BITS         ($bits(capacity_t)  ),
                .m_len_t            (capacity_t         ),
                .M_LEN_OFFSET       (1'b1               ),
                .ALIGN_BITS         (ALIGN_BITS         ),
                .S_REG              (0                  )
            )
        u_address_width_convert
            (
                .reset              (m_reset            ),
                .clk                (m_axi4.aclk        ),
                .cke                (1'b1               ),
                .s_addr             (awfifo_data.addr   ),
                .s_len              (awfifo_data.len    ),
                .s_user             ('{awfifo_data.len_max, awfifo_data.len}),
                .s_valid            (awfifo_valid       ),
                .s_ready            (awfifo_ready       ),
                .m_addr             (adrcnv_addr        ),
                .m_align            (adrcnv_align       ),
                .m_len              (adrcnv_len         ),
                .m_user             (adrcnv_user        ),
                .m_valid            (adrcnv_valid       ),
                .m_ready            (adrcnv_ready       )
            );


    // アドレスコマンド用とデータ長管理用に分岐
    typedef struct packed {
        addr_t      addr;
        capacity_t  len;
        len_t       len_max;
        s_awlen_t   s_len;
        align_t     align;
    } cmd0_t;

    cmd0_t  [1:0]   cmd0_data;
    logic   [1:0]   cmd0_valid;
    logic   [1:0]   cmd0_ready;

    jelly3_stream_broadcast
            #(
                .NUM            (2                  ),
                .data_t         (cmd0_t             ),
                .S_REG          (0                  ),
                .M_REG          (1                  )
            )
        u_stream_broadcast_cmd0
            (
                .reset          (m_reset            ),
                .clk            (m_axi4.aclk        ),
                .cke            (1'b1               ),
                .s_data         ('{adrcnv_addr, adrcnv_len, adrcnv_user.len_max, adrcnv_user.s_len, adrcnv_align}),
                .s_valid        (adrcnv_valid       ),
                .s_ready        (adrcnv_ready       ),
                .m_data         (cmd0_data          ),
                .m_valid        (cmd0_valid         ),
                .m_ready        (cmd0_ready         )
            );


    // ---------------------------------
    //  W : s_wclk
    // ---------------------------------

    // データ長管理を s_w 側クロックへ
    typedef struct packed {
        s_awlen_t   len;
        align_t     align;
    } swfifo_t;

    swfifo_t    swfifo_data;
    logic       swfifo_valid;
    logic       swfifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (WASYNC             ),
                .PTR_BITS       (SWFIFO_PTR_BITS    ),
                .data_t         (swfifo_t           ),
                .RAM_TYPE       (SWFIFO_RAM_TYPE    ),
                .DOUT_REG       (SWFIFO_DOUT_REG    ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_sw
            (
                .s_reset        (m_reset            ),
                .s_clk          (m_axi4.aclk        ),
                .s_cke          (1'b1               ),
                .s_data         ('{cmd0_data[1].s_len, cmd0_data[1].align}),
                .s_valid        (cmd0_valid[1]      ),
                .s_ready        (cmd0_ready[1]      ),
                .s_free_size    (                   ),
                .m_reset        (~s_wresetn         ),
                .m_clk          (s_wclk             ),
                .m_cke          (1'b1               ),
                .m_data         (swfifo_data        ),
                .m_valid        (swfifo_valid       ),
                .m_ready        (swfifo_ready       ),
                .m_data_size    (                   )
            );


    // 長さ分だけデータを通す (last とアライメントを付与)
    typedef struct packed {
        logic   [S_NUM-1:0]     strb;
        byte_t  [S_NUM-1:0]     data;
    } s_w_t;

    logic       gate_first;
    logic       gate_last;
    s_w_t       gate_data;
    align_t     gate_align;
    logic       gate_valid;
    logic       gate_ready;

    jelly3_stream_gate
            #(
                .N                  (1                  ),
                .BYPASS             (GATE_BYPASS        ),
                .DETECTOR_ENABLE    (0                  ),
                .DATA_BITS          ($bits(s_w_t)       ),
                .data_t             (s_w_t              ),
                .LEN_BITS           ($bits(s_awlen_t)   ),
                .len_t              (s_awlen_t          ),
                .LEN_OFFSET         (S_AWLEN_OFFSET     ),
                .USER_BITS          (ALIGN_BITS         ),
                .user_t             (align_t            ),
                .S_REG              (0                  ),
                .M_REG              (1                  ),
                .ASYNC              (0                  )
            )
        u_stream_gate_s
            (
                .reset              (~s_wresetn         ),
                .clk                (s_wclk             ),
                .cke                (1'b1               ),

                .skip               (1'b0               ),
                .detect_first       (1'b0               ),
                .detect_last        (1'b0               ),
                .padding_en         (1'b0               ),
                .padding_data       ('0                 ),

                .s_first            (HAS_WFIRST ? s_wfirst : 1'b0),
                .s_last             (HAS_WLAST  ? s_wlast  : 1'b0),
                .s_data             ('{HAS_WSTRB ? s_wstrb : '1, s_wdata}),
                .s_valid            (s_wvalid           ),
                .s_ready            (s_wready           ),

                .m_first            (gate_first         ),
                .m_last             (gate_last          ),
                .m_data             (gate_data          ),
                .m_user             (gate_align         ),
                .m_valid            (gate_valid         ),
                .m_ready            (gate_ready         ),

                .s_permit_reset     (~s_wresetn         ),
                .s_permit_clk       (s_wclk             ),
                .s_permit_cke       (1'b1               ),
                .s_permit_first     (1'b1               ),
                .s_permit_last      (1'b1               ),
                .s_permit_len       (swfifo_data.len    ),
                .s_permit_user      (swfifo_data.align  ),
                .s_permit_valid     (swfifo_valid       ),
                .s_permit_ready     (swfifo_ready       )
            );


    // M 側の幅に変換
    logic                   conv_last;
    logic   [M_NUM-1:0]     conv_strb;
    byte_t  [M_NUM-1:0]     conv_data;
    logic                   conv_valid;
    logic                   conv_ready;

    jelly3_stream_width_convert
            #(
                .UNIT_BITS          ($bits(byte_t)      ),
                .unit_t             (byte_t             ),
                .S_NUM              (S_NUM              ),
                .M_NUM              (M_NUM              ),
                .USE_FIRST          (0                  ),
                .USE_LAST           (ALLOW_UNALIGNED    ),
                .USE_STRB           (ALLOW_UNALIGNED    ),
                .USE_KEEP           (0                  ),
                .AUTO_FIRST         (ALLOW_UNALIGNED    ),
                .USE_ALIGN_S        (0                  ),
                .USE_ALIGN_M        (ALLOW_UNALIGNED    ),
                .FIRST_OVERWRITE    (0                  ),
                .FIRST_FORCE_LAST   (0                  ),
                .ALIGN_M_BITS       (ALIGN_BITS         ),
                .align_m_t          (align_t            ),
                .S_REG              (CONVERT_S_REG      ),
                .M_REG              (1                  )
            )
        u_stream_width_convert
            (
                .reset              (~s_wresetn         ),
                .clk                (s_wclk             ),
                .cke                (1'b1               ),
                .endian             (endian             ),
                .padding            ('0                 ),
                .s_align_s          ('0                 ),
                .s_align_m          (gate_align         ),
                .s_first            (1'b0               ),
                .s_last             (gate_last          ),
                .s_data             (gate_data.data     ),
                .s_strb             (gate_data.strb     ),
                .s_keep             ('1                 ),
                .s_user_f           ('0                 ),
                .s_user_l           ('0                 ),
                .s_valid            (gate_valid         ),
                .s_ready            (gate_ready         ),
                .m_first            (                   ),
                .m_last             (conv_last          ),
                .m_data             (conv_data          ),
                .m_strb             (conv_strb          ),
                .m_keep             (                   ),
                .m_user_f           (                   ),
                .m_user_l           (                   ),
                .m_valid            (conv_valid         ),
                .m_ready            (conv_ready         )
            );


    // W FIFO : s_wclk -> m_aclk
    typedef struct packed {
        logic   [M_NUM-1:0]     strb;
        byte_t  [M_NUM-1:0]     data;
    } m_w_t;

    m_w_t       wfifo_data;
    logic       wfifo_valid;
    logic       wfifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (WASYNC             ),
                .PTR_BITS       (WFIFO_PTR_BITS     ),
                .data_t         (m_w_t              ),
                .RAM_TYPE       (WFIFO_RAM_TYPE     ),
                .DOUT_REG       (WFIFO_DOUT_REG     ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_w
            (
                .s_reset        (~s_wresetn         ),
                .s_clk          (s_wclk             ),
                .s_cke          (1'b1               ),
                .s_data         ('{ALLOW_UNALIGNED ? conv_strb : '1, conv_data}),
                .s_valid        (conv_valid         ),
                .s_ready        (conv_ready         ),
                .s_free_size    (                   ),
                .m_reset        (m_reset            ),
                .m_clk          (m_axi4.aclk        ),
                .m_cke          (1'b1               ),
                .m_data         (wfifo_data         ),
                .m_valid        (wfifo_valid        ),
                .m_ready        (wfifo_ready        ),
                .m_data_size    (                   )
            );


    // W FIFO への書き込み量を m_aclk 側へ (AW 発行の容量管理用)
    capacity_t  wr_size;
    logic       wr_valid;

    jelly3_capacity_async
            #(
                .ASYNC                  (WASYNC             ),
                .CAPACITY_BITS          ($bits(capacity_t)  ),
                .capacity_t             (capacity_t         ),
                .REQUEST_BITS           (1                  ),
                .ISSUE_BITS             ($bits(capacity_t)  ),
                .issue_t                (capacity_t         ),
                .REQUEST_SIZE_OFFSET    (1'b1               ),
                .ISSUE_SIZE_OFFSET      (1'b0               )
            )
        u_capacity_async
            (
                .s_reset                (~s_wresetn         ),
                .s_clk                  (s_wclk             ),
                .s_cke                  (1'b1               ),
                .s_request_size         (1'b0               ),
                .s_request_valid        (conv_valid & conv_ready),
                .s_queued_request       (                   ),

                .m_reset                (m_reset            ),
                .m_clk                  (m_axi4.aclk        ),
                .m_cke                  (1'b1               ),
                .m_issue_size           (wr_size            ),
                .m_issue_valid          (wr_valid           ),
                .m_issue_ready          (1'b1               ),
                .m_queued_request       (                   )
            );


    // ---------------------------------
    //  AW command : m_aclk
    // ---------------------------------

    // 最大バースト長で分割
    addr_t      adrgen_addr;
    len_t       adrgen_len;
    logic       adrgen_last;
    logic       adrgen_valid;
    logic       adrgen_ready;

    jelly3_address_generator
            #(
                .ADDR_BITS              ($bits(addr_t)      ),
                .addr_t                 (addr_t             ),
                .ADDR_UNIT              (1 << M_DATA_SIZE   ),
                .SIZE_BITS              ($bits(capacity_t)  ),
                .size_t                 (capacity_t         ),
                .SIZE_OFFSET            (1'b1               ),
                .LEN_BITS               ($bits(len_t)       ),
                .len_t                  (len_t              ),
                .LEN_OFFSET             (1'b1               ),
                .S_REG                  (0                  )
            )
        u_address_generator
            (
                .reset                  (m_reset            ),
                .clk                    (m_axi4.aclk        ),
                .cke                    (1'b1               ),
                .s_addr                 (cmd0_data[0].addr  ),
                .s_size                 (cmd0_data[0].len   ),
                .s_max_len              (cmd0_data[0].len_max),
                .s_valid                (cmd0_valid[0]      ),
                .s_ready                (cmd0_ready[0]      ),
                .m_addr                 (adrgen_addr        ),
                .m_len                  (adrgen_len         ),
                .m_last                 (adrgen_last        ),
                .m_valid                (adrgen_valid       ),
                .m_ready                (adrgen_ready       )
            );


    // W FIFO に書き込み済みの分だけ発行
    typedef struct packed {
        logic       last;
        addr_t      addr;
    } capsize_user_t;

    capsize_user_t  capsize_user;
    len_t           capsize_len;
    logic           capsize_valid;
    logic           capsize_ready;

    jelly3_capacity_size
            #(
                .CAPACITY_BITS          ($bits(capacity_t)  ),
                .capacity_t             (capacity_t         ),
                .USER_BITS              ($bits(capsize_user_t)),
                .user_t                 (capsize_user_t     ),
                .SIZE_BITS              ($bits(len_t)       ),
                .size_t                 (len_t              ),
                .SIZE_OFFSET            (1'b1               ),
                .CHARGE_BITS            ($bits(capacity_t)  ),
                .charge_t               (capacity_t         ),
                .CHARGE_OFFSET          (1'b0               ),
                .S_REG                  (1                  ),
                .M_REG                  (1                  )
            )
        u_capacity_size
            (
                .reset                  (m_reset            ),
                .clk                    (m_axi4.aclk        ),
                .cke                    (1'b1               ),
                .initial_capacity       ('0                 ),
                .current_capacity       (                   ),
                .s_charge_size          (wr_size            ),
                .s_charge_valid         (wr_valid           ),
                .s_cmd_user             ('{adrgen_last, adrgen_addr}),
                .s_cmd_size             (adrgen_len         ),
                .s_cmd_valid            (adrgen_valid       ),
                .s_cmd_ready            (adrgen_ready       ),
                .m_cmd_user             (capsize_user       ),
                .m_cmd_size             (capsize_len        ),
                .m_cmd_valid            (capsize_valid      ),
                .m_cmd_ready            (capsize_ready      )
            );


    // 境界(2^AXI4_ALIGN)で分割
    addr_t      align_addr;
    len_t       align_len;
    logic       align_last;
    logic       align_valid;
    logic       align_ready;

    jelly3_address_align_split
            #(
                .BYPASS                 (BYPASS_ALIGN       ),
                .USER_BITS              (1                  ),
                .ADDR_BITS              ($bits(addr_t)      ),
                .addr_t                 (addr_t             ),
                .UNIT_SIZE              (M_DATA_SIZE        ),
                .LEN_BITS               ($bits(len_t)       ),
                .len_t                  (len_t              ),
                .LEN_OFFSET             (1'b1               ),
                .ALIGN                  (AXI4_ALIGN         ),
                .S_REG                  (0                  )
            )
        u_address_align_split
            (
                .reset                  (m_reset            ),
                .clk                    (m_axi4.aclk        ),
                .cke                    (1'b1               ),
                .s_first                (1'b0               ),
                .s_last                 (capsize_user.last  ),
                .s_addr                 (capsize_user.addr  ),
                .s_len                  (capsize_len        ),
                .s_user                 (1'b0               ),
                .s_valid                (capsize_valid      ),
                .s_ready                (capsize_ready      ),
                .m_first                (                   ),
                .m_last                 (align_last         ),
                .m_addr                 (align_addr         ),
                .m_len                  (align_len          ),
                .m_user                 (                   ),
                .m_valid                (align_valid        ),
                .m_ready                (align_ready        )
            );


    // AW 発行用, W の長さ管理用, B の完了管理用に 3 分岐
    typedef struct packed {
        addr_t      addr;
        len_t       len;
        logic       last;
    } cmd1_t;

    cmd1_t  [2:0]   cmd1_data;
    logic   [2:0]   cmd1_valid;
    logic   [2:0]   cmd1_ready;

    jelly3_stream_broadcast
            #(
                .NUM            (3                  ),
                .data_t         (cmd1_t             ),
                .S_REG          (0                  ),
                .M_REG          (1                  )
            )
        u_stream_broadcast_cmd1
            (
                .reset          (m_reset            ),
                .clk            (m_axi4.aclk        ),
                .cke            (1'b1               ),
                .s_data         ('{align_addr, align_len, align_last}),
                .s_valid        (align_valid        ),
                .s_ready        (align_ready        ),
                .m_data         (cmd1_data          ),
                .m_valid        (cmd1_valid         ),
                .m_ready        (cmd1_ready         )
            );

    // AW
    assign m_axi4.awid     = m_axi4.ID_BITS'(AXI4_AWID);
    assign m_axi4.awaddr   = cmd1_data[0].addr;
    assign m_axi4.awlen    = cmd1_data[0].len;
    assign m_axi4.awsize   = m_axi4.SIZE_BITS'(M_DATA_SIZE);
    assign m_axi4.awburst  = m_axi4.BURST_BITS'(2'b01);
    assign m_axi4.awlock   = m_axi4.LOCK_BITS'(AXI4_AWLOCK);
    assign m_axi4.awcache  = m_axi4.CACHE_BITS'(AXI4_AWCACHE);
    assign m_axi4.awprot   = m_axi4.PROT_BITS'(AXI4_AWPROT);
    assign m_axi4.awqos    = m_axi4.QOS_BITS'(AXI4_AWQOS);
    assign m_axi4.awregion = m_axi4.REGION_BITS'(AXI4_AWREGION);
    assign m_axi4.awuser   = '0;
    assign m_axi4.awvalid  = cmd1_valid[0];
    assign cmd1_ready[0]   = m_axi4.awready;


    // ---------------------------------
    //  W : m_aclk
    // ---------------------------------

    // バースト長分だけデータを通す (wlast を付与)
    m_w_t       gate_m_data;

    jelly3_stream_gate
            #(
                .N                  (1                  ),
                .BYPASS             (0                  ),
                .DETECTOR_ENABLE    (0                  ),
                .DATA_BITS          ($bits(m_w_t)       ),
                .data_t             (m_w_t              ),
                .LEN_BITS           ($bits(len_t)       ),
                .len_t              (len_t              ),
                .LEN_OFFSET         (1'b1               ),
                .USER_BITS          (1                  ),
                .S_REG              (1                  ),
                .M_REG              (1                  ),
                .ASYNC              (0                  )
            )
        u_stream_gate_m
            (
                .reset              (m_reset            ),
                .clk                (m_axi4.aclk        ),
                .cke                (1'b1               ),

                .skip               (1'b0               ),
                .detect_first       (1'b0               ),
                .detect_last        (1'b0               ),
                .padding_en         (1'b0               ),
                .padding_data       ('0                 ),

                .s_first            (1'b0               ),
                .s_last             (1'b0               ),
                .s_data             (wfifo_data         ),
                .s_valid            (wfifo_valid        ),
                .s_ready            (wfifo_ready        ),

                .m_first            (                   ),
                .m_last             (m_axi4.wlast       ),
                .m_data             (gate_m_data        ),
                .m_user             (                   ),
                .m_valid            (m_axi4.wvalid      ),
                .m_ready            (m_axi4.wready      ),

                .s_permit_reset     (m_reset            ),
                .s_permit_clk       (m_axi4.aclk        ),
                .s_permit_cke       (1'b1               ),
                .s_permit_first     (1'b1               ),
                .s_permit_last      (1'b1               ),
                .s_permit_len       (cmd1_data[1].len   ),
                .s_permit_user      (1'b0               ),
                .s_permit_valid     (cmd1_valid[1]      ),
                .s_permit_ready     (cmd1_ready[1]      )
            );

    assign m_axi4.wdata = gate_m_data.data;
    assign m_axi4.wstrb = gate_m_data.strb;
    assign m_axi4.wuser = '0;


    // ---------------------------------
    //  B : m_aclk -> s_bclk
    // ---------------------------------

    // B 応答にコマンド末尾フラグを付与
    logic       ack_last;
    logic       ack_valid;
    logic       ack_ready;

    jelly3_stream_add_syncflag
            #(
                .FIRST_BITS         (1                  ),
                .LAST_BITS          (1                  ),
                .USER_BITS          (m_axi4.RESP_BITS   ),
                .HAS_FIRST          (0                  ),
                .HAS_LAST           (1                  ),
                .S_REG              (0                  ),
                .M_REG              (0                  ),
                .ASYNC              (0                  ),
                .FIFO_PTR_BITS      (MBFIFO_PTR_BITS    ),
                .FIFO_RAM_TYPE      (MBFIFO_RAM_TYPE    ),
                .FIFO_DOUT_REG      (MBFIFO_DOUT_REG    ),
                .DEVICE             (DEVICE             ),
                .SIMULATION         (SIMULATION         ),
                .DEBUG              (DEBUG              )
            )
        u_stream_add_syncflag
            (
                .reset              (m_reset            ),
                .clk                (m_axi4.aclk        ),
                .cke                (1'b1               ),

                .s_first            (1'b1               ),
                .s_last             (1'b1               ),
                .s_user             (m_axi4.bresp       ),
                .s_valid            (m_axi4.bvalid      ),
                .s_ready            (m_axi4.bready      ),

                .m_first            (                   ),
                .m_last             (                   ),
                .m_added_first      (                   ),
                .m_added_last       (ack_last           ),
                .m_user             (                   ),
                .m_valid            (ack_valid          ),
                .m_ready            (ack_ready          ),

                .s_add_reset        (m_reset            ),
                .s_add_clk          (m_axi4.aclk        ),
                .s_add_cke          (1'b1               ),
                .s_add_first        (1'b0               ),
                .s_add_last         (cmd1_data[2].last  ),
                .s_add_valid        (cmd1_valid[2]      ),
                .s_add_ready        (cmd1_ready[2]      )
            );

    // コマンド完了のみ s_b へ
    logic       bfifo_valid;
    logic       bfifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (BASYNC             ),
                .PTR_BITS       (BFIFO_PTR_BITS     ),
                .DATA_BITS      (1                  ),
                .RAM_TYPE       (BFIFO_RAM_TYPE     ),
                .DOUT_REG       (BFIFO_DOUT_REG     ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_b
            (
                .s_reset        (m_reset            ),
                .s_clk          (m_axi4.aclk        ),
                .s_cke          (1'b1               ),
                .s_data         (1'b0               ),
                .s_valid        (bfifo_valid        ),
                .s_ready        (bfifo_ready        ),
                .s_free_size    (                   ),
                .m_reset        (~s_bresetn         ),
                .m_clk          (s_bclk             ),
                .m_cke          (1'b1               ),
                .m_data         (                   ),
                .m_valid        (s_bvalid           ),
                .m_ready        (s_bready           ),
                .m_data_size    (                   )
            );

    assign bfifo_valid = ack_valid && ack_last;
    assign ack_ready   = bfifo_ready || !ack_last;

endmodule


`default_nettype wire


// end of file
