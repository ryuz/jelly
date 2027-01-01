// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// AXI4 データ読み出しコア
//
//  s_ar でアドレスと長さ(S側データ幅単位)を受け取り, m_axi4 から読み出した
//  データを s_r に出力する. 読み出し完了(コマンド単位)を s_c で通知する.
//
//   - S 側データ幅(S_RDATA_BITS)はバイト単位で任意. M 側は m_axi4 の幅(2のべき乗)
//   - データ幅変換は R FIFO の後ろで行う
//   - R FIFO の空き容量の範囲でのみ AR を発行する
//     (2^RFIFO_PTR_BITS は最大バースト長 s_arlen_max+1 以上にすること)
//   - バーストは s_arlen_max+1 ビート以下に分割し, さらに 2^AXI4_ALIGN 境界で分割する
//     (境界は何度跨いでもよい)
//   - s_c は M 側でコマンド分のデータを受け取り終えた時点で通知する
module jelly3_axi4_read
        #(
            parameter   bit     ARASYNC          = 1                ,
            parameter   bit     RASYNC           = 1                ,
            parameter   bit     CASYNC           = 1                ,

            parameter   int     BYTE_BITS        = 8                ,
            parameter   type    byte_t           = logic [BYTE_BITS-1:0],
            parameter   bit     BYPASS_GATE      = 0                ,   // s_r の長さ整形を省略 (上位で整形する場合)
            parameter   bit     BYPASS_ALIGN     = 0                ,
            parameter   bit     ALLOW_UNALIGNED  = 0                ,

            parameter   bit     HAS_RFIRST       = 0                ,
            parameter   bit     HAS_RLAST        = 0                ,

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
            parameter   int     S_ARLEN_BITS     = 12               ,
            parameter   type    s_arlen_t        = logic [S_ARLEN_BITS-1:0],
            parameter   bit     S_ARLEN_OFFSET   = 1'b1             ,

            parameter   int     CAPACITY_BITS    = S_ARLEN_BITS     ,   // 内部キューイング用 (M 側ビート数)
            parameter   type    capacity_t       = logic [CAPACITY_BITS-1:0],

            parameter   bit     CONVERT_S_REG    = 0                ,

            parameter   int     RFIFO_PTR_BITS   = 9                ,
            parameter           RFIFO_RAM_TYPE   = "block"          ,
            parameter   bit     RFIFO_DOUT_REG   = 1                ,

            parameter   int     ARFIFO_PTR_BITS  = 4                ,   // ARASYNC=0 で 0 を指定すると FIFO を省略
            parameter           ARFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     ARFIFO_DOUT_REG  = 0                ,

            parameter   int     SRFIFO_PTR_BITS  = 4                ,
            parameter           SRFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     SRFIFO_DOUT_REG  = 0                ,

            parameter   int     MRFIFO_PTR_BITS  = 4                ,
            parameter           MRFIFO_RAM_TYPE  = "distributed"    ,
            parameter   bit     MRFIFO_DOUT_REG  = 0                ,

            parameter           DEVICE           = "RTL"            ,
            parameter           SIMULATION       = "false"          ,
            parameter           DEBUG            = "false"
        )
        (
            input   var logic                       endian      ,

            input   var logic                       s_arresetn  ,
            input   var logic                       s_arclk     ,
            input   var addr_t                      s_araddr    ,
            input   var s_arlen_t                   s_arlen     ,
            input   var len_t                       s_arlen_max ,
            input   var logic                       s_arvalid   ,
            output  var logic                       s_arready   ,

            input   var logic                       s_rresetn   ,
            input   var logic                       s_rclk      ,
            output  var s_rdata_t                   s_rdata     ,
            output  var logic                       s_rfirst    ,
            output  var logic                       s_rlast     ,
            output  var logic                       s_rvalid    ,
            input   var logic                       s_rready    ,

            input   var logic                       s_cresetn   ,
            input   var logic                       s_cclk      ,
            output  var logic                       s_cvalid    ,
            input   var logic                       s_cready    ,

            jelly3_axi4_if.mr                       m_axi4
        );


    // ---------------------------------
    //  local parameter
    // ---------------------------------

    localparam  int     M_NUM        = m_axi4.STRB_BITS;
    localparam  int     M_DATA_SIZE  = $clog2(M_NUM);
    localparam  int     S_NUM        = $bits(s_rdata_t) / $bits(byte_t);
    localparam  int     ALIGN_BITS   = M_DATA_SIZE > 0 ? M_DATA_SIZE : 1;

    // S 側が 2 のべき乗バイトでなければアライメント補正が必要
    localparam  bit     UNALIGNED    = ((S_NUM & (S_NUM - 1)) != 0) || ALLOW_UNALIGNED;

    // s_r 側ゲート (長さ整形と first/last 付与)
    localparam  bit     S_GATE_BYPASS = BYPASS_GATE || (!UNALIGNED && !HAS_RFIRST && !HAS_RLAST);

    localparam  type    align_t      = logic    [ALIGN_BITS-1:0];
    localparam  type    m_data_t     = byte_t   [M_NUM-1:0];
    localparam  type    s_data_t     = byte_t   [S_NUM-1:0];

    initial begin
        if ( m_axi4.ADDR_BITS != $bits(addr_t) ) $error("ERROR: m_axi4.ADDR_BITS != ADDR_BITS");
        if ( m_axi4.LEN_BITS  != $bits(len_t) ) $error("ERROR: m_axi4.LEN_BITS != LEN_BITS");
        if ( m_axi4.BYTE_BITS != $bits(byte_t) ) $error("ERROR: m_axi4.BYTE_BITS != BYTE_BITS");
        if ( $bits(s_rdata_t) != S_NUM * $bits(byte_t) ) $error("ERROR: S_RDATA_BITS is not a multiple of BYTE_BITS");
        if ( $bits(capacity_t) <= RFIFO_PTR_BITS ) $error("ERROR: CAPACITY_BITS <= RFIFO_PTR_BITS");
    end

    logic   m_reset;
    assign m_reset = ~m_axi4.aresetn;

    addr_t  addr_mask;
    assign addr_mask = UNALIGNED ? '0 : addr_t'((1 << M_DATA_SIZE) - 1);


    // ---------------------------------
    //  AR : s_arclk -> m_aclk
    // ---------------------------------

    typedef struct packed {
        addr_t      addr;
        s_arlen_t   len;
        len_t       len_max;
    } ar_t;

    ar_t        arfifo_data;
    logic       arfifo_valid;
    logic       arfifo_ready;

    if ( !ARASYNC && ARFIFO_PTR_BITS == 0 ) begin : blk_ar_bypass
        // 同期かつ FIFO 不要の場合は素通し
        assign arfifo_data  = '{s_araddr & ~addr_mask, s_arlen, s_arlen_max};
        assign arfifo_valid = s_arvalid;
        assign s_arready    = arfifo_ready;
    end
    else begin : blk_ar_fifo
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
                    .s_data         ('{s_araddr & ~addr_mask, s_arlen, s_arlen_max}),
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
    end


    // S 側の長さを M 側のビート数に変換
    typedef struct packed {
        len_t       len_max;
        s_arlen_t   s_len;
    } adrcnv_user_t;

    addr_t          adrcnv_addr;
    align_t         adrcnv_align;
    capacity_t      adrcnv_len;
    adrcnv_user_t   adrcnv_user;
    logic           adrcnv_valid;
    logic           adrcnv_ready;

    jelly3_address_width_convert
            #(
                .ALLOW_UNALIGNED    (UNALIGNED          ),
                .ADDR_BITS          ($bits(addr_t)      ),
                .addr_t             (addr_t             ),
                .USER_BITS          ($bits(adrcnv_user_t)),
                .user_t             (adrcnv_user_t      ),
                .S_UNIT             (S_NUM              ),
                .M_UNIT_SIZE        (M_DATA_SIZE        ),
                .S_LEN_BITS         ($bits(s_arlen_t)   ),
                .s_len_t            (s_arlen_t          ),
                .S_LEN_OFFSET       (S_ARLEN_OFFSET     ),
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
                .s_addr             (arfifo_data.addr   ),
                .s_len              (arfifo_data.len    ),
                .s_user             ('{arfifo_data.len_max, arfifo_data.len}),
                .s_valid            (arfifo_valid       ),
                .s_ready            (arfifo_ready       ),
                .m_addr             (adrcnv_addr        ),
                .m_align            (adrcnv_align       ),
                .m_len              (adrcnv_len         ),
                .m_user             (adrcnv_user        ),
                .m_valid            (adrcnv_valid       ),
                .m_ready            (adrcnv_ready       )
            );


    // AR 発行用, M 側データ長管理用, S 側データ長管理用に 3 分岐
    typedef struct packed {
        addr_t      addr;
        capacity_t  len;
        len_t       len_max;
        s_arlen_t   s_len;
        align_t     align;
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
                .s_data         ('{adrcnv_addr, adrcnv_len, adrcnv_user.len_max, adrcnv_user.s_len, adrcnv_align}),
                .s_valid        (adrcnv_valid       ),
                .s_ready        (adrcnv_ready       ),
                .m_data         (cmd_data           ),
                .m_valid        (cmd_valid          ),
                .m_ready        (cmd_ready          )
            );


    // ---------------------------------
    //  AR command : m_aclk
    // ---------------------------------

    // 最大バースト長で分割
    addr_t      adrgen_addr;
    len_t       adrgen_len;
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
                .s_addr                 (cmd_data[0].addr   ),
                .s_size                 (cmd_data[0].len    ),
                .s_max_len              (cmd_data[0].len_max),
                .s_valid                (cmd_valid[0]       ),
                .s_ready                (cmd_ready[0]       ),
                .m_addr                 (adrgen_addr        ),
                .m_len                  (adrgen_len         ),
                .m_last                 (                   ),
                .m_valid                (adrgen_valid       ),
                .m_ready                (adrgen_ready       )
            );


    // R FIFO の読み出し量を m_aclk 側へ (AR 発行の容量管理用)
    logic       rfifo_rd;
    capacity_t  rd_size;
    logic       rd_valid;

    jelly3_capacity_async
            #(
                .ASYNC                  (RASYNC             ),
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
                .s_reset                (~s_rresetn         ),
                .s_clk                  (s_rclk             ),
                .s_cke                  (1'b1               ),
                .s_request_size         (1'b0               ),
                .s_request_valid        (rfifo_rd           ),
                .s_queued_request       (                   ),

                .m_reset                (m_reset            ),
                .m_clk                  (m_axi4.aclk        ),
                .m_cke                  (1'b1               ),
                .m_issue_size           (rd_size            ),
                .m_issue_valid          (rd_valid           ),
                .m_issue_ready          (1'b1               ),
                .m_queued_request       (                   )
            );


    // R FIFO の空きがある分だけ発行
    addr_t      capsize_addr;
    len_t       capsize_len;
    logic       capsize_valid;
    logic       capsize_ready;

    jelly3_capacity_size
            #(
                .CAPACITY_BITS          ($bits(capacity_t)  ),
                .capacity_t             (capacity_t         ),
                .USER_BITS              ($bits(addr_t)      ),
                .user_t                 (addr_t             ),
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
                .initial_capacity       (capacity_t'(1 << RFIFO_PTR_BITS)),
                .current_capacity       (                   ),
                .s_charge_size          (rd_size            ),
                .s_charge_valid         (rd_valid           ),
                .s_cmd_user             (adrgen_addr        ),
                .s_cmd_size             (adrgen_len         ),
                .s_cmd_valid            (adrgen_valid       ),
                .s_cmd_ready            (adrgen_ready       ),
                .m_cmd_user             (capsize_addr       ),
                .m_cmd_size             (capsize_len        ),
                .m_cmd_valid            (capsize_valid      ),
                .m_cmd_ready            (capsize_ready      )
            );


    // 境界(2^AXI4_ALIGN)で分割
    addr_t      align_addr;
    len_t       align_len;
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
                .s_last                 (1'b0               ),
                .s_addr                 (capsize_addr       ),
                .s_len                  (capsize_len        ),
                .s_user                 (1'b0               ),
                .s_valid                (capsize_valid      ),
                .s_ready                (capsize_ready      ),
                .m_first                (                   ),
                .m_last                 (                   ),
                .m_addr                 (align_addr         ),
                .m_len                  (align_len          ),
                .m_user                 (                   ),
                .m_valid                (align_valid        ),
                .m_ready                (align_ready        )
            );

    // AR
    assign m_axi4.arid     = m_axi4.ID_BITS'(AXI4_ARID);
    assign m_axi4.araddr   = align_addr;
    assign m_axi4.arlen    = align_len;
    assign m_axi4.arsize   = m_axi4.SIZE_BITS'(M_DATA_SIZE);
    assign m_axi4.arburst  = m_axi4.BURST_BITS'(2'b01);
    assign m_axi4.arlock   = m_axi4.LOCK_BITS'(AXI4_ARLOCK);
    assign m_axi4.arcache  = m_axi4.CACHE_BITS'(AXI4_ARCACHE);
    assign m_axi4.arprot   = m_axi4.PROT_BITS'(AXI4_ARPROT);
    assign m_axi4.arqos    = m_axi4.QOS_BITS'(AXI4_ARQOS);
    assign m_axi4.arregion = m_axi4.REGION_BITS'(AXI4_ARREGION);
    assign m_axi4.aruser   = '0;
    assign m_axi4.arvalid  = align_valid;
    assign align_ready     = m_axi4.arready;


    // ---------------------------------
    //  R : m_aclk
    // ---------------------------------

    // コマンド単位で last を付け直し, アライメントを付与
    // (バースト分割されるので m_axi4.rlast は使えない)
    logic       gate_m_last;
    m_data_t    gate_m_data;
    align_t     gate_m_align;
    logic       gate_m_valid;
    logic       gate_m_ready;

    jelly3_stream_gate
            #(
                .N                  (1                  ),
                .BYPASS             (0                  ),
                .DETECTOR_ENABLE    (0                  ),
                .DATA_BITS          ($bits(m_data_t)    ),
                .data_t             (m_data_t           ),
                .LEN_BITS           ($bits(capacity_t)  ),
                .len_t              (capacity_t         ),
                .LEN_OFFSET         (1'b1               ),
                .USER_BITS          (ALIGN_BITS         ),
                .user_t             (align_t            ),
                .S_REG              (1                  ),
                .M_REG              (1                  ),
                .ASYNC              (0                  ),
                .FIFO_PTR_BITS      (MRFIFO_PTR_BITS    ),
                .FIFO_DOUT_REG      (MRFIFO_DOUT_REG    ),
                .FIFO_RAM_TYPE      (MRFIFO_RAM_TYPE    )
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
                .s_data             (m_axi4.rdata       ),
                .s_valid            (m_axi4.rvalid      ),
                .s_ready            (m_axi4.rready      ),

                .m_first            (                   ),
                .m_last             (gate_m_last        ),
                .m_data             (gate_m_data        ),
                .m_user             (gate_m_align       ),
                .m_valid            (gate_m_valid       ),
                .m_ready            (gate_m_ready       ),

                .s_permit_reset     (m_reset            ),
                .s_permit_clk       (m_axi4.aclk        ),
                .s_permit_cke       (1'b1               ),
                .s_permit_first     (1'b1               ),
                .s_permit_last      (1'b1               ),
                .s_permit_len       (cmd_data[1].len    ),
                .s_permit_user      (cmd_data[1].align  ),
                .s_permit_valid     (cmd_valid[1]       ),
                .s_permit_ready     (cmd_ready[1]       )
            );


    // 読み出し完了 (コマンド単位) を s_cclk へ
    jelly3_signal_transfer
            #(
                .ASYNC              (CASYNC             ),
                .CAPACITY_BITS      ($bits(capacity_t)  ),
                .capacity_t         (capacity_t         )
            )
        u_signal_transfer_c
            (
                .s_reset            (m_reset            ),
                .s_clk              (m_axi4.aclk        ),
                .s_cke              (1'b1               ),
                .s_valid            (gate_m_valid & gate_m_ready & gate_m_last),

                .m_reset            (~s_cresetn         ),
                .m_clk              (s_cclk             ),
                .m_cke              (1'b1               ),
                .m_valid            (s_cvalid           ),
                .m_ready            (s_cready           )
            );


    // R FIFO : m_aclk -> s_rclk
    typedef struct packed {
        logic       last;
        align_t     align;
        m_data_t    data;
    } rfifo_t;

    rfifo_t     rfifo_data;
    logic       rfifo_valid;
    logic       rfifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (RASYNC             ),
                .PTR_BITS       (RFIFO_PTR_BITS     ),
                .data_t         (rfifo_t            ),
                .RAM_TYPE       (RFIFO_RAM_TYPE     ),
                .DOUT_REG       (RFIFO_DOUT_REG     ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_r
            (
                .s_reset        (m_reset            ),
                .s_clk          (m_axi4.aclk        ),
                .s_cke          (1'b1               ),
                .s_data         ('{gate_m_last, gate_m_align, gate_m_data}),
                .s_valid        (gate_m_valid       ),
                .s_ready        (gate_m_ready       ),
                .s_free_size    (                   ),
                .m_reset        (~s_rresetn         ),
                .m_clk          (s_rclk             ),
                .m_cke          (1'b1               ),
                .m_data         (rfifo_data         ),
                .m_valid        (rfifo_valid        ),
                .m_ready        (rfifo_ready        ),
                .m_data_size    (                   )
            );

    assign rfifo_rd = rfifo_valid & rfifo_ready;


    // ---------------------------------
    //  R : s_rclk
    // ---------------------------------

    // S 側の幅に変換 (非アライン時は先頭のアライメント分を捨てる)
    logic       conv_first;
    logic       conv_last;
    s_data_t    conv_data;
    logic       conv_valid;
    logic       conv_ready;

    jelly3_stream_width_convert
            #(
                .UNIT_BITS          ($bits(byte_t)      ),
                .unit_t             (byte_t             ),
                .S_NUM              (M_NUM              ),
                .M_NUM              (S_NUM              ),
                .USE_FIRST          (0                  ),
                .USE_LAST           (UNALIGNED          ),
                .USE_STRB           (0                  ),
                .USE_KEEP           (0                  ),
                .AUTO_FIRST         (UNALIGNED          ),
                .USE_ALIGN_S        (UNALIGNED          ),
                .USE_ALIGN_M        (0                  ),
                .FIRST_OVERWRITE    (0                  ),
                .FIRST_FORCE_LAST   (0                  ),
                .ALIGN_S_BITS       (ALIGN_BITS         ),
                .align_s_t          (align_t            ),
                .S_REG              (CONVERT_S_REG      ),
                .M_REG              (1                  )
            )
        u_stream_width_convert
            (
                .reset              (~s_rresetn         ),
                .clk                (s_rclk             ),
                .cke                (1'b1               ),
                .endian             (endian             ),
                .padding            ('0                 ),
                .s_align_s          (rfifo_data.align   ),
                .s_align_m          ('0                 ),
                .s_first            (1'b0               ),
                .s_last             (rfifo_data.last    ),
                .s_data             (rfifo_data.data    ),
                .s_strb             ('1                 ),
                .s_keep             ('1                 ),
                .s_user_f           ('0                 ),
                .s_user_l           ('0                 ),
                .s_valid            (rfifo_valid        ),
                .s_ready            (rfifo_ready        ),
                .m_first            (conv_first         ),
                .m_last             (conv_last          ),
                .m_data             (conv_data          ),
                .m_strb             (                   ),
                .m_keep             (                   ),
                .m_user_f           (                   ),
                .m_user_l           (                   ),
                .m_valid            (conv_valid         ),
                .m_ready            (conv_ready         )
            );


    // 長さ分だけデータを通す (アライメント補正の余分をカットし first/last を付与)
    logic       gate_s_first;
    logic       gate_s_last;

    jelly3_stream_gate
            #(
                .N                  (1                  ),
                .BYPASS             (S_GATE_BYPASS      ),
                .DETECTOR_ENABLE    (UNALIGNED          ),
                .DATA_BITS          ($bits(s_data_t)    ),
                .data_t             (s_data_t           ),
                .LEN_BITS           ($bits(s_arlen_t)   ),
                .len_t              (s_arlen_t          ),
                .LEN_OFFSET         (S_ARLEN_OFFSET     ),
                .USER_BITS          (1                  ),
                .S_REG              (0                  ),
                .M_REG              (1                  ),
                .ASYNC              (RASYNC             ),
                .FIFO_PTR_BITS      (SRFIFO_PTR_BITS    ),
                .FIFO_DOUT_REG      (SRFIFO_DOUT_REG    ),
                .FIFO_RAM_TYPE      (SRFIFO_RAM_TYPE    )
            )
        u_stream_gate_s
            (
                .reset              (~s_rresetn         ),
                .clk                (s_rclk             ),
                .cke                (1'b1               ),

                .skip               (1'b0               ),
                .detect_first       (1'b0               ),
                .detect_last        (UNALIGNED          ),
                .padding_en         (1'b0               ),
                .padding_data       ('0                 ),

                .s_first            (UNALIGNED ? conv_first : 1'b0),
                .s_last             (UNALIGNED ? conv_last  : 1'b0),
                .s_data             (conv_data          ),
                .s_valid            (conv_valid         ),
                .s_ready            (conv_ready         ),

                .m_first            (gate_s_first       ),
                .m_last             (gate_s_last        ),
                .m_data             (s_rdata            ),
                .m_user             (                   ),
                .m_valid            (s_rvalid           ),
                .m_ready            (s_rready           ),

                .s_permit_reset     (m_reset            ),
                .s_permit_clk       (m_axi4.aclk        ),
                .s_permit_cke       (1'b1               ),
                .s_permit_first     (1'b1               ),
                .s_permit_last      (1'b1               ),
                .s_permit_len       (cmd_data[2].s_len  ),
                .s_permit_user      (1'b0               ),
                .s_permit_valid     (cmd_valid[2]       ),
                .s_permit_ready     (cmd_ready[2]       )
            );

    assign s_rfirst = HAS_RFIRST ? gate_s_first : 1'b0;
    assign s_rlast  = HAS_RLAST  ? gate_s_last  : 1'b0;

endmodule


`default_nettype wire


// end of file
