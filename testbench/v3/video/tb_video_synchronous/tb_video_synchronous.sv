
`timescale 1ns / 1ps
`default_nettype none


module tb_video_synchronous();
    
    initial begin
        $dumpfile("tb_video_synchronous.vcd");
        $dumpvars(0, tb_video_synchronous);
    
    #100000
        $finish;
    end
    

    // -----------------------------
    //  reset & clock
    // -----------------------------

    localparam RATE  = 10.0;

    logic   reset = 1'b1;
    initial #(RATE*100)  reset = 1'b0;

    logic   clk = 1'b1;
    initial forever #(RATE/2.0)  clk = ~clk;

    int  cycle = 0;
    always_ff @(posedge clk) begin
        cycle <= cycle + 1;
    end


    parameter   int     N              = 2                          ;
    parameter   int     WAIT_TIME_BITS = 10                         ;
    parameter   type    wait_time_t    = logic [WAIT_TIME_BITS-1:0] ;
    parameter   int     SYNC_TIME_BITS = 8                          ;
    parameter   type    sync_time_t    = logic [SYNC_TIME_BITS-1:0] ;


    jelly3_axi4s_if
            #(
                .DATA_BITS  (8          )
            )
        axi4s_src [N]
            (
                .aresetn    (~reset     ),
                .aclk       (clk        ),
                .aclken     (1'b1       )
            );

    jelly3_axi4s_if
            #(
                .DATA_BITS  (8          )
            )
        axi4s_fifo [N]
            (
                .aresetn    (~reset     ),
                .aclk       (clk        ),
                .aclken     (1'b1       )
            );
    
    logic   [N-1:0]         enable;
    logic   [N-1:0][31:0]   out_x ;
    logic   [N-1:0][31:0]   out_y ;
    logic   [N-1:0][31:0]   out_f ;
    for (genvar i = 0; i < N; i++) begin
        jelly3_model_axi4s_m
                #(
                    .COMPONENTS     (1              ),
                    .DATA_BITS      (8              ),
                    .IMG_WIDTH      (64             ),
                    .IMG_HEIGHT     (16             ),
                    .H_BLANK        (8              ),
                    .V_BLANK        (2              ),
                    .BUSY_RATE      (2              ),
                    .RANDOM_SEED    (123+i          ),
                    .ENDIAN         (0              )
                )
            u_model_axi4s_m
                (
                    .enable         (enable[i]      ),
                    .busy           (               ),

                    .m_axi4s        (axi4s_src[i]   ),
                    .out_x          (out_x[i]),
                    .out_y          (out_y[i]),
                    .out_f          (out_f[i])
                );

        jelly3_axi4s_fifo
                #(
                    .ASYNC          (0              ),
                    .PTR_BITS       (6              )
                )
            u_axi4s_fifo
                (
                    .s_axi4s        (axi4s_src[i]   ),
                    .m_axi4s        (axi4s_fifo[i]  ),
                    .s_free_size    (               ),
                    .m_data_size    (               )
                );
    end

    assign enable[0] = (cycle > 1000);
    assign enable[1] = (out_f[0] > 1) && (cycle < 8000);


    jelly3_axi4s_if
            #(
                .DATA_BITS  (8*2        )
            )
        axi4s_dst
            (
                .aresetn    (~reset     ),
                .aclk       (clk        ),
                .aclken     (1'b1       )
            );

    jelly3_video_synchronous
            #(
                .N              (N              ),
                .WAIT_TIME_BITS (WAIT_TIME_BITS ),
                .wait_time_t    (wait_time_t    ),
                .SYNC_TIME_BITS (SYNC_TIME_BITS ),
                .sync_time_t    (sync_time_t    )
            )
        u_video_synchronous
            (
                .s_axi4s        (axi4s_fifo     ),
                .m_axi4s        (axi4s_dst      ),
                .wait_time      (64             ),
                .sync_time      (8              )
            );
    
    always_ff @(posedge clk) begin
        if ( reset ) begin
            axi4s_dst.tready <= 1'b0;
        end
        else begin
            axi4s_dst.tready <= ($random() % 100 != 0);
        end
    end

    int     fp;
    initial begin
        fp = $fopen("output_log.txt", "w");
    end
    always_ff @(posedge clk) begin
        if ( !reset ) begin
            if ( axi4s_dst.tvalid && axi4s_dst.tready ) begin
                $fwrite(fp, "tdata=%0h tuser=%0h tlast=%0h\n", axi4s_dst.tdata, axi4s_dst.tuser, axi4s_dst.tlast);
            end
        end
    end

endmodule


`default_nettype wire


// end of file
