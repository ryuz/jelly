// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns/1ps
`default_nettype none


// ビデオ DMA 読み出し (レジスタマップは jelly2_dma_video_read 互換)
//  m_axi4s.tuser[0] にフレーム先頭, m_axi4s.tlast にライン末尾を出力する
module jelly3_dma_video_read
        #(
            // control port(AXI4-Lite)
            parameter   bit                             AXI4L_ASYNC           = 1,
            parameter   int                             REGADR_BITS           = 8,
            parameter   type                            regadr_t              = logic [REGADR_BITS-1:0],

            // AXI4-Stream Video
            parameter   bit                             AXI4S_ASYNC           = 1,

            // AXI4 Memory
            parameter   int                             ADDR_BITS             = 49,
            parameter   type                            addr_t                = logic [ADDR_BITS-1:0],
            parameter   int                             AXI4_ARID             = 0,
            parameter   bit     [0:0]                   AXI4_ARLOCK           = 1'b0,
            parameter   bit     [3:0]                   AXI4_ARCACHE          = 4'b0001,
            parameter   bit     [2:0]                   AXI4_ARPROT           = 3'b000,
            parameter   int                             AXI4_ARQOS            = 0,
            parameter   bit     [3:0]                   AXI4_ARREGION         = 4'b0000,
            parameter   int                             AXI4_ALIGN            = 12,  // 2^12 = 4k が境界

            // レジスタ構成など
            parameter   int                             INDEX_BITS            = 1,
            parameter   type                            index_t               = logic [INDEX_BITS-1:0],
            parameter   bit                             SIZE_OFFSET           = 1'b1,
            parameter   int                             H_SIZE_BITS           = 12,
            parameter   type                            h_size_t              = logic [H_SIZE_BITS-1:0],
            parameter   int                             V_SIZE_BITS           = 12,
            parameter   type                            v_size_t              = logic [V_SIZE_BITS-1:0],
            parameter   int                             F_SIZE_BITS           = 8,
            parameter   type                            f_size_t              = logic [F_SIZE_BITS-1:0],
            parameter   int                             LINE_STEP_BITS        = 16,
            parameter   type                            line_step_t           = logic [LINE_STEP_BITS-1:0],
            parameter   int                             FRAME_STEP_BITS       = 32,
            parameter   type                            frame_step_t          = logic [FRAME_STEP_BITS-1:0],

            // レジスタ初期値
            parameter   bit     [3:0]                   INIT_CTL_CONTROL      = 4'b0000,
            parameter   bit     [0:0]                   INIT_IRQ_ENABLE       = 1'b0,
            parameter   addr_t                          INIT_PARAM_ADDR       = 0,
            parameter   addr_t                          INIT_PARAM_OFFSET     = 0,
            parameter   bit     [7:0]                   INIT_PARAM_ARLEN_MAX  = 0,
            parameter   h_size_t                        INIT_PARAM_H_SIZE     = 0,
            parameter   v_size_t                        INIT_PARAM_V_SIZE     = 0,
            parameter   line_step_t                     INIT_PARAM_LINE_STEP  = 0,
            parameter   f_size_t                        INIT_PARAM_F_SIZE     = 0,
            parameter   frame_step_t                    INIT_PARAM_FRAME_STEP = 0,

            // 構成情報
            parameter                                   CORE_ID               = 32'h527a_0120,
            parameter                                   CORE_VERSION          = 32'h0000_0000,
            parameter   bit                             BYPASS_GATE           = 0,
            parameter   bit                             BYPASS_ALIGN          = 0,
            parameter   bit                             ALLOW_UNALIGNED       = 1,
            parameter   int                             CAPACITY_BITS         = 32,
            parameter   type                            capacity_t            = logic [CAPACITY_BITS-1:0],
            parameter   int                             RFIFO_PTR_BITS        = 9,
            parameter                                   RFIFO_RAM_TYPE        = "block",
            parameter   bit                             RFIFO_LOW_DEALY       = 0,
            parameter   bit                             RFIFO_DOUT_REG        = 1,
            parameter   bit                             RFIFO_S_REG           = 0,
            parameter   bit                             RFIFO_M_REG           = 1,
            parameter   int                             ARFIFO_PTR_BITS       = 4,
            parameter                                   ARFIFO_RAM_TYPE       = "distributed",
            parameter   bit                             ARFIFO_LOW_DEALY      = 1,
            parameter   bit                             ARFIFO_DOUT_REG       = 1,
            parameter   bit                             ARFIFO_S_REG          = 1,
            parameter   bit                             ARFIFO_M_REG          = 1,
            parameter   int                             SRFIFO_PTR_BITS       = 4,
            parameter                                   SRFIFO_RAM_TYPE       = "distributed",
            parameter   bit                             SRFIFO_LOW_DEALY      = 0,
            parameter   bit                             SRFIFO_DOUT_REG       = 0,
            parameter   bit                             SRFIFO_S_REG          = 0,
            parameter   bit                             SRFIFO_M_REG          = 0,
            parameter   int                             MRFIFO_PTR_BITS       = 4,
            parameter                                   MRFIFO_RAM_TYPE       = "distributed",
            parameter   bit                             MRFIFO_LOW_DEALY      = 1,
            parameter   bit                             MRFIFO_DOUT_REG       = 0,
            parameter   bit                             MRFIFO_S_REG          = 0,
            parameter   bit                             MRFIFO_M_REG          = 0,
            parameter   int                             RACKFIFO_PTR_BITS     = 4,
            parameter   bit                             RACKFIFO_DOUT_REG     = 0,
            parameter                                   RACKFIFO_RAM_TYPE     = "distributed",
            parameter   bit                             RACKFIFO_LOW_DEALY    = 1,
            parameter   bit                             RACKFIFO_S_REG        = 0,
            parameter   bit                             RACKFIFO_M_REG        = 0,
            parameter   bit                             RACK_S_REG            = 0,
            parameter   bit                             RACK_M_REG            = 1,
            parameter   int                             CACKFIFO_PTR_BITS     = 4,
            parameter   bit                             CACKFIFO_DOUT_REG     = 0,
            parameter                                   CACKFIFO_RAM_TYPE     = "distributed",
            parameter   bit                             CACKFIFO_LOW_DEALY    = 1,
            parameter   bit                             CACKFIFO_S_REG        = 0,
            parameter   bit                             CACKFIFO_M_REG        = 0,
            parameter   bit                             CACK_S_REG            = 0,
            parameter   bit                             CACK_M_REG            = 1,
            parameter   bit                             CONVERT_S_REG         = 0
        )
        (
            input   var logic                       endian,

            jelly3_axi4s_if.m                       m_axi4s,
            jelly3_axi4_if.mr                       m_axi4,

            jelly3_axi4l_if.s                       s_axi4l,
            output  var logic   [0:0]               out_irq,

            output  var logic                       buffer_request,
            output  var logic                       buffer_release,
            input   var addr_t                      buffer_addr
        );


    jelly3_dma_stream_read
            #(
                .N                      (3                      ),
                .ARADDR_BITS            ($bits(addr_t)          ),
                .araddr_t               (addr_t                 ),

                .AXI4S_BYTE_BITS        (m_axi4s.BYTE_BITS      ),
                .AXI4S_DATA_BITS        (m_axi4s.DATA_BITS      ),

                .AXI4L_ASYNC            (AXI4L_ASYNC            ),
                .REGADR_BITS            ($bits(regadr_t)        ),
                .regadr_t               (regadr_t               ),

                .AXI4S_ASYNC            (AXI4S_ASYNC            ),
                .AXI4S_VIDEO            (1'b1                   ),
                .AXI4S_USE_LAST         (1'b1                   ),

                .AXI4_ARID              (AXI4_ARID              ),
                .AXI4_ARLOCK            (AXI4_ARLOCK            ),
                .AXI4_ARCACHE           (AXI4_ARCACHE           ),
                .AXI4_ARPROT            (AXI4_ARPROT            ),
                .AXI4_ARQOS             (AXI4_ARQOS             ),
                .AXI4_ARREGION          (AXI4_ARREGION          ),
                .AXI4_ALIGN             (AXI4_ALIGN             ),

                .INDEX_BITS             ($bits(index_t)         ),
                .index_t                (index_t                ),
                .ARLEN_OFFSET           (SIZE_OFFSET            ),
                .ARLEN0_BITS            ($bits(h_size_t)        ),
                .arlen0_t               (h_size_t               ),
                .ARLEN1_BITS            ($bits(v_size_t)        ),
                .arlen1_t               (v_size_t               ),
                .ARLEN2_BITS            ($bits(f_size_t)        ),
                .arlen2_t               (f_size_t               ),
                .ARSTEP1_BITS           ($bits(line_step_t)     ),
                .arstep1_t              (line_step_t            ),
                .ARSTEP2_BITS           ($bits(frame_step_t)    ),
                .arstep2_t              (frame_step_t           ),

                .INIT_CTL_CONTROL       (INIT_CTL_CONTROL       ),
                .INIT_IRQ_ENABLE        (INIT_IRQ_ENABLE        ),
                .INIT_PARAM_ARADDR      (INIT_PARAM_ADDR        ),
                .INIT_PARAM_AROFFSET    (INIT_PARAM_OFFSET      ),
                .INIT_PARAM_ARLEN_MAX   (int'(INIT_PARAM_ARLEN_MAX)),
                .INIT_PARAM_ARLEN0      (INIT_PARAM_H_SIZE      ),
                .INIT_PARAM_ARLEN1      (INIT_PARAM_V_SIZE      ),
                .INIT_PARAM_ARSTEP1     (INIT_PARAM_LINE_STEP   ),
                .INIT_PARAM_ARLEN2      (INIT_PARAM_F_SIZE      ),
                .INIT_PARAM_ARSTEP2     (INIT_PARAM_FRAME_STEP  ),

                .CORE_ID                (CORE_ID                ),
                .CORE_VERSION           (CORE_VERSION           ),
                .BYPASS_GATE            (BYPASS_GATE            ),
                .BYPASS_ALIGN           (BYPASS_ALIGN           ),
                .ALLOW_UNALIGNED        (ALLOW_UNALIGNED        ),
                .CAPACITY_BITS          ($bits(capacity_t)      ),
                .capacity_t             (capacity_t             ),
                .RFIFO_PTR_BITS         (RFIFO_PTR_BITS         ),
                .RFIFO_RAM_TYPE         (RFIFO_RAM_TYPE         ),
                .RFIFO_LOW_DEALY        (RFIFO_LOW_DEALY        ),
                .RFIFO_DOUT_REG         (RFIFO_DOUT_REG         ),
                .RFIFO_S_REG            (RFIFO_S_REG            ),
                .RFIFO_M_REG            (RFIFO_M_REG            ),
                .ARFIFO_PTR_BITS        (ARFIFO_PTR_BITS        ),
                .ARFIFO_RAM_TYPE        (ARFIFO_RAM_TYPE        ),
                .ARFIFO_LOW_DEALY       (ARFIFO_LOW_DEALY       ),
                .ARFIFO_DOUT_REG        (ARFIFO_DOUT_REG        ),
                .ARFIFO_S_REG           (ARFIFO_S_REG           ),
                .ARFIFO_M_REG           (ARFIFO_M_REG           ),
                .SRFIFO_PTR_BITS        (SRFIFO_PTR_BITS        ),
                .SRFIFO_RAM_TYPE        (SRFIFO_RAM_TYPE        ),
                .SRFIFO_LOW_DEALY       (SRFIFO_LOW_DEALY       ),
                .SRFIFO_DOUT_REG        (SRFIFO_DOUT_REG        ),
                .SRFIFO_S_REG           (SRFIFO_S_REG           ),
                .SRFIFO_M_REG           (SRFIFO_M_REG           ),
                .MRFIFO_PTR_BITS        (MRFIFO_PTR_BITS        ),
                .MRFIFO_RAM_TYPE        (MRFIFO_RAM_TYPE        ),
                .MRFIFO_LOW_DEALY       (MRFIFO_LOW_DEALY       ),
                .MRFIFO_DOUT_REG        (MRFIFO_DOUT_REG        ),
                .MRFIFO_S_REG           (MRFIFO_S_REG           ),
                .MRFIFO_M_REG           (MRFIFO_M_REG           ),
                .RACKFIFO_PTR_BITS      (RACKFIFO_PTR_BITS      ),
                .RACKFIFO_DOUT_REG      (RACKFIFO_DOUT_REG      ),
                .RACKFIFO_RAM_TYPE      (RACKFIFO_RAM_TYPE      ),
                .RACKFIFO_LOW_DEALY     (RACKFIFO_LOW_DEALY     ),
                .RACKFIFO_S_REG         (RACKFIFO_S_REG         ),
                .RACKFIFO_M_REG         (RACKFIFO_M_REG         ),
                .RACK_S_REG             (RACK_S_REG             ),
                .RACK_M_REG             (RACK_M_REG             ),
                .CACKFIFO_PTR_BITS      (CACKFIFO_PTR_BITS      ),
                .CACKFIFO_DOUT_REG      (CACKFIFO_DOUT_REG      ),
                .CACKFIFO_RAM_TYPE      (CACKFIFO_RAM_TYPE      ),
                .CACKFIFO_LOW_DEALY     (CACKFIFO_LOW_DEALY     ),
                .CACKFIFO_S_REG         (CACKFIFO_S_REG         ),
                .CACKFIFO_M_REG         (CACKFIFO_M_REG         ),
                .CACK_S_REG             (CACK_S_REG             ),
                .CACK_M_REG             (CACK_M_REG             ),
                .CONVERT_S_REG          (CONVERT_S_REG          )
            )
        u_dma_stream_read
            (
                .endian             ,
                .s_axi4l            ,
                .m_axi4s            ,
                .m_axi4             ,
                .out_irq            ,
                .buffer_request     ,
                .buffer_release     ,
                .buffer_addr        
            );

endmodule


`default_nettype wire


// end of file
