// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// データを持たない FIFO 的なカウンタ
//  s_valid のパルス回数だけを m 側に伝え, m_valid/m_ready で 1 回ずつ取り出す
//  (s 側は back pressure を持たないので CAPACITY_BITS は溢れない大きさとすること)
module jelly3_signal_transfer
        #(
            parameter   bit     ASYNC         = 1                         ,
            parameter   int     CAPACITY_BITS = 8                         ,
            parameter   type    capacity_t    = logic [CAPACITY_BITS-1:0]
        )
        (
            input   var logic   s_reset ,
            input   var logic   s_clk   ,
            input   var logic   s_cke   ,
            input   var logic   s_valid ,

            input   var logic   m_reset ,
            input   var logic   m_clk   ,
            input   var logic   m_cke   ,
            output  var logic   m_valid ,
            input   var logic   m_ready
        );

    // 回数を m 側へ
    capacity_t  issue_size  ;
    logic   issue_valid ;

    jelly3_capacity_async
            #(
                .ASYNC                  (ASYNC          ),
                .CAPACITY_BITS          ($bits(capacity_t)  ),
                .capacity_t             (capacity_t         ),
                .REQUEST_BITS           (1                  ),
                .ISSUE_BITS             ($bits(capacity_t)  ),
                .issue_t                (capacity_t         ),
                .REQUEST_SIZE_OFFSET    (1'b1           ),
                .ISSUE_SIZE_OFFSET      (1'b0           )
            )
        u_capacity_async
            (
                .s_reset                (s_reset        ),
                .s_clk                  (s_clk          ),
                .s_cke                  (s_cke          ),
                .s_request_size         (1'b0           ),
                .s_request_valid        (s_valid        ),
                .s_queued_request       (               ),

                .m_reset                (m_reset        ),
                .m_clk                  (m_clk          ),
                .m_cke                  (m_cke          ),
                .m_issue_size           (issue_size     ),
                .m_issue_valid          (issue_valid    ),
                .m_issue_ready          (1'b1           ),
                .m_queued_request       (               )
            );

    // m 側で 1 回ずつ払い出す
    capacity_t  reg_count;
    always_ff @(posedge m_clk) begin
        if ( m_reset ) begin
            reg_count <= '0;
        end
        else if ( m_cke ) begin
            reg_count <= reg_count
                        + (issue_valid         ? issue_size : '0)
                        - capacity_t'(m_valid && m_ready);
        end
    end

    assign m_valid = (reg_count != '0);

endmodule


`default_nettype wire


// end of file
