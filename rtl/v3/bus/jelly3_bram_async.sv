// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2024 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


module jelly3_bram_async
        #(
            parameter   bit     ASYNC          = 1              ,
            parameter   int     CFIFO_PTR_BITS = ASYNC ? 5 : 0  ,
            parameter           CFIFO_RAM_TYPE = "distributed"  ,
            parameter   int     RFIFO_PTR_BITS = ASYNC ? 5 : 0  ,
            parameter           RFIFO_RAM_TYPE = "distributed"  ,
            parameter           DEVICE         = "RTL"          ,
            parameter           SIMULATION     = "false"        ,
            parameter           DEBUG          = "false"        
        )
        (
            jelly3_bram_if.s        s_bram  ,
            jelly3_bram_if.m        m_bram  
        );

    // command
    typedef logic   [s_bram.ID_BITS-1:0]       id_t    ;
    typedef logic   [s_bram.ADDR_BITS-1:0]     addr_t  ;
    typedef logic   [s_bram.DATA_BITS-1:0]     data_t  ;
    typedef logic   [s_bram.STRB_BITS-1:0]     strb_t  ;

    // command
    id_t        cid         ;
    logic       cread       ;
    logic       cwrite      ;
    addr_t      caddr       ;
    logic       clast       ;
    strb_t      cstrb       ;
    data_t      cdata       ;
    logic       cvalid      ;
    logic       cready      ;
    typedef struct packed {
        id_t        id      ;
        logic       write   ;
        logic       read    ;
        addr_t      addr    ;
        logic       last    ;
        strb_t      strb    ;
        data_t      data    ;
    } cmd_t;

    cmd_t       cfifo_s_data;
    cmd_t       cfifo_m_data;
    logic       cfifo_m_valid;
    logic       cfifo_m_ready;
    assign cfifo_s_data = '{
                id    : s_bram.cid      ,
                write : s_bram.cwrite   ,
                read  : s_bram.cread    ,
                addr  : s_bram.caddr    ,
                last  : s_bram.clast    ,
                strb  : s_bram.cstrb    ,
                data  : s_bram.cdata    
            };

    jelly3_stream_fifo
            #(
                .ASYNC          (ASYNC              ),
                .PTR_BITS       ((ASYNC && CFIFO_PTR_BITS == 0) ? 1 : CFIFO_PTR_BITS),
                .DATA_BITS      ($bits(cmd_t)       ),
                .data_t         (cmd_t              ),
                .RAM_TYPE       (CFIFO_RAM_TYPE     ),
                .DOUT_REG       (1'b0               ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_cmd
            (
                .s_reset        (s_bram.reset       ),
                .s_clk          (s_bram.clk         ),
                .s_cke          (s_bram.cke         ),
                .s_data         (cfifo_s_data       ),
                .s_valid        (s_bram.cvalid      ),
                .s_ready        (s_bram.cready      ),
                .s_free_size    (                   ),

                .m_reset        (m_bram.reset       ),
                .m_clk          (m_bram.clk         ),
                .m_cke          (m_bram.cke         ),
                .m_data         (cfifo_m_data       ),
                .m_valid        (cfifo_m_valid      ),
                .m_ready        (cfifo_m_ready      ),
                .m_data_size    (                   )
            );

    // 出力 FF (FIFO を使う場合のみ)
    cmd_t       cmd_data;
    jelly3_stream_ff
            #(
                .DATA_BITS      ($bits(cmd_t)       ),
                .data_t         (cmd_t              ),
                .S_REG          (ASYNC || CFIFO_PTR_BITS > 0),
                .M_REG          (ASYNC || CFIFO_PTR_BITS > 0)
            )
        u_stream_ff_cmd
            (
                .reset          (m_bram.reset       ),
                .clk            (m_bram.clk         ),
                .cke            (m_bram.cke         ),

                .s_data         (cfifo_m_data       ),
                .s_valid        (cfifo_m_valid      ),
                .s_ready        (cfifo_m_ready      ),

                .m_data         (cmd_data           ),
                .m_valid        (cvalid             ),
                .m_ready        (cready             )
            );

    assign cid    = cmd_data.id     ;
    assign cwrite = cmd_data.write  ;
    assign cread  = cmd_data.read   ;
    assign caddr  = cmd_data.addr   ;
    assign clast  = cmd_data.last   ;
    assign cstrb  = cmd_data.strb   ;
    assign cdata  = cmd_data.data   ;
    always_ff @( posedge m_bram.clk ) begin
        if ( m_bram.reset ) begin
            m_bram.cid    <= 'x     ;
            m_bram.cwrite <= 1'b0   ;
            m_bram.cread  <= 1'b0   ;
            m_bram.caddr  <= 'x     ;
            m_bram.clast  <= 'x     ;
            m_bram.cstrb  <= '0     ;
            m_bram.cdata  <= 'x     ;
            m_bram.cvalid <= 1'b0   ;
        end
        else if ( m_bram.cke && cready ) begin
            m_bram.cid    <= cvalid ? cid    : 'x   ; 
            m_bram.cwrite <= cvalid ? cwrite : 1'b0 ;
            m_bram.cread  <= cvalid ? cread  : 1'b0 ;
            m_bram.caddr  <= cvalid ? caddr  : 'x   ; 
            m_bram.clast  <= cvalid ? clast  : 'x   ; 
            m_bram.cstrb  <= cvalid ? cstrb  : '0   ;
            m_bram.cdata  <= cvalid ? cdata  : 'x   ; 
            m_bram.cvalid <= cvalid ;
        end
    end
    assign cready = !m_bram.cvalid || m_bram.cready;


    // response
    typedef struct packed {
        id_t        id      ;
        logic       last    ;
        data_t      data    ;
    } res_t;

    res_t       rfifo_s_data;
    res_t       rfifo_m_data;
    logic       rfifo_m_valid;
    logic       rfifo_m_ready;
    res_t       res_data;
    assign rfifo_s_data = '{
                id    : m_bram.rid      ,
                last  : m_bram.rlast    ,
                data  : m_bram.rdata    
            };

    jelly3_stream_fifo
            #(
                .ASYNC          (ASYNC              ),
                .PTR_BITS       ((ASYNC && RFIFO_PTR_BITS == 0) ? 1 : RFIFO_PTR_BITS),
                .DATA_BITS      ($bits(res_t)       ),
                .data_t         (res_t              ),
                .RAM_TYPE       (RFIFO_RAM_TYPE     ),
                .DOUT_REG       (1'b0               ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_res
            (
                .s_reset        (m_bram.reset       ),
                .s_clk          (m_bram.clk         ),
                .s_cke          (m_bram.cke         ),
                .s_data         (rfifo_s_data       ),
                .s_valid        (m_bram.rvalid      ),
                .s_ready        (m_bram.rready      ),
                .s_free_size    (                   ),

                .m_reset        (s_bram.reset       ),
                .m_clk          (s_bram.clk         ),
                .m_cke          (s_bram.cke         ),
                .m_data         (rfifo_m_data       ),
                .m_valid        (rfifo_m_valid      ),
                .m_ready        (rfifo_m_ready      ),
                .m_data_size    (                   )
            );

    // 出力 FF (FIFO を使う場合のみ)
    jelly3_stream_ff
            #(
                .DATA_BITS      ($bits(res_t)       ),
                .data_t         (res_t              ),
                .S_REG          (ASYNC || RFIFO_PTR_BITS > 0),
                .M_REG          (ASYNC || RFIFO_PTR_BITS > 0)
            )
        u_stream_ff_res
            (
                .reset          (s_bram.reset       ),
                .clk            (s_bram.clk         ),
                .cke            (s_bram.cke         ),

                .s_data         (rfifo_m_data       ),
                .s_valid        (rfifo_m_valid      ),
                .s_ready        (rfifo_m_ready      ),

                .m_data         (res_data           ),
                .m_valid        (s_bram.rvalid      ),
                .m_ready        (s_bram.rready      )
            );

    assign s_bram.rid   = res_data.id   ;
    assign s_bram.rlast = res_data.last ;
    assign s_bram.rdata = res_data.data ;

    initial begin
        if ( s_bram.ADDR_BITS != m_bram.ADDR_BITS ) begin
            $error("ERROR: ADDR_BITS of s_bram and m_bram must be same");
        end
        if ( s_bram.DATA_BITS != m_bram.DATA_BITS ) begin
            $error("ERROR: DATA_BITS of s_bram and m_bram must be same");
        end
        if ( s_bram.STRB_BITS != m_bram.STRB_BITS ) begin
            $error("ERROR: DATA_BITS of s_bram and m_bram must be same");
        end
    end

endmodule


`default_nettype wire


// end of file
