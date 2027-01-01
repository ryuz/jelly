// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//   image processing
//
//                                 Copyright (C) 2008-2018 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns / 1ps
`default_nettype none


// Image Region Rectangular
module jelly3_img_region_rect
        #(
            parameter   int             X_BITS            = 11                       ,
            parameter   type            x_t               = logic [X_BITS-1:0]       ,
            parameter   int             Y_BITS            = 10                       ,
            parameter   type            y_t               = logic [Y_BITS-1:0]       ,
            parameter   bit             BYPASS_SIZE       = 1'b1                     ,
            parameter   int             INDEX_BITS        = 1                        ,
            parameter   type            index_t           = logic [INDEX_BITS-1:0]   ,
            parameter   int             REGADR_BITS       = 8                        ,
            parameter   type            regadr_t          = logic [REGADR_BITS-1:0]  ,
            
            parameter                   CORE_ID           = 32'h527a_2239            ,
            parameter                   CORE_VERSION      = 32'h0003_0000            ,

            parameter   bit     [1:0]   INIT_CTL_CONTROL  = 2'b01                    ,
            parameter   x_t             INIT_PARAM_X      = '0                       ,
            parameter   y_t             INIT_PARAM_Y      = '0                       ,
            parameter   x_t             INIT_PARAM_WIDTH  = '1                       ,
            parameter   y_t             INIT_PARAM_HEIGHT = '1                       
        )
        (
            input   var logic   in_update_req   ,

            jelly3_mat_if.s     s_img           ,
            jelly3_mat_if.m     m_img           ,
            jelly3_mat_if.m     m_img_org       ,
            
            jelly3_axi4l_if.s   s_axi4l         
        );
    
    
    
    // -------------------------------------
    //  registers domain
    // -------------------------------------

    // type
    localparam type axi4l_addr_t = logic [$bits(s_axi4l.awaddr)-1:0];
    localparam type axi4l_data_t = logic [$bits(s_axi4l.wdata)-1:0];
    localparam type axi4l_strb_t = logic [$bits(s_axi4l.wstrb)-1:0];

    // register address offset
    localparam  regadr_t REGADR_CORE_ID       = regadr_t'('h00);
    localparam  regadr_t REGADR_CORE_VERSION  = regadr_t'('h01);
    localparam  regadr_t REGADR_CTL_CONTROL   = regadr_t'('h04);
    localparam  regadr_t REGADR_CTL_STATUS    = regadr_t'('h05);
    localparam  regadr_t REGADR_CTL_INDEX     = regadr_t'('h07);
    localparam  regadr_t REGADR_PARAM_X       = regadr_t'('h10);
    localparam  regadr_t REGADR_PARAM_Y       = regadr_t'('h11);
    localparam  regadr_t REGADR_PARAM_WIDTH   = regadr_t'('h12);
    localparam  regadr_t REGADR_PARAM_HEIGHT  = regadr_t'('h13);
    
    // registers
    logic   [1:0]   reg_ctl_control     ;    // bit[0]:enable, bit[1]:update
    x_t             reg_param_x         ;
    y_t             reg_param_y         ;
    x_t             reg_param_width     ;
    y_t             reg_param_height    ;
    
    // shadow registers(core domain)
    logic   [0:0]   core_ctl_control    ;
    x_t             core_param_x        ;
    y_t             core_param_y        ;
    x_t             core_param_width    ;
    y_t             core_param_height   ;
    
    // handshake with core domain
    index_t         update_index        ;
    logic           update_ack          ;
    index_t         ctl_index           ;
    
    jelly3_param_update_master
            #(
                .INDEX_BITS     ($bits(index_t)     ),
                .index_t        (index_t            )
            )
        u_param_update_master
            (
                .reset          (~s_axi4l.aresetn   ),
                .clk            (s_axi4l.aclk       ),
                .cke            (1'b1               ),
                .src_clk        (s_img.clk          ),
                .in_index       (update_index       ),
                .out_ack        (update_ack         ),
                .out_index      (ctl_index          )
            );
    

    // write mask
    function [s_axi4l.DATA_BITS-1:0] write_mask(
                                        input axi4l_data_t org,
                                        input axi4l_data_t data,
                                        input axi4l_strb_t strb
                                    );
        for ( int i = 0; i < s_axi4l.DATA_BITS; i++ ) begin
            write_mask[i] = strb[i/8] ? data[i] : org[i];
        end
    endfunction
    
    // registers control
    regadr_t  regadr_write;
    regadr_t  regadr_read;
    assign regadr_write = regadr_t'(s_axi4l.awaddr / axi4l_addr_t'($bits(axi4l_strb_t)));
    assign regadr_read  = regadr_t'(s_axi4l.araddr / axi4l_addr_t'($bits(axi4l_strb_t)));

    always_ff @(posedge s_axi4l.aclk) begin
        if ( ~s_axi4l.aresetn ) begin
            reg_ctl_control  <= INIT_CTL_CONTROL    ;
            reg_param_x      <= INIT_PARAM_X        ;
            reg_param_y      <= INIT_PARAM_Y        ;
            reg_param_width  <= INIT_PARAM_WIDTH    ;
            reg_param_height <= INIT_PARAM_HEIGHT   ;

            s_axi4l.bvalid   <= 1'b0    ;
            s_axi4l.rdata    <= 'x      ;
            s_axi4l.rvalid   <= 1'b0    ;
        end
        else begin
            // auto clear
            if ( update_ack ) begin
                reg_ctl_control[1] <= 1'b0;
            end

            // write
            if ( s_axi4l.bready ) begin
                s_axi4l.bvalid <= 0;
            end
            if ( s_axi4l.awvalid && s_axi4l.awready && s_axi4l.wvalid && s_axi4l.wready ) begin
                case ( regadr_write )
                REGADR_CTL_CONTROL  :   reg_ctl_control  <=   2'(write_mask(axi4l_data_t'(reg_ctl_control ), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_X      :   reg_param_x      <= x_t'(write_mask(axi4l_data_t'(reg_param_x     ), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_Y      :   reg_param_y      <= y_t'(write_mask(axi4l_data_t'(reg_param_y     ), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_WIDTH  :   reg_param_width  <= x_t'(write_mask(axi4l_data_t'(reg_param_width ), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_HEIGHT :   reg_param_height <= y_t'(write_mask(axi4l_data_t'(reg_param_height), s_axi4l.wdata, s_axi4l.wstrb));
                default: ;
                endcase
                s_axi4l.bvalid <= 1'b1;
            end

            // read
            if ( s_axi4l.rready ) begin
                s_axi4l.rvalid <= 1'b0;
            end
            if ( s_axi4l.arvalid && s_axi4l.arready ) begin
                case ( regadr_read )
                REGADR_CORE_ID      :   s_axi4l.rdata <= axi4l_data_t'(CORE_ID          );
                REGADR_CORE_VERSION :   s_axi4l.rdata <= axi4l_data_t'(CORE_VERSION     );
                REGADR_CTL_CONTROL  :   s_axi4l.rdata <= axi4l_data_t'(reg_ctl_control  );
                REGADR_CTL_STATUS   :   s_axi4l.rdata <= axi4l_data_t'(core_ctl_control );   // debug use only
                REGADR_CTL_INDEX    :   s_axi4l.rdata <= axi4l_data_t'(ctl_index        );
                REGADR_PARAM_X      :   s_axi4l.rdata <= axi4l_data_t'(reg_param_x      );
                REGADR_PARAM_Y      :   s_axi4l.rdata <= axi4l_data_t'(reg_param_y      );
                REGADR_PARAM_WIDTH  :   s_axi4l.rdata <= axi4l_data_t'(reg_param_width  );
                REGADR_PARAM_HEIGHT :   s_axi4l.rdata <= axi4l_data_t'(reg_param_height );
                default:                s_axi4l.rdata <= '0;
                endcase
                s_axi4l.rvalid <= 1'b1;
            end
        end
    end

    assign s_axi4l.awready = (~s_axi4l.bvalid || s_axi4l.bready) && s_axi4l.wvalid;
    assign s_axi4l.wready  = (~s_axi4l.bvalid || s_axi4l.bready) && s_axi4l.awvalid;
    assign s_axi4l.bresp   = '0;
    assign s_axi4l.arready = ~s_axi4l.rvalid || s_axi4l.rready;
    assign s_axi4l.rresp   = '0;
    
    

    // -------------------------------------
    //  core domain
    // -------------------------------------
    
    // handshake with registers domain
    wire    update_trig = (s_img.valid & s_img.row_first & s_img.col_first);
    wire    update_en;
    
    jelly3_param_update_slave
            #(
                .INDEX_BITS     ($bits(index_t)     ),
                .index_t        (index_t            )
            )
        u_param_update_slave
            (
                .reset          (s_img.reset        ),
                .clk            (s_img.clk          ),
                .cke            (s_img.cke          ),
                
                .in_trigger     (update_trig        ),
                .src_clk        (s_axi4l.aclk       ),
                .in_update      (reg_ctl_control[1] ),
                
                .out_update     (update_en          ),
                .out_index      (update_index       )
            );
    
    // wait for frame start to update parameters
    logic       reg_update_req;
    always_ff @(posedge s_img.clk) begin
        if ( s_img.reset ) begin
            reg_update_req   <= 1'b0;
            
            core_ctl_control  <= INIT_CTL_CONTROL[0]    ;
            core_param_x      <= INIT_PARAM_X           ;
            core_param_y      <= INIT_PARAM_Y           ;
            core_param_width  <= INIT_PARAM_WIDTH       ;
            core_param_height <= INIT_PARAM_HEIGHT      ;
        end
        else begin
            if ( in_update_req ) begin
                reg_update_req <= 1'b1;
            end
            
            if ( s_img.cke ) begin
                if ( reg_update_req & update_trig & update_en ) begin
                    reg_update_req     <= 1'b0;
                    
                    core_ctl_control  <= reg_ctl_control[0];
                    core_param_x       <= reg_param_x      ;
                    core_param_y       <= reg_param_y      ;
                    core_param_width   <= reg_param_width  ;
                    core_param_height  <= reg_param_height ;
                end
            end
        end
    end
    
    
    // core
    jelly3_img_region_rect_core
            #(
                .X_BITS         (X_BITS             ),
                .x_t            (x_t                ),
                .Y_BITS         (Y_BITS             ),
                .y_t            (y_t                ),
                .BYPASS_SIZE    (BYPASS_SIZE        )
            )
        u_img_region_rect_core
            (
                .enable         (core_ctl_control[0]),

                .param_x        (core_param_x       ),
                .param_y        (core_param_y       ),
                .param_width    (core_param_width   ),
                .param_height   (core_param_height  ),

                .s_img          (s_img              ),
                .m_img          (m_img              ),
                .m_img_org      (m_img_org          )
            );


    
    // assertion
    initial begin
        sva_m_data_bits : assert ( m_img.DATA_BITS == s_img.DATA_BITS) else $warning("m_img.DATA_BITS != s_img.DATA_BITS");
    end
    always_comb begin
        sva_connect_reset : assert (m_img.reset === s_img.reset);
        sva_connect_clk   : assert (m_img.clk   === s_img.clk);
        sva_connect_cke   : assert (m_img.cke   === s_img.cke);
    end

endmodule


`default_nettype wire


// end of file
