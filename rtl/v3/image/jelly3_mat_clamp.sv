// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//   image processing
//
//                                 Copyright (C) 2008-2024 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns / 1ps
`default_nettype none


module jelly3_mat_clamp
        #(
            parameter   int             CALC_BITS         = 10                      ,
            parameter   type            calc_t            = logic [CALC_BITS-1:0]   ,
            parameter   int             INDEX_BITS        = 1                       ,
            parameter   type            index_t           = logic [INDEX_BITS-1:0]  ,
            parameter   int             REGADR_BITS       = 8                       ,
            parameter   type            regadr_t          = logic [REGADR_BITS-1:0] ,
            parameter                   CORE_ID           = 32'h527a_2842           ,
            parameter                   CORE_VERSION      = 32'h0001_0000           ,
            parameter   bit     [1:0]   INIT_CTL_CONTROL  = 2'b01                   ,
            parameter   bit             INIT_PARAM_INV    = 1'b0                    ,
            parameter   bit             INIT_PARAM_ZERO   = 1'b0                    ,
            parameter   calc_t          INIT_PARAM_MIN    = '0                      ,
            parameter   calc_t          INIT_PARAM_MAX    = '1                      
        )
        (
            input   var logic   in_update_req   ,

            jelly3_mat_if.s     s_mat       ,
            jelly3_mat_if.m     m_mat       ,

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
    localparam  regadr_t REGADR_CORE_ID         = regadr_t'('h00);
    localparam  regadr_t REGADR_CORE_VERSION    = regadr_t'('h01);
    localparam  regadr_t REGADR_CTL_CONTROL     = regadr_t'('h04);
    localparam  regadr_t REGADR_CTL_STATUS      = regadr_t'('h05);
    localparam  regadr_t REGADR_CTL_INDEX       = regadr_t'('h07);
    localparam  regadr_t REGADR_PARAM_INV       = regadr_t'('h10);
    localparam  regadr_t REGADR_PARAM_ZERO      = regadr_t'('h11);
    localparam  regadr_t REGADR_PARAM_MIN       = regadr_t'('h20);
    localparam  regadr_t REGADR_PARAM_MAX       = regadr_t'('h21);
    
    // registers
    logic   [1:0]       reg_ctl_control     ;    // bit[0]:enable, bit[1]:update
    logic               reg_param_inv       ;
    logic               reg_param_zero      ;
    calc_t              reg_param_min       ;
    calc_t              reg_param_max       ;

    // shadow registers(core domain)
    logic   [0:0]       core_ctl_control    ;
    logic               core_param_inv      ;
    logic               core_param_zero     ;
    calc_t              core_param_min      ;
    calc_t              core_param_max      ;

    // handshake with core domain
    index_t         update_index;
    logic           update_ack;
    index_t         ctl_index;
    
    jelly3_param_update_master
            #(
                .INDEX_BITS     ($bits(index_t)),
                .index_t        (index_t       )
            )
        u_param_update_master
            (
                .reset          (~s_axi4l.aresetn   ),
                .clk            (s_axi4l.aclk       ),
                .cke            (1'b1               ),
                .src_clk        (s_mat.clk          ),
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
            reg_ctl_control <= INIT_CTL_CONTROL ;
            reg_param_inv   <= INIT_PARAM_INV   ;
            reg_param_zero  <= INIT_PARAM_ZERO  ;
            reg_param_min   <= INIT_PARAM_MIN   ;
            reg_param_max   <= INIT_PARAM_MAX   ;

            s_axi4l.bvalid <= 1'b0  ;
            s_axi4l.rdata  <= 'x    ;
            s_axi4l.rvalid <= 1'b0  ;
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
                REGADR_CTL_CONTROL:   reg_ctl_control <=      2'(write_mask(axi4l_data_t'(reg_ctl_control), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_INV:     reg_param_inv   <=      1'(write_mask(axi4l_data_t'(reg_param_inv  ), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_ZERO:    reg_param_zero  <=      1'(write_mask(axi4l_data_t'(reg_param_zero ), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_MIN:     reg_param_min   <= calc_t'(write_mask(axi4l_data_t'(reg_param_min  ), s_axi4l.wdata, s_axi4l.wstrb));
                REGADR_PARAM_MAX:     reg_param_max   <= calc_t'(write_mask(axi4l_data_t'(reg_param_max  ), s_axi4l.wdata, s_axi4l.wstrb));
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
                REGADR_CORE_ID:        s_axi4l.rdata <= axi4l_data_t'(CORE_ID            );
                REGADR_CORE_VERSION:   s_axi4l.rdata <= axi4l_data_t'(CORE_VERSION       );
                REGADR_CTL_CONTROL:    s_axi4l.rdata <= axi4l_data_t'(reg_ctl_control    );
                REGADR_CTL_STATUS:     s_axi4l.rdata <= axi4l_data_t'(core_ctl_control   );   // debug use only
                REGADR_CTL_INDEX:      s_axi4l.rdata <= axi4l_data_t'(ctl_index          );
                REGADR_PARAM_INV:      s_axi4l.rdata <= axi4l_data_t'(reg_param_inv      );
                REGADR_PARAM_ZERO:     s_axi4l.rdata <= axi4l_data_t'(reg_param_zero     );
                REGADR_PARAM_MIN:      s_axi4l.rdata <= axi4l_data_t'(reg_param_min      );
                REGADR_PARAM_MAX:      s_axi4l.rdata <= axi4l_data_t'(reg_param_max      );
                default:               s_axi4l.rdata <= '0;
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
    logic   update_trig;
    logic   update_en;
    assign  update_trig = (s_mat.valid & s_mat.row_first & s_mat.col_first);
    
    jelly3_param_update_slave
            #(
                .INDEX_BITS     ($bits(index_t)),
                .index_t        (index_t       )
            )
        u_param_update_slave
            (
                .reset          (s_mat.reset),
                .clk            (s_mat.clk  ),
                .cke            (s_mat.cke  ),
                
                .in_trigger     (update_trig        ),
                .src_clk        (s_axi4l.aclk       ),
                .in_update      (reg_ctl_control[1] ),
                
                .out_update     (update_en      ),
                .out_index      (update_index   )
            );
    
    // wait for frame start to update parameters
    logic       reg_update_req;
    always_ff @(posedge s_mat.clk) begin
        if ( s_mat.reset ) begin
            reg_update_req   <= 1'b0;
            
            core_ctl_control  <= INIT_CTL_CONTROL[0];
            core_param_min    <= INIT_PARAM_MIN     ;
            core_param_max    <= INIT_PARAM_MAX     ;
        end
        else begin
            if ( in_update_req ) begin
                reg_update_req <= 1'b1;
            end
            
            if ( s_mat.cke ) begin
                if ( reg_update_req & update_trig & update_en ) begin
                    reg_update_req     <= 1'b0;
                    
                    core_ctl_control  <= reg_ctl_control[0] ;
                    core_param_inv    <= reg_param_inv       ;
                    core_param_zero   <= reg_param_zero      ;
                    core_param_min    <= reg_param_min      ;
                    core_param_max    <= reg_param_max      ;
                end
            end
        end
    end

    // core
    jelly3_mat_clamp_core
            #(
                .CALC_BITS  ($bits(calc_t)      ),
                .calc_t     (calc_t             )
            )
        u_mat_clamp_core
            (
                .enable     (core_ctl_control   ),
                .inv        (core_param_inv     ),
                .zero       (core_param_zero    ),
                .min_value  (core_param_min     ),
                .max_value  (core_param_max     ),
                .s_mat      (s_mat              ),
                .m_mat      (m_mat              )
            );

endmodule


`default_nettype wire


// end of file
