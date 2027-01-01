// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2027 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns / 1ps
`default_nettype none


// パラメータ更新の完了通知を受け取る側 (レジスタ側クロックで動作)
//   jelly3_param_update_slave の out_index を受け取り、
//   変化したら out_ack を 1 サイクル出力する
module jelly3_param_update_master
        #(
            parameter   int     INDEX_BITS = 1                          ,
            parameter   type    index_t    = logic [INDEX_BITS-1:0]     ,
            parameter   int     SYNC_FF    = 2                          ,
            parameter           DEVICE     = "RTL"                      ,
            parameter           SIMULATION = "false"                    ,
            parameter           DEBUG      = "false"
        )
        (
            input   var logic       reset       ,
            input   var logic       clk         ,
            input   var logic       cke         ,

            input   var logic       src_clk     ,   // in_index のクロック
            input   var index_t     in_index    ,

            output  var logic       out_ack     ,
            output  var index_t     out_index
        );

    // CDC
    index_t     cdc_index;
    if ( $bits(index_t) == 1 ) begin : cdc_single
        jelly3_cdc_single
                #(
                    .DEST_SYNC_FF   (SYNC_FF        ),
                    .SIM_ASSERT_CHK (0              ),
                    .SRC_INPUT_REG  (0              ),
                    .DEVICE         (DEVICE         ),
                    .SIMULATION     (SIMULATION     ),
                    .DEBUG          (DEBUG          )
                )
            u_cdc_single
                (
                    .src_clk        (src_clk        ),
                    .src_in         (in_index       ),
                    .dest_clk       (clk            ),
                    .dest_out       (cdc_index      )
                );
    end
    else begin : cdc_gray
        // index は 1 ずつ増えるのでグレイコードで渡す
        jelly3_cdc_gray
                #(
                    .DEST_SYNC_FF   (SYNC_FF        ),
                    .WIDTH          ($bits(index_t) ),
                    .DEVICE         (DEVICE         ),
                    .SIMULATION     (SIMULATION     ),
                    .DEBUG          (DEBUG          )
                )
            u_cdc_gray
                (
                    .src_clk        (src_clk        ),
                    .src_in_bin     (in_index       ),
                    .dest_clk       (clk            ),
                    .dest_out_bin   (cdc_index      )
                );
    end

    // 変化検出
    always_ff @(posedge clk) begin
        if ( reset ) begin
            out_index <= '0     ;
            out_ack   <= 1'b0   ;
        end
        else if ( cke ) begin
            out_index <= cdc_index                  ;
            out_ack   <= (out_index != cdc_index)   ;
        end
    end

endmodule


`default_nettype wire


// end of file
