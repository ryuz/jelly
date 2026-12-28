
`timescale 1ns / 1ps
`default_nettype none


module tb_top();

    initial begin
        $dumpfile("tb_top.vcd");
        $dumpvars(0, tb_top);
    end

    logic   [1:0]   done;

    tb_main #(.ASYNC(0), .UART_RATE(10.0)) u_tb_sync  (.done(done[0]));
    tb_main #(.ASYNC(1), .UART_RATE( 7.4)) u_tb_async (.done(done[1]));

    initial begin
        wait ( done == 2'b11 );
        $display("tb_uart : finish (errors = %0d)", u_tb_sync.errors + u_tb_async.errors);
        if ( u_tb_sync.errors + u_tb_async.errors != 0 ) begin
            $fatal(1, "tb_uart : FAILED");
        end
        $finish;
    end

    initial begin
        #20ms;
        $fatal(1, "tb_uart : TIMEOUT");
    end

endmodule


`default_nettype wire


// end of file
