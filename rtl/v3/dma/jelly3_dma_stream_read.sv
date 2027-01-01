// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns/1ps
`default_nettype none


// N 次元 DMA 読み出し (レジスタマップは jelly2_dma_stream_read 互換)
module jelly3_dma_stream_read
        #(
            // 基本設定
            parameter   int                             N                    = 2,
            parameter   int                             ARADDR_BITS          = 49,
            parameter   type                            araddr_t             = logic [ARADDR_BITS-1:0],

            parameter   int                             AXI4S_BYTE_BITS      = 8,
            parameter   type                            axi4s_byte_t         = logic [AXI4S_BYTE_BITS-1:0],
            parameter   int                             AXI4S_DATA_BITS      = 32,
            parameter   type                            axi4s_data_t         = logic [AXI4S_DATA_BITS-1:0],

            // control port(AXI4-Lite)
            parameter   bit                             AXI4L_ASYNC          = 1,
            parameter   int                             REGADR_BITS          = 8,
            parameter   type                            regadr_t             = logic [REGADR_BITS-1:0],

            // read port(AXI4-Stream)
            parameter   bit                             AXI4S_ASYNC          = 1,
            parameter   bit                             AXI4S_VIDEO          = 0,   // tuser[0] に次元1の first (frame start) を出力
            parameter   bit                             AXI4S_USE_LAST       = 1,   // tlast に次元0の last を出力

            // AXI4
            parameter   int                             AXI4_ARID            = 0,
            parameter   bit     [0:0]                   AXI4_ARLOCK          = 1'b0,
            parameter   bit     [3:0]                   AXI4_ARCACHE         = 4'b0001,
            parameter   bit     [2:0]                   AXI4_ARPROT          = 3'b000,
            parameter   int                             AXI4_ARQOS           = 0,
            parameter   bit     [3:0]                   AXI4_ARREGION        = 4'b0000,
            parameter   int                             AXI4_ALIGN           = 12,  // 2^12 = 4k が境界

            // レジスタ構成など
            parameter   int                             INDEX_BITS           = 1,
            parameter   type                            index_t              = logic [INDEX_BITS-1:0],
            parameter   bit                             ARLEN_OFFSET         = 1'b1,
            parameter   int                             ARLEN0_BITS          = 32,
            parameter   type                            arlen0_t             = logic [ARLEN0_BITS-1:0],
            parameter   int                             ARLEN1_BITS          = 32,
            parameter   type                            arlen1_t             = logic [ARLEN1_BITS-1:0],
            parameter   int                             ARLEN2_BITS          = 32,
            parameter   type                            arlen2_t             = logic [ARLEN2_BITS-1:0],
            parameter   int                             ARLEN3_BITS          = 32,
            parameter   type                            arlen3_t             = logic [ARLEN3_BITS-1:0],
            parameter   int                             ARLEN4_BITS          = 32,
            parameter   type                            arlen4_t             = logic [ARLEN4_BITS-1:0],
            parameter   int                             ARLEN5_BITS          = 32,
            parameter   type                            arlen5_t             = logic [ARLEN5_BITS-1:0],
            parameter   int                             ARLEN6_BITS          = 32,
            parameter   type                            arlen6_t             = logic [ARLEN6_BITS-1:0],
            parameter   int                             ARLEN7_BITS          = 32,
            parameter   type                            arlen7_t             = logic [ARLEN7_BITS-1:0],
            parameter   int                             ARLEN8_BITS          = 32,
            parameter   type                            arlen8_t             = logic [ARLEN8_BITS-1:0],
            parameter   int                             ARLEN9_BITS          = 32,
            parameter   type                            arlen9_t             = logic [ARLEN9_BITS-1:0],
            parameter   int                             ARSTEP1_BITS         = ARADDR_BITS,
            parameter   type                            arstep1_t            = logic [ARSTEP1_BITS-1:0],
            parameter   int                             ARSTEP2_BITS         = ARADDR_BITS,
            parameter   type                            arstep2_t            = logic [ARSTEP2_BITS-1:0],
            parameter   int                             ARSTEP3_BITS         = ARADDR_BITS,
            parameter   type                            arstep3_t            = logic [ARSTEP3_BITS-1:0],
            parameter   int                             ARSTEP4_BITS         = ARADDR_BITS,
            parameter   type                            arstep4_t            = logic [ARSTEP4_BITS-1:0],
            parameter   int                             ARSTEP5_BITS         = ARADDR_BITS,
            parameter   type                            arstep5_t            = logic [ARSTEP5_BITS-1:0],
            parameter   int                             ARSTEP6_BITS         = ARADDR_BITS,
            parameter   type                            arstep6_t            = logic [ARSTEP6_BITS-1:0],
            parameter   int                             ARSTEP7_BITS         = ARADDR_BITS,
            parameter   type                            arstep7_t            = logic [ARSTEP7_BITS-1:0],
            parameter   int                             ARSTEP8_BITS         = ARADDR_BITS,
            parameter   type                            arstep8_t            = logic [ARSTEP8_BITS-1:0],
            parameter   int                             ARSTEP9_BITS         = ARADDR_BITS,
            parameter   type                            arstep9_t            = logic [ARSTEP9_BITS-1:0],

            // レジスタ初期値
            parameter   bit     [3:0]                   INIT_CTL_CONTROL     = 4'b0000,
            parameter   bit     [0:0]                   INIT_IRQ_ENABLE      = 1'b0,
            parameter   araddr_t                        INIT_PARAM_ARADDR    = 0,
            parameter   araddr_t                        INIT_PARAM_AROFFSET  = 0,
            parameter   int                             INIT_PARAM_ARLEN_MAX = 0,
            parameter   arlen0_t                        INIT_PARAM_ARLEN0    = 0,
            parameter   arlen1_t                        INIT_PARAM_ARLEN1    = 0,
            parameter   arstep1_t                       INIT_PARAM_ARSTEP1   = 0,
            parameter   arlen2_t                        INIT_PARAM_ARLEN2    = 0,
            parameter   arstep2_t                       INIT_PARAM_ARSTEP2   = 0,
            parameter   arlen3_t                        INIT_PARAM_ARLEN3    = 0,
            parameter   arstep3_t                       INIT_PARAM_ARSTEP3   = 0,
            parameter   arlen4_t                        INIT_PARAM_ARLEN4    = 0,
            parameter   arstep4_t                       INIT_PARAM_ARSTEP4   = 0,
            parameter   arlen5_t                        INIT_PARAM_ARLEN5    = 0,
            parameter   arstep5_t                       INIT_PARAM_ARSTEP5   = 0,
            parameter   arlen6_t                        INIT_PARAM_ARLEN6    = 0,
            parameter   arstep6_t                       INIT_PARAM_ARSTEP6   = 0,
            parameter   arlen7_t                        INIT_PARAM_ARLEN7    = 0,
            parameter   arstep7_t                       INIT_PARAM_ARSTEP7   = 0,
            parameter   arlen8_t                        INIT_PARAM_ARLEN8    = 0,
            parameter   arstep8_t                       INIT_PARAM_ARSTEP8   = 0,
            parameter   arlen9_t                        INIT_PARAM_ARLEN9    = 0,
            parameter   arstep9_t                       INIT_PARAM_ARSTEP9   = 0,

            // 構成情報
            parameter                                   CORE_ID              = 32'h527a_0120,
            parameter                                   CORE_VERSION         = 32'h0000_0000,
            parameter   bit                             BYPASS_GATE          = 0,
            parameter   bit                             BYPASS_ALIGN         = 0,
            parameter   bit                             ALLOW_UNALIGNED      = 1,
            parameter   int                             CAPACITY_BITS        = 32,
            parameter   type                            capacity_t           = logic [CAPACITY_BITS-1:0],
            parameter   int                             RFIFO_PTR_BITS       = 9,
            parameter                                   RFIFO_RAM_TYPE       = "block",
            parameter   bit                             RFIFO_LOW_DEALY      = 0,
            parameter   bit                             RFIFO_DOUT_REG       = 1,
            parameter   bit                             RFIFO_S_REG          = 0,
            parameter   bit                             RFIFO_M_REG          = 1,
            parameter   int                             ARFIFO_PTR_BITS      = 4,
            parameter                                   ARFIFO_RAM_TYPE      = "distributed",
            parameter   bit                             ARFIFO_LOW_DEALY     = 1,
            parameter   bit                             ARFIFO_DOUT_REG      = 0,
            parameter   bit                             ARFIFO_S_REG         = 0,
            parameter   bit                             ARFIFO_M_REG         = 0,
            parameter   int                             SRFIFO_PTR_BITS      = 4,
            parameter                                   SRFIFO_RAM_TYPE      = "distributed",
            parameter   bit                             SRFIFO_LOW_DEALY     = 0,
            parameter   bit                             SRFIFO_DOUT_REG      = 0,
            parameter   bit                             SRFIFO_S_REG         = 0,
            parameter   bit                             SRFIFO_M_REG         = 0,
            parameter   int                             MRFIFO_PTR_BITS      = 4,
            parameter                                   MRFIFO_RAM_TYPE      = "distributed",
            parameter   bit                             MRFIFO_LOW_DEALY     = 1,
            parameter   bit                             MRFIFO_DOUT_REG      = 0,
            parameter   bit                             MRFIFO_S_REG         = 0,
            parameter   bit                             MRFIFO_M_REG         = 0,
            parameter   int                             RACKFIFO_PTR_BITS    = 4,
            parameter   bit                             RACKFIFO_DOUT_REG    = 0,
            parameter                                   RACKFIFO_RAM_TYPE    = "distributed",
            parameter   bit                             RACKFIFO_LOW_DEALY   = 1,
            parameter   bit                             RACKFIFO_S_REG       = 0,
            parameter   bit                             RACKFIFO_M_REG       = 0,
            parameter   bit                             RACK_S_REG           = 0,
            parameter   bit                             RACK_M_REG           = 1,
            parameter   int                             CACKFIFO_PTR_BITS    = 4,
            parameter   bit                             CACKFIFO_DOUT_REG    = 0,
            parameter                                   CACKFIFO_RAM_TYPE    = "distributed",
            parameter   bit                             CACKFIFO_LOW_DEALY   = 1,
            parameter   bit                             CACKFIFO_S_REG       = 0,
            parameter   bit                             CACKFIFO_M_REG       = 0,
            parameter   bit                             CACK_S_REG           = 0,
            parameter   bit                             CACK_M_REG           = 1,
            parameter   bit                             CONVERT_S_REG        = 0
            // 注: *_LOW_DEALY と RFIFO/ARFIFO/SRFIFO/MRFIFO/RACKFIFO/CACKFIFO の *_S_REG/*_M_REG は
            //     互換性のために残しているが, 現在の実装では使用していない
        )
        (
            input   var logic                       endian,

            jelly3_axi4l_if.s                       s_axi4l,
            jelly3_axi4s_if.m                       m_axi4s,
            jelly3_axi4_if.mr                       m_axi4,

            output  var logic                       out_irq,

            output  var logic                       buffer_request,
            output  var logic                       buffer_release,
            input   var araddr_t                    buffer_addr
        );


    // ---------------------------------
    //  typedef
    // ---------------------------------

    typedef logic   [s_axi4l.DATA_BITS-1:0]     axi4l_data_t;


    // ---------------------------------
    //  Register
    // ---------------------------------

    // register address offset
    localparam  regadr_t    REGADR_CORE_ID            = regadr_t'('h00);
    localparam  regadr_t    REGADR_CORE_VERSION       = regadr_t'('h01);
    localparam  regadr_t    REGADR_CORE_CONFIG        = regadr_t'('h03);
    localparam  regadr_t    REGADR_CTL_CONTROL        = regadr_t'('h04);
    localparam  regadr_t    REGADR_CTL_STATUS         = regadr_t'('h05);
    localparam  regadr_t    REGADR_CTL_INDEX          = regadr_t'('h07);
    localparam  regadr_t    REGADR_IRQ_ENABLE         = regadr_t'('h08);
    localparam  regadr_t    REGADR_IRQ_STATUS         = regadr_t'('h09);
    localparam  regadr_t    REGADR_IRQ_CLR            = regadr_t'('h0a);
    localparam  regadr_t    REGADR_IRQ_SET            = regadr_t'('h0b);
    localparam  regadr_t    REGADR_PARAM_ARADDR       = regadr_t'('h10);
    localparam  regadr_t    REGADR_PARAM_AROFFSET     = regadr_t'('h18);
    localparam  regadr_t    REGADR_PARAM_ARLEN_MAX    = regadr_t'('h1c);
    localparam  regadr_t    REGADR_PARAM_ARLEN0       = regadr_t'('h20);
    localparam  regadr_t    REGADR_PARAM_ARLEN1       = regadr_t'('h24);
    localparam  regadr_t    REGADR_PARAM_ARSTEP1      = regadr_t'('h25);
    localparam  regadr_t    REGADR_PARAM_ARLEN2       = regadr_t'('h28);
    localparam  regadr_t    REGADR_PARAM_ARSTEP2      = regadr_t'('h29);
    localparam  regadr_t    REGADR_PARAM_ARLEN3       = regadr_t'('h2c);
    localparam  regadr_t    REGADR_PARAM_ARSTEP3      = regadr_t'('h2d);
    localparam  regadr_t    REGADR_PARAM_ARLEN4       = regadr_t'('h30);
    localparam  regadr_t    REGADR_PARAM_ARSTEP4      = regadr_t'('h31);
    localparam  regadr_t    REGADR_PARAM_ARLEN5       = regadr_t'('h34);
    localparam  regadr_t    REGADR_PARAM_ARSTEP5      = regadr_t'('h35);
    localparam  regadr_t    REGADR_PARAM_ARLEN6       = regadr_t'('h38);
    localparam  regadr_t    REGADR_PARAM_ARSTEP6      = regadr_t'('h39);
    localparam  regadr_t    REGADR_PARAM_ARLEN7       = regadr_t'('h3c);
    localparam  regadr_t    REGADR_PARAM_ARSTEP7      = regadr_t'('h3d);
    localparam  regadr_t    REGADR_PARAM_ARLEN8       = regadr_t'('h40);
    localparam  regadr_t    REGADR_PARAM_ARSTEP8      = regadr_t'('h41);
    localparam  regadr_t    REGADR_PARAM_ARLEN9       = regadr_t'('h44);
    localparam  regadr_t    REGADR_PARAM_ARSTEP9      = regadr_t'('h45);
    localparam  regadr_t    REGADR_SHADOW_ARADDR      = regadr_t'('h90);
    localparam  regadr_t    REGADR_SHADOW_AROFFSET    = regadr_t'('h98);
    localparam  regadr_t    REGADR_SHADOW_ARLEN_MAX   = regadr_t'('h9c);
    localparam  regadr_t    REGADR_SHADOW_ARLEN0      = regadr_t'('ha0);
    localparam  regadr_t    REGADR_SHADOW_ARLEN1      = regadr_t'('ha4);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP1     = regadr_t'('ha5);
    localparam  regadr_t    REGADR_SHADOW_ARLEN2      = regadr_t'('ha8);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP2     = regadr_t'('ha9);
    localparam  regadr_t    REGADR_SHADOW_ARLEN3      = regadr_t'('hac);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP3     = regadr_t'('had);
    localparam  regadr_t    REGADR_SHADOW_ARLEN4      = regadr_t'('hb0);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP4     = regadr_t'('hb1);
    localparam  regadr_t    REGADR_SHADOW_ARLEN5      = regadr_t'('hb4);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP5     = regadr_t'('hb5);
    localparam  regadr_t    REGADR_SHADOW_ARLEN6      = regadr_t'('hb8);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP6     = regadr_t'('hb9);
    localparam  regadr_t    REGADR_SHADOW_ARLEN7      = regadr_t'('hbc);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP7     = regadr_t'('hbd);
    localparam  regadr_t    REGADR_SHADOW_ARLEN8      = regadr_t'('hc0);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP8     = regadr_t'('hc1);
    localparam  regadr_t    REGADR_SHADOW_ARLEN9      = regadr_t'('hc4);
    localparam  regadr_t    REGADR_SHADOW_ARSTEP9     = regadr_t'('hc5);


    // registers
    logic   [3:0]                   reg_ctl_control;    // bit[0]:enable, bit[1]:update, bit[2]:oneshot, bit[3]:auto_addr
    logic   [0:0]                   reg_ctl_status;
    index_t                         reg_ctl_index;
    logic   [0:0]                   reg_irq_enable;
    logic   [0:0]                   reg_irq_status;
    araddr_t                        reg_param_araddr;
    araddr_t                        reg_param_aroffset;
    logic   [m_axi4.LEN_BITS-1:0]   reg_param_arlen_max;
    arlen0_t                        reg_param_arlen0;
    arlen1_t                        reg_param_arlen1;
    arstep1_t                       reg_param_arstep1;
    arlen2_t                        reg_param_arlen2;
    arstep2_t                       reg_param_arstep2;
    arlen3_t                        reg_param_arlen3;
    arstep3_t                       reg_param_arstep3;
    arlen4_t                        reg_param_arlen4;
    arstep4_t                       reg_param_arstep4;
    arlen5_t                        reg_param_arlen5;
    arstep5_t                       reg_param_arstep5;
    arlen6_t                        reg_param_arlen6;
    arstep6_t                       reg_param_arstep6;
    arlen7_t                        reg_param_arlen7;
    arstep7_t                       reg_param_arstep7;
    arlen8_t                        reg_param_arlen8;
    arstep8_t                       reg_param_arstep8;
    arlen9_t                        reg_param_arlen9;
    arstep9_t                       reg_param_arstep9;
    araddr_t                        reg_shadow_araddr;
    araddr_t                        reg_shadow_aroffset;
    logic   [m_axi4.LEN_BITS-1:0]   reg_shadow_arlen_max;
    arlen0_t                        reg_shadow_arlen0;
    arlen1_t                        reg_shadow_arlen1;
    arstep1_t                       reg_shadow_arstep1;
    arlen2_t                        reg_shadow_arlen2;
    arstep2_t                       reg_shadow_arstep2;
    arlen3_t                        reg_shadow_arlen3;
    arstep3_t                       reg_shadow_arstep3;
    arlen4_t                        reg_shadow_arlen4;
    arstep4_t                       reg_shadow_arstep4;
    arlen5_t                        reg_shadow_arlen5;
    arstep5_t                       reg_shadow_arstep5;
    arlen6_t                        reg_shadow_arlen6;
    arstep6_t                       reg_shadow_arstep6;
    arlen7_t                        reg_shadow_arlen7;
    arstep7_t                       reg_shadow_arstep7;
    arlen8_t                        reg_shadow_arlen8;
    arstep8_t                       reg_shadow_arstep8;
    arlen9_t                        reg_shadow_arlen9;
    arstep9_t                       reg_shadow_arstep9;

    logic                           sig_start;
    logic                           sig_end;
    assign sig_start = !reg_ctl_status && reg_ctl_control[0];

    araddr_t                        reg_araddr;
    logic                           reg_arvalid;
    logic                           s_arready;

    assign out_irq        = |(reg_irq_status & reg_irq_enable);

    assign buffer_request = (sig_start && reg_ctl_control[3]);
    assign buffer_release = (sig_end || (!sig_start && !reg_ctl_status));


    function [s_axi4l.DATA_BITS-1:0] write_mask(
                                        input [s_axi4l.DATA_BITS-1:0] org,
                                        input [s_axi4l.DATA_BITS-1:0] data,
                                        input [s_axi4l.STRB_BITS-1:0] strb
                                    );
        for ( int i = 0; i < s_axi4l.DATA_BITS; i++ ) begin
            write_mask[i] = strb[i/8] ? data[i] : org[i];
        end
    endfunction


    regadr_t  regadr_write;
    regadr_t  regadr_read;
    assign regadr_write = regadr_t'(s_axi4l.awaddr / s_axi4l.ADDR_BITS'(s_axi4l.STRB_BITS));
    assign regadr_read  = regadr_t'(s_axi4l.araddr / s_axi4l.ADDR_BITS'(s_axi4l.STRB_BITS));

    always_ff @(posedge s_axi4l.aclk ) begin
        if ( ~s_axi4l.aresetn ) begin
            reg_ctl_control      <= INIT_CTL_CONTROL;
            reg_ctl_status       <= 0;
            reg_ctl_index        <= 0;
            reg_irq_enable       <= INIT_IRQ_ENABLE;
            reg_irq_status       <= 0;
            reg_param_araddr     <= INIT_PARAM_ARADDR;
            reg_param_aroffset   <= INIT_PARAM_AROFFSET;
            reg_param_arlen_max  <= m_axi4.LEN_BITS'(INIT_PARAM_ARLEN_MAX);
            reg_param_arlen0     <= INIT_PARAM_ARLEN0;
            reg_param_arlen1     <= (N > 1) ? INIT_PARAM_ARLEN1  : '0;
            reg_param_arstep1    <= (N > 1) ? INIT_PARAM_ARSTEP1 : '0;
            reg_param_arlen2     <= (N > 2) ? INIT_PARAM_ARLEN2  : '0;
            reg_param_arstep2    <= (N > 2) ? INIT_PARAM_ARSTEP2 : '0;
            reg_param_arlen3     <= (N > 3) ? INIT_PARAM_ARLEN3  : '0;
            reg_param_arstep3    <= (N > 3) ? INIT_PARAM_ARSTEP3 : '0;
            reg_param_arlen4     <= (N > 4) ? INIT_PARAM_ARLEN4  : '0;
            reg_param_arstep4    <= (N > 4) ? INIT_PARAM_ARSTEP4 : '0;
            reg_param_arlen5     <= (N > 5) ? INIT_PARAM_ARLEN5  : '0;
            reg_param_arstep5    <= (N > 5) ? INIT_PARAM_ARSTEP5 : '0;
            reg_param_arlen6     <= (N > 6) ? INIT_PARAM_ARLEN6  : '0;
            reg_param_arstep6    <= (N > 6) ? INIT_PARAM_ARSTEP6 : '0;
            reg_param_arlen7     <= (N > 7) ? INIT_PARAM_ARLEN7  : '0;
            reg_param_arstep7    <= (N > 7) ? INIT_PARAM_ARSTEP7 : '0;
            reg_param_arlen8     <= (N > 8) ? INIT_PARAM_ARLEN8  : '0;
            reg_param_arstep8    <= (N > 8) ? INIT_PARAM_ARSTEP8 : '0;
            reg_param_arlen9     <= (N > 9) ? INIT_PARAM_ARLEN9  : '0;
            reg_param_arstep9    <= (N > 9) ? INIT_PARAM_ARSTEP9 : '0;
            reg_shadow_araddr    <= INIT_PARAM_ARADDR;
            reg_shadow_aroffset  <= INIT_PARAM_AROFFSET;
            reg_shadow_arlen_max <= m_axi4.LEN_BITS'(INIT_PARAM_ARLEN_MAX);
            reg_shadow_arlen0    <= INIT_PARAM_ARLEN0;
            reg_shadow_arlen1    <= (N > 1) ? INIT_PARAM_ARLEN1  : '0;
            reg_shadow_arstep1   <= (N > 1) ? INIT_PARAM_ARSTEP1 : '0;
            reg_shadow_arlen2    <= (N > 2) ? INIT_PARAM_ARLEN2  : '0;
            reg_shadow_arstep2   <= (N > 2) ? INIT_PARAM_ARSTEP2 : '0;
            reg_shadow_arlen3    <= (N > 3) ? INIT_PARAM_ARLEN3  : '0;
            reg_shadow_arstep3   <= (N > 3) ? INIT_PARAM_ARSTEP3 : '0;
            reg_shadow_arlen4    <= (N > 4) ? INIT_PARAM_ARLEN4  : '0;
            reg_shadow_arstep4   <= (N > 4) ? INIT_PARAM_ARSTEP4 : '0;
            reg_shadow_arlen5    <= (N > 5) ? INIT_PARAM_ARLEN5  : '0;
            reg_shadow_arstep5   <= (N > 5) ? INIT_PARAM_ARSTEP5 : '0;
            reg_shadow_arlen6    <= (N > 6) ? INIT_PARAM_ARLEN6  : '0;
            reg_shadow_arstep6   <= (N > 6) ? INIT_PARAM_ARSTEP6 : '0;
            reg_shadow_arlen7    <= (N > 7) ? INIT_PARAM_ARLEN7  : '0;
            reg_shadow_arstep7   <= (N > 7) ? INIT_PARAM_ARSTEP7 : '0;
            reg_shadow_arlen8    <= (N > 8) ? INIT_PARAM_ARLEN8  : '0;
            reg_shadow_arstep8   <= (N > 8) ? INIT_PARAM_ARSTEP8 : '0;
            reg_shadow_arlen9    <= (N > 9) ? INIT_PARAM_ARLEN9  : '0;
            reg_shadow_arstep9   <= (N > 9) ? INIT_PARAM_ARSTEP9 : '0;

            reg_araddr           <= INIT_PARAM_ARADDR + INIT_PARAM_AROFFSET;
            reg_arvalid          <= 1'b0;
        end
        else begin
            if ( s_axi4l.awvalid && s_axi4l.awready ) begin
                case ( regadr_write )
                REGADR_CTL_CONTROL:        reg_ctl_control      <=                      4'(write_mask(axi4l_data_t'(reg_ctl_control),     s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_IRQ_ENABLE:         reg_irq_enable       <=                      1'(write_mask(axi4l_data_t'(reg_irq_enable ),     s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_IRQ_CLR:            reg_irq_status       <= reg_irq_status &    1'(~write_mask(axi4l_data_t'(0),                   s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_IRQ_SET:            reg_irq_status       <= reg_irq_status |     1'(write_mask(axi4l_data_t'(0),                   s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_ARADDR:       reg_param_araddr     <=               araddr_t'(write_mask(axi4l_data_t'(reg_param_araddr),    s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_AROFFSET:     reg_param_aroffset   <=               araddr_t'(write_mask(axi4l_data_t'(reg_param_aroffset),  s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_ARLEN_MAX:    reg_param_arlen_max  <=        m_axi4.LEN_BITS'(write_mask(axi4l_data_t'(reg_param_arlen_max), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_ARLEN0:       reg_param_arlen0     <=               arlen0_t'(write_mask(axi4l_data_t'(reg_param_arlen0),    s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_ARLEN1:       reg_param_arlen1     <= (N > 1) ?     arlen1_t'(write_mask(axi4l_data_t'(reg_param_arlen1),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP1:      reg_param_arstep1    <= (N > 1) ?    arstep1_t'(write_mask(axi4l_data_t'(reg_param_arstep1),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN2:       reg_param_arlen2     <= (N > 2) ?     arlen2_t'(write_mask(axi4l_data_t'(reg_param_arlen2),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP2:      reg_param_arstep2    <= (N > 2) ?    arstep2_t'(write_mask(axi4l_data_t'(reg_param_arstep2),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN3:       reg_param_arlen3     <= (N > 3) ?     arlen3_t'(write_mask(axi4l_data_t'(reg_param_arlen3),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP3:      reg_param_arstep3    <= (N > 3) ?    arstep3_t'(write_mask(axi4l_data_t'(reg_param_arstep3),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN4:       reg_param_arlen4     <= (N > 4) ?     arlen4_t'(write_mask(axi4l_data_t'(reg_param_arlen4),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP4:      reg_param_arstep4    <= (N > 4) ?    arstep4_t'(write_mask(axi4l_data_t'(reg_param_arstep4),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN5:       reg_param_arlen5     <= (N > 5) ?     arlen5_t'(write_mask(axi4l_data_t'(reg_param_arlen5),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP5:      reg_param_arstep5    <= (N > 5) ?    arstep5_t'(write_mask(axi4l_data_t'(reg_param_arstep5),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN6:       reg_param_arlen6     <= (N > 6) ?     arlen6_t'(write_mask(axi4l_data_t'(reg_param_arlen6),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP6:      reg_param_arstep6    <= (N > 6) ?    arstep6_t'(write_mask(axi4l_data_t'(reg_param_arstep6),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN7:       reg_param_arlen7     <= (N > 7) ?     arlen7_t'(write_mask(axi4l_data_t'(reg_param_arlen7),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP7:      reg_param_arstep7    <= (N > 7) ?    arstep7_t'(write_mask(axi4l_data_t'(reg_param_arstep7),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN8:       reg_param_arlen8     <= (N > 8) ?     arlen8_t'(write_mask(axi4l_data_t'(reg_param_arlen8),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP8:      reg_param_arstep8    <= (N > 8) ?    arstep8_t'(write_mask(axi4l_data_t'(reg_param_arstep8),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARLEN9:       reg_param_arlen9     <= (N > 9) ?     arlen9_t'(write_mask(axi4l_data_t'(reg_param_arlen9),    s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                REGADR_PARAM_ARSTEP9:      reg_param_arstep9    <= (N > 9) ?    arstep9_t'(write_mask(axi4l_data_t'(reg_param_arstep9),   s_axi4l.wdata, s_axi4l.wstrb)) : '0;
                default: ;
                endcase
            end

            if ( s_arready ) begin
                reg_arvalid <= 1'b0;
            end

            // start
            if ( sig_start ) begin
                reg_ctl_status <= 1'b1;
                reg_arvalid    <= 1'b1;

                if ( reg_ctl_control[1] ) begin // update
                    reg_ctl_control[1]   <= 1'b0;
                    reg_ctl_index        <= reg_ctl_index + 1'b1;

                    reg_araddr           <= reg_param_araddr + reg_param_aroffset;

                    reg_shadow_araddr    <= reg_param_araddr;
                    reg_shadow_aroffset  <= reg_param_aroffset;
                    reg_shadow_arlen_max <= reg_param_arlen_max;
                    reg_shadow_arlen0    <= reg_param_arlen0;
                    reg_shadow_arlen1    <= reg_param_arlen1;
                    reg_shadow_arstep1   <= reg_param_arstep1;
                    reg_shadow_arlen2    <= reg_param_arlen2;
                    reg_shadow_arstep2   <= reg_param_arstep2;
                    reg_shadow_arlen3    <= reg_param_arlen3;
                    reg_shadow_arstep3   <= reg_param_arstep3;
                    reg_shadow_arlen4    <= reg_param_arlen4;
                    reg_shadow_arstep4   <= reg_param_arstep4;
                    reg_shadow_arlen5    <= reg_param_arlen5;
                    reg_shadow_arstep5   <= reg_param_arstep5;
                    reg_shadow_arlen6    <= reg_param_arlen6;
                    reg_shadow_arstep6   <= reg_param_arstep6;
                    reg_shadow_arlen7    <= reg_param_arlen7;
                    reg_shadow_arstep7   <= reg_param_arstep7;
                    reg_shadow_arlen8    <= reg_param_arlen8;
                    reg_shadow_arstep8   <= reg_param_arstep8;
                    reg_shadow_arlen9    <= reg_param_arlen9;
                    reg_shadow_arstep9   <= reg_param_arstep9;
                end

                if ( buffer_request ) begin
                    reg_araddr        <= buffer_addr + (reg_ctl_control[1] ? reg_param_aroffset : reg_shadow_aroffset);
                    reg_shadow_araddr <= buffer_addr;
                end
            end

            // end
            if ( sig_end ) begin
                reg_ctl_status <= 1'b0;
                reg_irq_status <= 1'b1;     // frame end irq (IRQ_CLR と同時の場合はセット優先)
                if ( reg_ctl_control[2] ) begin // oneshot
                    reg_ctl_control[0] <= 1'b0;
                end
            end
        end
    end

    always_ff @(posedge s_axi4l.aclk ) begin
        if ( ~s_axi4l.aresetn ) begin
            s_axi4l.bvalid <= 0;
        end
        else begin
            if ( s_axi4l.bready ) begin
                s_axi4l.bvalid <= 0;
            end
            if ( s_axi4l.awvalid && s_axi4l.awready ) begin
                s_axi4l.bvalid <= 1'b1;
            end
        end
    end

    assign s_axi4l.awready = (~s_axi4l.bvalid || s_axi4l.bready) && s_axi4l.wvalid;
    assign s_axi4l.wready  = (~s_axi4l.bvalid || s_axi4l.bready) && s_axi4l.awvalid;
    assign s_axi4l.bresp   = '0;


    // read
    always_ff @(posedge s_axi4l.aclk ) begin
        if ( s_axi4l.arvalid && s_axi4l.arready ) begin
            case ( regadr_read )
            REGADR_CORE_ID:             s_axi4l.rdata <= axi4l_data_t'(CORE_ID              );
            REGADR_CORE_VERSION:        s_axi4l.rdata <= axi4l_data_t'(CORE_VERSION         );
            REGADR_CORE_CONFIG:         s_axi4l.rdata <= axi4l_data_t'(N                    );
            REGADR_CTL_CONTROL:         s_axi4l.rdata <= axi4l_data_t'(reg_ctl_control      );
            REGADR_CTL_STATUS:          s_axi4l.rdata <= axi4l_data_t'(reg_ctl_status       );
            REGADR_CTL_INDEX:           s_axi4l.rdata <= axi4l_data_t'(reg_ctl_index        );
            REGADR_IRQ_ENABLE:          s_axi4l.rdata <= axi4l_data_t'(reg_irq_enable       );
            REGADR_IRQ_STATUS:          s_axi4l.rdata <= axi4l_data_t'(reg_irq_status       );
            REGADR_PARAM_ARADDR:        s_axi4l.rdata <= axi4l_data_t'(reg_param_araddr     );
            REGADR_PARAM_AROFFSET:      s_axi4l.rdata <= axi4l_data_t'(reg_param_aroffset   );
            REGADR_PARAM_ARLEN_MAX:     s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen_max  );
            REGADR_PARAM_ARLEN0:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen0     );
            REGADR_PARAM_ARLEN1:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen1     );
            REGADR_PARAM_ARSTEP1:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep1    );
            REGADR_PARAM_ARLEN2:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen2     );
            REGADR_PARAM_ARSTEP2:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep2    );
            REGADR_PARAM_ARLEN3:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen3     );
            REGADR_PARAM_ARSTEP3:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep3    );
            REGADR_PARAM_ARLEN4:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen4     );
            REGADR_PARAM_ARSTEP4:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep4    );
            REGADR_PARAM_ARLEN5:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen5     );
            REGADR_PARAM_ARSTEP5:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep5    );
            REGADR_PARAM_ARLEN6:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen6     );
            REGADR_PARAM_ARSTEP6:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep6    );
            REGADR_PARAM_ARLEN7:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen7     );
            REGADR_PARAM_ARSTEP7:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep7    );
            REGADR_PARAM_ARLEN8:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen8     );
            REGADR_PARAM_ARSTEP8:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep8    );
            REGADR_PARAM_ARLEN9:        s_axi4l.rdata <= axi4l_data_t'(reg_param_arlen9     );
            REGADR_PARAM_ARSTEP9:       s_axi4l.rdata <= axi4l_data_t'(reg_param_arstep9    );
            REGADR_SHADOW_ARADDR:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_araddr    );
            REGADR_SHADOW_AROFFSET:     s_axi4l.rdata <= axi4l_data_t'(reg_shadow_aroffset  );
            REGADR_SHADOW_ARLEN_MAX:    s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen_max );
            REGADR_SHADOW_ARLEN0:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen0    );
            REGADR_SHADOW_ARLEN1:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen1    );
            REGADR_SHADOW_ARSTEP1:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep1   );
            REGADR_SHADOW_ARLEN2:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen2    );
            REGADR_SHADOW_ARSTEP2:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep2   );
            REGADR_SHADOW_ARLEN3:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen3    );
            REGADR_SHADOW_ARSTEP3:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep3   );
            REGADR_SHADOW_ARLEN4:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen4    );
            REGADR_SHADOW_ARSTEP4:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep4   );
            REGADR_SHADOW_ARLEN5:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen5    );
            REGADR_SHADOW_ARSTEP5:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep5   );
            REGADR_SHADOW_ARLEN6:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen6    );
            REGADR_SHADOW_ARSTEP6:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep6   );
            REGADR_SHADOW_ARLEN7:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen7    );
            REGADR_SHADOW_ARSTEP7:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep7   );
            REGADR_SHADOW_ARLEN8:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen8    );
            REGADR_SHADOW_ARSTEP8:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep8   );
            REGADR_SHADOW_ARLEN9:       s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arlen9    );
            REGADR_SHADOW_ARSTEP9:      s_axi4l.rdata <= axi4l_data_t'(reg_shadow_arstep9   );
            default:                    s_axi4l.rdata <= '0;
            endcase
        end
    end

    always_ff @(posedge s_axi4l.aclk ) begin
        if ( ~s_axi4l.aresetn ) begin
            s_axi4l.rvalid <= 1'b0;
        end
        else begin
            if ( s_axi4l.rready ) begin
                s_axi4l.rvalid <= 1'b0;
            end
            if ( s_axi4l.arvalid && s_axi4l.arready ) begin
                s_axi4l.rvalid <= 1'b1;
            end
        end
    end

    assign s_axi4l.arready = ~s_axi4l.rvalid || s_axi4l.rready;
    assign s_axi4l.rresp   = '0;


    // ---------------------------------
    //  read core
    // ---------------------------------

    localparam LEN_MAX  = $bits(araddr_t);
    localparam STEP_MAX = $bits(araddr_t);

    logic   [10-1:0][LEN_MAX-1:0]       s_arlen;
    logic   [10-1:0][STEP_MAX-1:0]      s_arstep;

    assign s_arlen[0]  = LEN_MAX'(reg_shadow_arlen0);
    assign s_arlen[1]  = LEN_MAX'(reg_shadow_arlen1);
    assign s_arlen[2]  = LEN_MAX'(reg_shadow_arlen2);
    assign s_arlen[3]  = LEN_MAX'(reg_shadow_arlen3);
    assign s_arlen[4]  = LEN_MAX'(reg_shadow_arlen4);
    assign s_arlen[5]  = LEN_MAX'(reg_shadow_arlen5);
    assign s_arlen[6]  = LEN_MAX'(reg_shadow_arlen6);
    assign s_arlen[7]  = LEN_MAX'(reg_shadow_arlen7);
    assign s_arlen[8]  = LEN_MAX'(reg_shadow_arlen8);
    assign s_arlen[9]  = LEN_MAX'(reg_shadow_arlen9);

    assign s_arstep[0] = STEP_MAX'(1);
    assign s_arstep[1] = STEP_MAX'(reg_shadow_arstep1);
    assign s_arstep[2] = STEP_MAX'(reg_shadow_arstep2);
    assign s_arstep[3] = STEP_MAX'(reg_shadow_arstep3);
    assign s_arstep[4] = STEP_MAX'(reg_shadow_arstep4);
    assign s_arstep[5] = STEP_MAX'(reg_shadow_arstep5);
    assign s_arstep[6] = STEP_MAX'(reg_shadow_arstep6);
    assign s_arstep[7] = STEP_MAX'(reg_shadow_arstep7);
    assign s_arstep[8] = STEP_MAX'(reg_shadow_arstep8);
    assign s_arstep[9] = STEP_MAX'(reg_shadow_arstep9);


    // stream 側のフラグ
    localparam  bit     USE_RFIRST = (N >= 2 && AXI4S_VIDEO);
    localparam  bit     USE_RLAST  = AXI4S_USE_LAST;

    logic   [N-1:0]                 s_rfirst;
    logic   [N-1:0]                 s_rlast;

    logic   [N-1:0]                 s_cfirst;
    logic   [N-1:0]                 s_clast;
    logic                           s_cvalid;
    logic                           s_cready;

    jelly3_axi4_read_nd
            #(
                .N                      (N                          ),

                .ARASYNC                (AXI4L_ASYNC                ),
                .RASYNC                 (AXI4S_ASYNC                ),
                .CASYNC                 (AXI4L_ASYNC                ),

                .BYTE_BITS              ($bits(axi4s_byte_t)        ),
                .byte_t                 (axi4s_byte_t               ),
                .BYPASS_GATE            (BYPASS_GATE                ),
                .BYPASS_ALIGN           (BYPASS_ALIGN               ),
                .ALLOW_UNALIGNED        (ALLOW_UNALIGNED            ),

                .HAS_RFIRST             (USE_RFIRST                 ),
                .HAS_RLAST              (USE_RLAST                  ),

                .ADDR_BITS              (m_axi4.ADDR_BITS           ),
                .LEN_BITS               (m_axi4.LEN_BITS            ),
                .AXI4_ALIGN             (AXI4_ALIGN                 ),
                .AXI4_ARID              (AXI4_ARID                  ),
                .AXI4_ARLOCK            (AXI4_ARLOCK                ),
                .AXI4_ARCACHE           (AXI4_ARCACHE               ),
                .AXI4_ARPROT            (AXI4_ARPROT                ),
                .AXI4_ARQOS             (AXI4_ARQOS                 ),
                .AXI4_ARREGION          (AXI4_ARREGION              ),

                .S_RDATA_BITS           ($bits(axi4s_data_t)        ),
                .s_rdata_t              (axi4s_data_t               ),
                .S_ARSTEP_BITS          (STEP_MAX                   ),
                .S_ARLEN_BITS           (LEN_MAX                    ),
                .S_ARLEN_OFFSET         (ARLEN_OFFSET               ),

                .CAPACITY_BITS          ($bits(capacity_t)          ),
                .capacity_t             (capacity_t                 ),
                .CONVERT_S_REG          (CONVERT_S_REG              ),

                .RFIFO_PTR_BITS         (RFIFO_PTR_BITS             ),
                .RFIFO_RAM_TYPE         (RFIFO_RAM_TYPE             ),
                .RFIFO_DOUT_REG         (RFIFO_DOUT_REG             ),
                .ARFIFO_PTR_BITS        (ARFIFO_PTR_BITS            ),
                .ARFIFO_RAM_TYPE        (ARFIFO_RAM_TYPE            ),
                .ARFIFO_DOUT_REG        (ARFIFO_DOUT_REG            ),
                .SRFIFO_PTR_BITS        (SRFIFO_PTR_BITS            ),
                .SRFIFO_RAM_TYPE        (SRFIFO_RAM_TYPE            ),
                .SRFIFO_DOUT_REG        (SRFIFO_DOUT_REG            ),
                .MRFIFO_PTR_BITS        (MRFIFO_PTR_BITS            ),
                .MRFIFO_RAM_TYPE        (MRFIFO_RAM_TYPE            ),
                .MRFIFO_DOUT_REG        (MRFIFO_DOUT_REG            ),
                .RACKFIFO_PTR_BITS      (RACKFIFO_PTR_BITS          ),
                .RACKFIFO_RAM_TYPE      (RACKFIFO_RAM_TYPE          ),
                .RACKFIFO_DOUT_REG      (RACKFIFO_DOUT_REG          ),
                .RACK_S_REG             (RACK_S_REG                 ),
                .RACK_M_REG             (RACK_M_REG                 ),
                .CACKFIFO_PTR_BITS      (CACKFIFO_PTR_BITS          ),
                .CACKFIFO_RAM_TYPE      (CACKFIFO_RAM_TYPE          ),
                .CACKFIFO_DOUT_REG      (CACKFIFO_DOUT_REG          ),
                .CACK_S_REG             (CACK_S_REG                 ),
                .CACK_M_REG             (CACK_M_REG                 )
            )
        u_axi4_read_nd
            (
                .endian                 (endian                     ),

                .s_arresetn             (s_axi4l.aresetn            ),
                .s_arclk                (s_axi4l.aclk               ),
                .s_araddr               (m_axi4.ADDR_BITS'(reg_araddr)),
                .s_arlen_max            (reg_shadow_arlen_max       ),
                .s_arstep               (s_arstep[N-1:0]            ),
                .s_arlen                (s_arlen [N-1:0]            ),
                .s_arvalid              (reg_arvalid                ),
                .s_arready              (s_arready                  ),

                .s_rresetn              (m_axi4s.aresetn            ),
                .s_rclk                 (m_axi4s.aclk               ),
                .s_rdata                (m_axi4s.tdata              ),
                .s_rfirst               (s_rfirst                   ),
                .s_rlast                (s_rlast                    ),
                .s_rvalid               (m_axi4s.tvalid             ),
                .s_rready               (m_axi4s.tready             ),

                .s_cresetn              (s_axi4l.aresetn            ),
                .s_cclk                 (s_axi4l.aclk               ),
                .s_cfirst               (s_cfirst                   ),
                .s_clast                (s_clast                    ),
                .s_cvalid               (s_cvalid                   ),
                .s_cready               (s_cready                   ),

                .m_axi4                 (m_axi4                     )
            );

    if ( USE_RFIRST ) begin : blk_tuser
        assign m_axi4s.tuser = m_axi4s.USER_BITS'(s_rfirst[1]);
    end
    else begin : blk_no_tuser
        assign m_axi4s.tuser = '0;
    end
    assign m_axi4s.tlast = s_rlast[0];
    assign m_axi4s.tstrb = '1;
    assign m_axi4s.tkeep = '1;
    assign m_axi4s.tid   = '0;
    assign m_axi4s.tdest = '0;

    // 終了検出
    assign s_cready = 1'b1;
    assign sig_end  = s_cvalid & s_cready & s_clast[N-1];

endmodule


`default_nettype wire


// end of file
