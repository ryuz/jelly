`timescale 1ns / 1ps
`default_nettype none


module tb_main
        (
            input   var logic   reset   ,
            input   var logic   clk
        );

    // -----------------------------
    //  target
    // -----------------------------

    parameter   bit     RAND_BUSY         = 1                                       ;

    localparam  int     DATA0_BITS        = 8                                       ;
    localparam  type    data0_t           = logic [DATA0_BITS-1:0]                  ;
    localparam  int     DATA1_BITS        = 4                                       ;
    localparam  type    data1_t           = logic [DATA1_BITS-1:0]                  ;
    localparam  int     PRODUCT_BITS      = DATA0_BITS + DATA1_BITS                 ;
    localparam  type    product_t         = logic [PRODUCT_BITS-1:0]                ;

    // user で期待値を搬送
    localparam  int     USER_BITS         = PRODUCT_BITS                            ;
    localparam  type    user_t            = logic [USER_BITS-1:0]                   ;

    logic       cke = 1'b1;
    always_ff @(posedge clk) begin
        cke <= RAND_BUSY ? 1'($urandom) : 1'b1;
    end

    logic       s_signed0   ;
    logic       s_signed1   ;
    user_t      s_user      ;
    data0_t     s_data0     ;
    data1_t     s_data1     ;
    logic       s_valid     ;
    logic       s_ready     ;

    user_t      m_user      ;
    product_t   m_data      ;
    logic       m_valid     ;
    logic       m_ready     ;

    jelly3_integer_multiplier
            #(
                .USER_BITS          (USER_BITS          ),
                .user_t             (user_t             ),
                .DATA0_BITS         (DATA0_BITS         ),
                .data0_t            (data0_t            ),
                .DATA1_BITS         (DATA1_BITS         ),
                .data1_t            (data1_t            ),
                .PRODUCT_BITS       (PRODUCT_BITS       ),
                .product_t          (product_t          )
            )
        u_integer_multiplier
            (
                .reset          ,
                .clk            ,
                .cke            ,

                .s_user         ,
                .s_signed0      ,
                .s_signed1      ,
                .s_data0        ,
                .s_data1        ,
                .s_valid        ,
                .s_ready        ,

                .m_user         ,
                .m_data         ,
                .m_valid        ,
                .m_ready        
            );


    // -----------------------------
    //  stimulus
    // -----------------------------

    // {signed0, signed1, data1, data0} の全組合せ
    localparam  type    count_t = logic [2 + DATA1_BITS + DATA0_BITS - 1:0];
    localparam  int     TOTAL   = 4 * (1 << DATA1_BITS) * (1 << DATA0_BITS);

    count_t     count       ;
    logic       s_end       ;
    assign s_signed0 = count[DATA0_BITS + DATA1_BITS + 1];
    assign s_signed1 = count[DATA0_BITS + DATA1_BITS    ];
    assign s_data0   = count[0             +: DATA0_BITS];
    assign s_data1   = count[DATA0_BITS    +: DATA1_BITS];

    always_ff @(posedge clk) begin
        if ( reset ) begin
            count   <= '0;
            s_valid <= 1'b0;
            s_end   <= 1'b0;
        end
        else if ( cke ) begin
            if ( !s_valid || s_ready ) begin
                s_valid <= !s_end && (RAND_BUSY ? 1'($urandom) : 1'b1);
            end
            if ( s_valid && s_ready ) begin
                if ( count == '1 ) begin
                    s_end   <= 1'b1;
                    s_valid <= 1'b0;
                end
                else begin
                    count <= count + 1'b1;
                end
            end
        end
    end

    always_ff @(posedge clk) begin
        m_ready <= RAND_BUSY ? 1'($urandom) : 1'b1;
    end

    // 期待値
    int     exp_data0, exp_data1;
    always_comb begin
        if ( s_signed0 ) begin
            exp_data0 = int'(signed'(s_data0));
        end
        else begin
            exp_data0 = int'({1'b0, s_data0});
        end
        if ( s_signed1 ) begin
            exp_data1 = int'(signed'(s_data1));
        end
        else begin
            exp_data1 = int'({1'b0, s_data1});
        end
    end
    assign s_user = product_t'(exp_data0 * exp_data1);


    // -----------------------------
    //  checker
    // -----------------------------

    product_t   exp_product;
    assign exp_product = m_user;

    int     ok_count = 0;
    always_ff @(posedge clk) begin
        if ( !reset && cke && m_valid && m_ready ) begin
            if ( m_data !== exp_product ) begin
                $error("error! p=%h (exp:%h)", m_data, exp_product);
            end
            else begin
                ok_count <= ok_count + 1;
                if ( ok_count + 1 >= TOTAL ) begin
                    $display("ALL-OK");
                    $finish();
                end
            end
        end
    end

endmodule


`default_nettype wire


// end of file
