// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2027 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns / 1ps
`default_nettype none


// パラメータ更新を反映する側 (処理側クロックで動作)
//   in_update (レジスタ側クロック) を同期化して out_update を出力し、
//   out_update 中の in_trigger で out_index を進める
module jelly3_param_update_slave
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

            input   var logic       in_trigger  ,
            input   var logic       src_clk     ,   // in_update のクロック
            input   var logic       in_update   ,

            output  var logic       out_update  ,
            output  var index_t     out_index
        );

    // CDC
    logic   cdc_update;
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
                .src_in         (in_update      ),
                .dest_clk       (clk            ),
                .dest_out       (cdc_update     )
            );

    always_ff @(posedge clk) begin
        if ( reset ) begin
            out_update <= 1'b0;
        end
        else begin
            out_update <= cdc_update;
        end
    end

    // index
    always_ff @(posedge clk) begin
        if ( reset ) begin
            out_index <= '0;
        end
        else if ( cke ) begin
            if ( out_update && in_trigger ) begin
                out_index <= out_index + 1'b1;
            end
        end
    end

endmodule


`default_nettype wire


// end of file
