// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


module jelly3_jfive_execution
        #(
            parameter   int                     XLEN           = 32                                                     ,
            parameter   int                     THREADS        = 4                                                      ,
            parameter   int                     ID_BITS        = THREADS > 1 ? $clog2(THREADS) : 1                      ,
            parameter   type                    id_t           = logic         [ID_BITS-1:0]                            ,
            parameter   int                     PHASE_BITS     = 1                                                      ,
            parameter   type                    phase_t        = logic         [PHASE_BITS-1:0]                         ,
            parameter   int                     PC_BITS        = 32                                                     ,
            parameter   type                    pc_t           = logic         [PC_BITS-1:0]                            ,
            parameter   int                     INSTR_BITS     = 32                                                     ,
            parameter   type                    instr_t        = logic         [INSTR_BITS-1:0]                         ,
            parameter   type                    ridx_t         = logic         [4:0]                                    ,
            parameter   type                    rval_t         = logic signed  [XLEN-1:0]                               ,
            parameter   int                     SHAMT_BITS     = $clog2(XLEN)                                           ,
            parameter   type                    shamt_t        = logic         [$clog2(XLEN)-1:0]                       ,
            parameter   int                     ADDR_BITS      = $bits(rval_t)                                          ,
            parameter   type                    addr_t         = logic         [ADDR_BITS-1:0]                          ,
            parameter   int                     DATA_BITS      = $bits(rval_t)                                          ,
            parameter   type                    data_t         = logic         [DATA_BITS-1:0]                          ,
            parameter   int                     STRB_BITS      = $bits(data_t) / 8                                      ,
            parameter   type                    strb_t         = logic         [STRB_BITS-1:0]                          ,
            parameter   type                    size_t         = logic         [1:0]                                    ,
            parameter   int                     LS_UNITS       = 2                                                      ,
            parameter   rval_t  [LS_UNITS-1:0]  LS_ADDRS_LO    = '{32'h8000_0000, 32'h0000_0000}                        ,
            parameter   rval_t  [LS_UNITS-1:0]  LS_ADDRS_HI    = '{32'hffff_ffff, 32'h7fff_ffff}                        ,
            parameter   int                     LOAD_QUES      = 2                                                      ,
            parameter   bit                     ENABLE_MUL     = 0                                                      ,
            parameter   bit                     MUL_ITERATIVE  = 0                                                      ,
            parameter   bit                     ENABLE_DIV     = 0                                                      ,
            parameter   int                     BUSY_RDS       = 3 + LS_UNITS * (LOAD_QUES + 1)
                                                                 + (ENABLE_MUL && MUL_ITERATIVE ? 1 : 0)
                                                                 + (ENABLE_DIV ? 1 : 0)                                 ,
            parameter   bit                     RAW_HAZARD     = 1'b1                                                   ,
            parameter   bit                     WAW_HAZARD     = 1'b1                                                   ,
            parameter                           DEVICE         = "RTL"                                                  ,
            parameter                           SIMULATION     = "false"                                                ,
            parameter                           DEBUG          = "false"                                                
        )
        (
            input   var logic                   reset               ,
            input   var logic                   clk                 ,
            input   var logic                   cke                 ,

            // executions
            output  var id_t    [BUSY_RDS-1:0]  busy_id             ,
            output  var logic   [BUSY_RDS-1:0]  busy_rd_en          ,
            output  var ridx_t  [BUSY_RDS-1:0]  busy_rd_idx         ,

            // branch
            output  var id_t                    branch_id           ,
            output  var pc_t                    branch_pc           ,
            output  var pc_t                    branch_old_pc       ,
            output  var instr_t                 branch_instr        ,
            output  var logic                   branch_valid        ,

            // write-back
            output  var id_t                    wb_id               ,
            output  var pc_t                    wb_pc               ,
            output  var instr_t                 wb_instr            ,
            output  var logic                   wb_rd_en            ,
            output  var ridx_t                  wb_rd_idx           ,
            output  var rval_t                  wb_rd_val           ,

            // data bus
            output  var addr_t  [LS_UNITS-1:0]  dbus_aaddr          ,
            output  var logic   [LS_UNITS-1:0]  dbus_awrite         ,
            output  var logic   [LS_UNITS-1:0]  dbus_aread          ,
            output  var logic   [LS_UNITS-1:0]  dbus_avalid         ,
            input   var logic   [LS_UNITS-1:0]  dbus_aready         ,
            output  var strb_t  [LS_UNITS-1:0]  dbus_wstrb          ,
            output  var data_t  [LS_UNITS-1:0]  dbus_wdata          ,
            output  var logic   [LS_UNITS-1:0]  dbus_wvalid         ,
            input   var logic   [LS_UNITS-1:0]  dbus_wready         ,
            input   var data_t  [LS_UNITS-1:0]  dbus_rdata          ,
            input   var logic   [LS_UNITS-1:0]  dbus_rvalid         ,
            output  var logic   [LS_UNITS-1:0]  dbus_rready         ,

            // input
            input   var id_t                    s_id                ,
            input   var phase_t                 s_phase             ,
            input   var pc_t                    s_pc                ,
            input   var instr_t                 s_instr             ,
            input   var logic                   s_rd_en             ,
            input   var ridx_t                  s_rd_idx            ,
            input   var rval_t                  s_rd_val            ,
            input   var logic                   s_rs1_en            ,
            input   var ridx_t                  s_rs1_idx           ,
            input   var rval_t                  s_rs1_val           ,
            input   var logic                   s_rs2_en            ,
            input   var ridx_t                  s_rs2_idx           ,
            input   var rval_t                  s_rs2_val           ,
            input   var logic                   s_offset            ,
            input   var logic                   s_adder             ,
            input   var logic                   s_slt               ,
            input   var logic                   s_logical           ,
            input   var logic                   s_shifter           ,
            input   var logic                   s_mul               ,
            input   var logic                   s_div               ,
            input   var logic                   s_load              ,
            input   var logic                   s_store             ,
            input   var logic                   s_branch            ,
            input   var logic                   s_csr               ,
            input   var logic                   s_adder_sub         ,
            input   var logic                   s_adder_imm_en      ,
            input   var rval_t                  s_adder_imm_val     ,
            input   var logic                   s_slt_unsigned      ,
            input   var logic   [1:0]           s_logical_mode      ,
            input   var logic                   s_logical_imm_en    ,
            input   var rval_t                  s_logical_imm_val   ,
            input   var logic                   s_shifter_arithmetic,
            input   var logic                   s_shifter_left      ,
            input   var logic                   s_shifter_imm_en    ,
            input   var shamt_t                 s_shifter_imm_val   ,
            input   var logic                   s_mul_hi            ,
            input   var logic                   s_mul_rs1_u         ,
            input   var logic                   s_mul_rs2_u         ,
            input   var logic                   s_div_rem           ,
            input   var logic                   s_div_u             ,
            input   var logic   [2:0]           s_branch_mode       ,
            input   var pc_t                    s_branch_pc         ,
            input   var size_t                  s_mem_size          ,
            input   var logic                   s_mem_unsigned      ,
            input   var logic   [1:0]           s_csr_mode          ,
            input   var logic   [11:0]          s_csr_csr           ,
            input   var logic                   s_csr_imm_en        ,
            input   var rval_t                  s_csr_imm_val       ,
            input   var logic                   s_valid             ,
            output  var logic                   s_ready
        );

    localparam  int     ALIGN_BITS  = $clog2($bits(strb_t))             ;
    localparam  type    align_t     = logic         [ALIGN_BITS-1:0]    ;


    // branch phase table
    phase_t [THREADS-1:0]   phase_table;

    // divider ready
    logic       div_ready               ;

    
    // -----------------------------------------
    //  stage 0
    // -----------------------------------------

    // adder
    logic       st0_adder_msb_c         ;
    logic       st0_adder_carry         ;
    logic       st0_adder_sign          ;
    rval_t      st0_adder_rd_val        ;
    jelly3_jfive_adder
            #(
                .XLEN           (XLEN               ),
                .rval_t         (rval_t             ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_jfive_adder
            (
                .reset          ,
                .clk            ,
                .cke            (cke & s_ready      ),

                .s_sub          (s_adder_sub        ),
                .s_imm_en       (s_adder_imm_en     ),
                .s_imm_val      (s_adder_imm_val    ),
                .s_rs1_val      (s_rs1_val          ),
                .s_rs2_val      (s_rs2_val          ),

                .m_msb_c        (st0_adder_msb_c    ),
                .m_carry        (st0_adder_carry    ),
                .m_sign         (st0_adder_sign     ),
                .m_rd_val       (st0_adder_rd_val   )
            );

    // match
    logic       st0_match_eq    ;
    jelly3_jfive_match
            #(
                .XLEN           (XLEN               ),
                .rval_t         (rval_t             ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_jfive_match
            (
                .reset          ,
                .clk            ,
                .cke            (cke & s_ready      ),

                .s_rs1_val      (s_rs1_val          ),
                .s_rs2_val      (s_rs2_val          ),
                
                .m_eq           (st0_match_eq       )
            );


    // logical
    rval_t      st0_logical_rd_val  ;
    jelly3_jfive_logical
            #(
                .XLEN           (XLEN               ),
                .rval_t         (rval_t             ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )                
            )
        u_jfive_logical
        (
                .reset          ,
                .clk            ,
                .cke            (cke & s_ready      ),
                
                .s_mode         (s_logical_mode     ),
                .s_imm_en       (s_logical_imm_en   ),
                .s_imm_val      (s_logical_imm_val  ),
                .s_rs1_val      (s_rs1_val          ),
                .s_rs2_val      (s_rs2_val          ),

                .m_rd_val       (st0_logical_rd_val )
        );

    // strobe計算
    function automatic strb_t make_strb(input size_t size, input align_t align);
        case ( size )
        2'b00:   return strb_t'('b0001) << (align & ~align_t'('b0000));
        2'b01:   return strb_t'('b0011) << (align & ~align_t'('b0001));
        2'b10:   return strb_t'('b1111) << (align & ~align_t'('b0011));
        default: return '1;
        endcase
    endfunction

    function automatic rval_t make_wdata(input size_t size, input rval_t val);
        case ( size )
        2'b00:   return {($bits(rval_t)/ 8){val[ 7:0]}};
        2'b01:   return {($bits(rval_t)/16){val[15:0]}};
        2'b10:   return {($bits(rval_t)/32){val[31:0]}};
        default: return val;
        endcase
    endfunction


    // control
    id_t                st0_id                  ;
    phase_t             st0_phase               ;
    pc_t                st0_pc                  ;
    instr_t             st0_instr               ;
    logic               st0_rd_en               ;
    logic               st0_rd_en_reg           ;
    ridx_t              st0_rd_idx              ;
    rval_t              st0_rd_val              ;
    logic               st0_rs1_en              ;
    ridx_t              st0_rs1_idx             ;
    rval_t              st0_rs1_val             ;
    logic               st0_rs2_en              ;
    ridx_t              st0_rs2_idx             ;
    rval_t              st0_rs2_val             ;

    logic               st0_offset              ;
    logic               st0_adder               ;
    logic               st0_slt                 ;
    logic               st0_logical             ;
    logic               st0_shifter             ;
    logic               st0_mul                 ;
    logic               st0_div                 ;
    logic               st0_load                ;
    logic               st0_load_reg            ;
    logic               st0_store               ;
    logic               st0_store_reg           ;
    logic               st0_branch              ;
    logic               st0_branch_reg          ;
    logic               st0_branch_valid        ;
    logic               st0_adder_sub           ;
    logic               st0_adder_imm_en        ;
    rval_t              st0_adder_imm_val       ;
    logic               st0_slt_unsigned        ;
    logic   [1:0]       st0_logical_mode        ;
    logic               st0_logical_imm_en      ;
    rval_t              st0_logical_imm_val     ;
    logic               st0_shifter_arithmetic  ;
    logic               st0_shifter_left        ;
    logic               st0_shifter_imm_en      ;
    shamt_t             st0_shifter_imm_val     ;
    logic               st0_mul_hi              ;
    logic               st0_mul_rs1_u           ;
    logic               st0_mul_rs2_u           ;
    logic               st0_div_rem             ;
    logic               st0_div_u               ;
    logic   [2:0]       st0_branch_mode         ;
    pc_t                st0_branch_pc           ;
    size_t              st0_mem_size            ;
    logic               st0_mem_unsigned        ;
    strb_t              st0_mem_wstrb           ;
    rval_t              st0_mem_wdata           ;
    logic               st0_mem_valid           ;
    logic               st0_mem_valid_reg       ;
    logic               st0_csr                 ;
    logic               st0_csr_reg             ;
    logic   [1:0]       st0_csr_mode            ;
    logic   [11:0]      st0_csr_csr             ;
    logic               st0_csr_imm_en          ;
    rval_t              st0_csr_imm_val         ;
    logic               st0_valid_reg           ;
    logic               st0_valid               ;
    logic               st0_ready               ;

    always_ff @(posedge clk) begin
        if ( reset ) begin
            st0_id                  <= 'x       ;
            st0_phase               <= 'x       ;
            st0_pc                  <= 'x       ;
            st0_instr               <= 'x       ;
            st0_rd_en_reg           <=1'b0      ;
            st0_rd_idx              <= 'x       ;
            st0_rd_val              <= 'x       ;
            st0_rs1_en              <= 'x       ;
            st0_rs1_idx             <= 'x       ;
            st0_rs1_val             <= 'x       ;
            st0_rs2_en              <= 'x       ;
            st0_rs2_idx             <= 'x       ;
            st0_rs2_val             <= 'x       ;
            st0_offset              <= 'x       ;
            st0_adder               <= 'x       ;
            st0_slt                 <= 'x       ;
            st0_logical             <= 'x       ;
            st0_shifter             <= 'x       ;
            st0_mul                 <= 'x       ;
            st0_div                 <= 'x       ;
            st0_load_reg            <= 1'b0     ;
            st0_store_reg           <= 1'b0     ;
            st0_branch_reg          <= 1'b0     ;
            st0_csr_reg             <= 1'b0     ;
            st0_adder_sub           <= 'x       ;
            st0_adder_imm_en        <= 'x       ;
            st0_adder_imm_val       <= 'x       ;
            st0_slt_unsigned        <= 'x       ;
            st0_logical_mode        <= 'x       ;
            st0_logical_imm_en      <= 'x       ;
            st0_logical_imm_val     <= 'x       ;
            st0_shifter_arithmetic  <= 'x       ;
            st0_shifter_left        <= 'x       ;
            st0_shifter_imm_en      <= 'x       ;
            st0_shifter_imm_val     <= 'x       ;
            st0_mul_hi              <= 'x       ;
            st0_mul_rs1_u           <= 'x       ;
            st0_mul_rs2_u           <= 'x       ;
            st0_div_rem             <= 'x       ;
            st0_div_u               <= 'x       ;
            st0_branch_mode         <= 'x       ;
            st0_branch_pc           <= 'x       ;
            st0_mem_size            <= 'x       ;
            st0_mem_unsigned        <= 'x       ;
            st0_mem_wstrb           <= '0       ;
            st0_mem_wdata           <= 'x       ;
            st0_mem_valid_reg       <= 1'b0     ;
            st0_csr_mode            <= 'x       ;
            st0_csr_csr             <= 'x       ;
            st0_csr_imm_en          <= 'x       ;
            st0_csr_imm_val         <= 'x       ;
            st0_valid_reg           <= 1'b0     ;
        end
        else if ( cke && s_ready ) begin
            st0_id                  <= s_id                 ;
            st0_phase               <= s_phase              ;
            st0_pc                  <= s_pc                 ;
            st0_instr               <= s_instr              ;
            st0_rd_en_reg           <= s_rd_en   & s_valid  ;
            st0_rd_idx              <= s_rd_idx             ;
            st0_rd_val              <= s_rd_val             ;
            st0_rs1_en              <= s_rs1_en             ;
            st0_rs1_idx             <= s_rs1_idx            ;
            st0_rs1_val             <= s_rs1_val            ;
            st0_rs2_en              <= s_rs2_en             ;
            st0_rs2_idx             <= s_rs2_idx            ;
            st0_rs2_val             <= s_rs2_val            ;
            st0_offset              <= s_offset             ;
            st0_adder               <= s_adder              ;
            st0_slt                 <= s_slt                ;
            st0_logical             <= s_logical            ;
            st0_shifter             <= s_shifter            ;
            st0_mul                 <= s_mul                ;
            st0_div                 <= s_div                ;
            st0_load_reg            <= s_load    & s_valid  ;
            st0_store_reg           <= s_store   & s_valid  ;
            st0_branch_reg          <= s_branch  & s_valid  ;
            st0_csr_reg             <= s_csr     & s_valid  ;
            st0_adder_sub           <= s_adder_sub          ;
            st0_adder_imm_en        <= s_adder_imm_en       ;
            st0_adder_imm_val       <= s_adder_imm_val      ;
            st0_slt_unsigned        <= s_slt_unsigned       ;
            st0_logical_mode        <= s_logical_mode       ;
            st0_logical_imm_en      <= s_logical_imm_en     ;
            st0_logical_imm_val     <= s_logical_imm_val    ;
            st0_shifter_arithmetic  <= s_shifter_arithmetic ;
            st0_shifter_left        <= s_shifter_left       ;
            st0_shifter_imm_en      <= s_shifter_imm_en     ;
            st0_shifter_imm_val     <= s_shifter_imm_val    ;
            st0_mul_hi              <= s_mul_hi             ;
            st0_mul_rs1_u           <= s_mul_rs1_u          ;
            st0_mul_rs2_u           <= s_mul_rs2_u          ;
            st0_div_rem             <= s_div_rem            ;
            st0_div_u               <= s_div_u              ;
            st0_branch_mode         <= s_branch_mode        ;
            st0_branch_pc           <= s_branch_pc          ;
            st0_mem_size            <= s_mem_size           ;
            st0_mem_unsigned        <= s_mem_unsigned       ;
            st0_mem_wstrb           <= s_store ? make_strb (s_mem_size, align_t'(s_rs1_val + s_adder_imm_val)) : '0;
            st0_mem_wdata           <= make_wdata(s_mem_size, s_rs2_val)            ;
            st0_mem_valid_reg       <= (s_load || s_store) && s_valid               ;
            st0_csr_mode            <= s_csr_mode           ;
            st0_csr_csr             <= s_csr_csr            ;
            st0_csr_imm_en          <= s_csr_imm_en         ;
            st0_csr_imm_val         <= s_csr_imm_val        ;
            st0_valid_reg           <= s_valid              ;
        end
    end

    logic       st0_phase_en    ;
    assign st0_phase_en  = (st0_phase == phase_table[st0_id]);

    assign st0_rd_en        = st0_rd_en_reg     && st0_phase_en && st0_valid;
    assign st0_load         = st0_load_reg      && st0_phase_en;
    assign st0_store        = st0_store_reg     && st0_phase_en;
    assign st0_branch       = st0_branch_reg    && st0_phase_en;
    assign st0_mem_valid    = st0_mem_valid_reg && st0_phase_en;
    assign st0_csr          = st0_csr_reg       && st0_phase_en;
    assign st0_valid        = st0_valid_reg     && st0_phase_en;
    assign st0_branch_valid = st0_branch  &&  st0_valid  && st0_ready;

    assign s_ready = !st0_valid || st0_ready;


    // -----------------------------------------
    //  stage 1
    // -----------------------------------------

    // shifter
    rval_t      st1_shifter_rd_val;
    jelly3_jfive_shifter
            #(
                .XLEN           (XLEN                       ),
                .SHAMT_BITS     (SHAMT_BITS                 ),
                .shamt_t        (shamt_t                    ),
                .rval_t         (rval_t                     ),
                .ridx_t         (ridx_t                     ),
                .DEVICE         (DEVICE                     ),
                .SIMULATION     (SIMULATION                 ),
                .DEBUG          (DEBUG                      )
            )
        u_jfive_shifter
            (
                .reset          ,
                .clk            ,
                .cke0           (cke && s_ready             ),
                .cke1           (cke && st0_ready           ),

                .s_arithmetic   (s_shifter_arithmetic       ),
                .s_left         (s_shifter_left             ),
                .s_imm_en       (s_shifter_imm_en           ),
                .s_rs1_val      (s_rs1_val                  ),
                .s_rs2_val      (shamt_t'(s_rs2_val)        ),
                .s_shamt        (s_shifter_imm_val          ),

                .m_rd_val       (st1_shifter_rd_val         )
            );

    // multiplier
    rval_t      st2_mulp_rd_val;
    if ( ENABLE_MUL && !MUL_ITERATIVE ) begin : enable_mulp
        jelly3_jfive_multiplier_pipelined
                #(
                    .XLEN           (XLEN                       ),
                    .rval_t         (rval_t                     ),
                    .DEVICE         (DEVICE                     ),
                    .SIMULATION     (SIMULATION                 ),
                    .DEBUG          (DEBUG                      )
                )
            u_jfive_multiplier_pipelined
                (
                    .reset          ,
                    .clk            ,
                    .cke0           (cke && s_ready             ),
                    .cke1           (cke && st0_ready           ),
                    .cke2           (cke && st1_ready           ),

                    .s_hi           (s_mul_hi                   ),
                    .s_rs1_u        (s_mul_rs1_u                ),
                    .s_rs2_u        (s_mul_rs2_u                ),
                    .s_rs1_val      (s_rs1_val                  ),
                    .s_rs2_val      (s_rs2_val                  ),

                    .m_rd_val       (st2_mulp_rd_val            )
                );
    end
    else begin : disable_mulp
        assign st2_mulp_rd_val = '0;
    end
        // Iterative multiplier
    logic       muli_ready          ;
    id_t        multiplier_id       ;
    pc_t        multiplier_pc       ;
    instr_t     multiplier_instr    ;
    logic       multiplier_rd_en    ;
    ridx_t      multiplier_rd_idx   ;
    rval_t      multiplier_rd_val   ;
    logic       multiplier_valid    ;
    logic       multiplier_ready    ;
    id_t        multiplier_busy_id  ;
    logic       multiplier_busy_en  ;
    ridx_t      multiplier_busy_idx ;
    if ( ENABLE_MUL && MUL_ITERATIVE ) begin : enable_muli
        jelly3_jfive_multiplier_iterative
                #(
                    .XLEN           (XLEN                   ),
                    .ID_BITS        (ID_BITS                ),
                    .id_t           (id_t                   ),
                    .pc_t           (pc_t                   ),
                    .instr_t        (instr_t                ),
                    .ridx_t         (ridx_t                 ),
                    .rval_t         (rval_t                 ),
                    .DEVICE         (DEVICE                 ),
                    .SIMULATION     (SIMULATION             ),
                    .DEBUG          (DEBUG                  )
                )
            u_jfive_multiplier_iterative
                (
                    .reset          (reset                  ),
                    .clk            (clk                    ),
                    .cke            (cke                    ),

                    .busy_id        (multiplier_busy_id     ),
                    .busy_rd_en     (multiplier_busy_en     ),
                    .busy_rd_idx    (multiplier_busy_idx    ),
                    
                    .s_id           (st0_id                 ),
                    .s_pc           (st0_pc                 ),
                    .s_instr        (st0_instr              ),
                    .s_hi           (st0_mul_hi             ),
                    .s_rs1_u        (st0_mul_rs1_u          ),
                    .s_rs2_u        (st0_mul_rs2_u          ),
                    .s_rs1_val      (st0_rs1_val            ),
                    .s_rs2_val      (st0_rs2_val            ),
                    .s_rd_en        (st0_rd_en              ),
                    .s_rd_idx       (st0_rd_idx             ),
                    .s_valid        (st0_valid && st0_mul && st0_ready),
                    .s_ready        (muli_ready             ),

                    .m_id           (multiplier_id          ),
                    .m_pc           (multiplier_pc          ),
                    .m_instr        (multiplier_instr       ),
                    .m_rd_en        (multiplier_rd_en       ),
                    .m_rd_idx       (multiplier_rd_idx      ),
                    .m_rd_val       (multiplier_rd_val      ),
                    .m_valid        (multiplier_valid       ),
                    .m_ready        (multiplier_ready       )
                );
    end
    else begin : disable_muli
        assign muli_ready          = 1'b1  ;
        assign multiplier_id       = 'x    ;
        assign multiplier_pc       = 'x    ;
        assign multiplier_instr    = 'x    ;
        assign multiplier_rd_en    = 'x    ;
        assign multiplier_rd_idx   = 'x    ;
        assign multiplier_rd_val   = 'x    ;
        assign multiplier_valid    = 1'b0  ;
        assign multiplier_busy_id  = 'x    ;
        assign multiplier_busy_en  = 'x    ;
        assign multiplier_busy_idx = 'x    ;
    end


    // divider
    id_t        divider_id          ;
    pc_t        divider_pc          ;
    instr_t     divider_instr       ;
    logic       divider_rd_en       ;
    ridx_t      divider_rd_idx      ;
    rval_t      divider_rd_val      ;
    logic       divider_valid       ;
    logic       divider_ready       ;
    id_t        divider_busy_id     ;
    logic       divider_busy_en     ;
    ridx_t      divider_busy_idx    ;
    if ( ENABLE_DIV ) begin : enable_div
        jelly3_jfive_divider
                #(
                    .XLEN           (XLEN                   ),
                    .ID_BITS        (ID_BITS                ),
                    .id_t           (id_t                   ),
                    .pc_t           (pc_t                   ),
                    .instr_t        (instr_t                ),
                    .ridx_t         (ridx_t                 ),
                    .rval_t         (rval_t                 ),
                    .DEVICE         (DEVICE                 ),
                    .SIMULATION     (SIMULATION             ),
                    .DEBUG          (DEBUG                  )
                )
            u_jfive_divider
                (
                    .reset          (reset                  ),
                    .clk            (clk                    ),
                    .cke            (cke                    ),

                    .busy_id        (divider_busy_id        ),
                    .busy_rd_en     (divider_busy_en        ),
                    .busy_rd_idx    (divider_busy_idx       ),
                    
                    .s_id           (st0_id                 ),
                    .s_pc           (st0_pc                 ),
                    .s_instr        (st0_instr              ),
                    .s_rem          (st0_div_rem            ),
                    .s_unsigned     (st0_div_u              ),
                    .s_rs1_val      (st0_rs1_val            ),
                    .s_rs2_val      (st0_rs2_val            ),
                    .s_rd_en        (st0_rd_en              ),
                    .s_rd_idx       (st0_rd_idx             ),
                    .s_valid        (st0_valid && st0_div && st0_ready),
                    .s_ready        (div_ready              ),

                    .m_id           (divider_id             ),
                    .m_pc           (divider_pc             ),
                    .m_instr        (divider_instr          ),
                    .m_rd_en        (divider_rd_en          ),
                    .m_rd_idx       (divider_rd_idx         ),
                    .m_rd_val       (divider_rd_val         ),
                    .m_valid        (divider_valid          ),
                    .m_ready        (divider_ready          )
                );
    end
    else begin : disable_div
        assign div_ready        = 1'b1  ;
        assign divider_id       = 'x    ;
        assign divider_pc       = 'x    ;
        assign divider_instr    = 'x    ;
        assign divider_rd_en    = 'x    ;
        assign divider_rd_idx   = 'x    ;
        assign divider_rd_val   = 'x    ;
        assign divider_valid    = 1'b0  ;
        assign divider_busy_id  = 'x    ;
        assign divider_busy_en  = 'x    ;
        assign divider_busy_idx = 'x    ;
    end

    // branch
    jelly3_jfive_branch
            #(
                .THREADS        (THREADS                    ),
                .ID_BITS        (ID_BITS                    ),
                .id_t           (id_t                       ),
                .PHASE_BITS     (PHASE_BITS                 ),
                .phase_t        (phase_t                    ),
                .PC_BITS        (PC_BITS                    ),
                .pc_t           (pc_t                       ),
                .DEVICE         (DEVICE                     ),
                .SIMULATION     (SIMULATION                 ),
                .DEBUG          (DEBUG                      )
            )
        u_jfive_branch
            (
                .reset           ,
                .clk             ,
                .cke             (cke                       ),

                .phase_table     (phase_table               ),

                .branch_id       ,
                .branch_pc       ,
                .branch_old_pc   ,
                .branch_instr    ,
                .branch_valid    ,

                .s_id            (st0_id                    ),
                .s_pc            (st0_pc                    ),
                .s_instr         (st0_instr                 ),
                .s_phase         (st0_phase                 ),
                .s_mode          (st0_branch_mode           ),
                .s_msb_c         (st0_adder_msb_c           ),
                .s_carry         (st0_adder_carry           ),
                .s_sign          (st0_adder_sign            ),
                .s_eq            (st0_match_eq              ),
                .s_jalr_pc       (st0_adder_rd_val          ),
                .s_imm_pc        (st0_branch_pc             ),
                .s_valid         (st0_branch_valid          )
            );

    // load/store
    logic   [LS_UNITS-1:0]                  mem_ready   ;
    id_t    [LS_UNITS-1:0][LOAD_QUES-1:0]   que_id      ;
    logic   [LS_UNITS-1:0][LOAD_QUES-1:0]   que_rd_en   ;
    ridx_t  [LS_UNITS-1:0][LOAD_QUES-1:0]   que_rd_idx  ;
    id_t    [LS_UNITS-1:0]                  load_id     ;
    pc_t    [LS_UNITS-1:0]                  load_pc     ;
    instr_t [LS_UNITS-1:0]                  load_instr  ;
    logic   [LS_UNITS-1:0]                  load_rd_en  ;
    ridx_t  [LS_UNITS-1:0]                  load_rd_idx ;
    rval_t  [LS_UNITS-1:0]                  load_rd_val ;
    logic   [LS_UNITS-1:0]                  load_valid  ;
    logic   [LS_UNITS-1:0]                  load_ready  ;
    logic   [LS_UNITS-1:0]                  load_busy_en;

    for ( genvar i = 0; i < LS_UNITS; i++ ) begin : load_store

        jelly3_jfive_load_store
                #(
                    .LOAD_QUES          (LOAD_QUES                  ),
                    .XLEN               (XLEN                       ),
                    .ID_BITS            (ID_BITS                    ),
                    .id_t               (id_t                       ),
                    .PHASE_BITS         (PHASE_BITS                 ),
                    .phase_t            (phase_t                    ),
                    .PC_BITS            (PC_BITS                    ),
                    .pc_t               (pc_t                       ),
                    .INSTR_BITS         (INSTR_BITS                 ),
                    .instr_t            (instr_t                    ),
                    .ridx_t             (ridx_t                     ),
                    .rval_t             (rval_t                     ),
                    .ADDR_BITS          (ADDR_BITS                  ),
                    .addr_t             (addr_t                     ),
                    .DATA_BITS          (DATA_BITS                  ),
                    .data_t             (data_t                     ),
                    .STRB_BITS          (STRB_BITS                  ),
                    .strb_t             (strb_t                     ),
                    .ALIGN_BITS         (ALIGN_BITS                 ),
                    .align_t            (align_t                    ),
                    .size_t             (size_t                     ),
                    .ADDR_LO            (LS_ADDRS_LO[i]             ),
                    .ADDR_HI            (LS_ADDRS_HI[i]             ),
                    .DEVICE             (DEVICE                     ),
                    .SIMULATION         (SIMULATION                 ),
                    .DEBUG              (DEBUG                      )
                )
            u_jfive_load_store
                (
                    .reset              ,
                    .clk                ,
                    .cke                ,

                    .dbus_aaddr         (dbus_aaddr [i]             ) ,
                    .dbus_awrite        (dbus_awrite[i]             ) ,
                    .dbus_aread         (dbus_aread [i]             ) ,
                    .dbus_avalid        (dbus_avalid[i]             ) ,
                    .dbus_aready        (dbus_aready[i]             ) ,
                    .dbus_wstrb         (dbus_wstrb [i]             ) ,
                    .dbus_wdata         (dbus_wdata [i]             ) ,
                    .dbus_wvalid        (dbus_wvalid[i]             ) ,
                    .dbus_wready        (dbus_wready[i]             ) ,
                    .dbus_rdata         (dbus_rdata [i]             ) ,
                    .dbus_rvalid        (dbus_rvalid[i]             ) ,
                    .dbus_rready        (dbus_rready[i]             ) ,

                    .que_id             (que_id    [i]              ),
                    .que_rd_en          (que_rd_en [i]              ),
                    .que_rd_idx         (que_rd_idx[i]              ),

                    .s_id               (st0_id                     ),
                    .s_phase            (st0_phase                  ),
                    .s_pc               (st0_pc                     ),
                    .s_instr            (st0_instr                  ),
                    .s_rd_en            (st0_rd_en     & st0_valid  ),
                    .s_rd_idx           (st0_rd_idx                 ),
                    .s_addr             (st0_adder_rd_val           ),
                    .s_size             (st0_mem_size               ),
                    .s_unsigned         (st0_mem_unsigned           ),
                    .s_rd               (st0_load      & st0_valid  ),
                    .s_wr               (st0_store     & st0_valid  ),
                    .s_wstrb            (st0_mem_wstrb              ),
                    .s_wdata            (st0_mem_wdata              ),
                    .s_valid            (st0_mem_valid & st0_valid & st0_ready  ),
                    .s_ready            (mem_ready[i]               ),

                    .m_id               (load_id    [i]             ),
                    .m_pc               (load_pc    [i]             ),
                    .m_instr            (load_instr [i]             ),
                    .m_rd_en            (load_rd_en [i]             ),
                    .m_rd_idx           (load_rd_idx[i]             ),
                    .m_rd_val           (load_rd_val[i]             ),
                    .m_valid            (load_valid [i]             ),
                    .m_ready            (load_ready [i]             )
                );
        
        assign load_busy_en[i] = load_valid[i] && !load_ready [i] && load_rd_en [i];
    end

    // control
    id_t                st1_id          ;
    phase_t             st1_phase       ;
    pc_t                st1_pc          ;
    instr_t             st1_instr       ;
    logic               st1_rd_en       ;
    ridx_t              st1_rd_idx      ;
    rval_t              st1_rd_val      ;
    logic               st1_rs1_en      ;
    ridx_t              st1_rs1_idx     ;
    rval_t              st1_rs1_val     ;
    logic               st1_rs2_en      ;
    ridx_t              st1_rs2_idx     ;
    rval_t              st1_rs2_val     ;
    logic               st1_slt         ;
    logic               st1_slt_val     ;
    logic               st1_shifter     ;
    logic               st1_mul         ;
    logic               st1_div         ;
    logic               st1_load        ;
    logic               st1_valid       ;
    logic               st1_ready       ;

    always_ff @(posedge clk) begin
        if ( reset ) begin
            st1_id      <= 'x;
            st1_phase   <= 'x;
            st1_pc      <= 'x;
            st1_instr   <= 'x;
            st1_rd_en   <= 'x;
            st1_rd_idx  <= 'x;
            st1_rd_val  <= 'x;
            st1_rs1_en  <= 'x;
            st1_rs1_idx <= 'x;
            st1_rs1_val <= 'x;
            st1_rs2_en  <= 'x;
            st1_rs2_idx <= 'x;
            st1_rs2_val <= 'x;
            st1_slt     <= 'x;
            st1_slt_val <= 'x;
            st1_shifter <= 'x;
            st1_mul     <= 'x;
            st1_div     <= 'x;
            st1_load    <= 'x;
            st1_valid   <= 1'b0;
        end
        else if ( cke && st0_ready ) begin
            st1_id      <= st0_id     ;
            st1_phase   <= st0_phase  ;
            st1_pc      <= st0_pc     ;
            st1_instr   <= st0_instr  ;
            st1_rd_en   <= st0_rd_en && !st0_load && st0_valid && (!ENABLE_DIV || !st0_div) && (!ENABLE_MUL || !MUL_ITERATIVE || !st0_mul);
            st1_rd_idx  <= st0_rd_idx ;
            st1_rd_val  <= st0_adder   ? st0_adder_rd_val   :
                           st0_logical ? st0_logical_rd_val :
                           st0_csr     ? rval_t'(st0_id)    :
                           st0_rd_val ;
            st1_rs1_en  <= st0_rs1_en ;
            st1_rs1_idx <= st0_rs1_idx;
            st1_rs1_val <= st0_rs1_val;
            st1_rs2_en  <= st0_rs2_en ;
            st1_rs2_idx <= st0_rs2_idx;
            st1_rs2_val <= st0_rs2_val;
            st1_slt     <= st0_slt    ;
            st1_slt_val <= st0_slt_unsigned ? ~st0_adder_carry : (st0_adder_carry ^ st0_adder_msb_c ^ st0_adder_sign);
            st1_shifter <= st0_shifter;
            st1_mul     <= st0_mul    ;
            st1_div     <= st0_div    ;
            st1_load    <= st0_load   ;
            st1_valid   <= st0_valid && st0_valid && s_ready;
        end
    end

    assign st0_ready = (!st1_valid || (st1_ready && &mem_ready))
                    && (!st0_valid || !st0_div || div_ready)
                    && (!st0_valid || !st0_mul || muli_ready);


    // -----------------------------------------
    //  stage 2
    // -----------------------------------------

    // control
    id_t                st2_id          ;
    phase_t             st2_phase       ;
    pc_t                st2_pc          ;
    instr_t             st2_instr       ;
    logic               st2_rd_en       ;
    ridx_t              st2_rd_idx      ;
    rval_t              st2_rd_val      ;
    logic               st2_rs1_en      ;
    ridx_t              st2_rs1_idx     ;
    rval_t              st2_rs1_val     ;
    logic               st2_rs2_en      ;
    ridx_t              st2_rs2_idx     ;
    rval_t              st2_rs2_val     ;
    logic               st2_mul         ;
    logic               st2_load        ;
    logic               st2_valid       ;
    logic               st2_ready       ;

    always_ff @(posedge clk) begin
        if ( reset ) begin
            st2_id      <= 'x;
            st2_phase   <= 'x;
            st2_pc      <= 'x;
            st2_instr   <= 'x;
            st2_rd_en   <= 'x;
            st2_rd_idx  <= 'x;
            st2_rd_val  <= 'x;
            st2_rs1_en  <= 'x;
            st2_rs1_idx <= 'x;
            st2_rs1_val <= 'x;
            st2_rs2_en  <= 'x;
            st2_rs2_idx <= 'x;
            st2_rs2_val <= 'x;
            st2_load    <= 'x;
            st2_mul     <= 'x;
            st2_valid   <= 1'b0;
        end
        else if ( cke && st1_ready ) begin
            st2_id      <= st1_id     ;
            st2_phase   <= st1_phase  ;
            st2_pc      <= st1_pc     ;
            st2_instr   <= st1_instr  ;
            st2_rd_en   <= st1_rd_en  ;
            st2_rd_idx  <= st1_rd_idx ;
            st2_rd_val  <= st1_slt     ? rval_t'(st1_slt_val) :
                           st1_shifter ? st1_shifter_rd_val   :
                           st1_rd_val ;
            st2_rs1_en  <= st1_rs1_en ;
            st2_rs1_idx <= st1_rs1_idx;
            st2_rs1_val <= st1_rs1_val;
            st2_rs2_en  <= st1_rs2_en ;
            st2_rs2_idx <= st1_rs2_idx;
            st2_rs2_val <= st1_rs2_val;
            st2_mul     <= st1_mul;
            st2_load    <= st1_load   ;
            st2_valid   <= st1_valid  ;
        end
    end

    // busy
    /*
    if ( ENABLE_DIV ) begin : busy_with_div
        assign busy_id      = {que_id,     st0_id,     st1_id,     st2_id    , load_id     , divider_busy_id };
        assign busy_rd_en   = {que_rd_en,  st0_rd_en,  st1_rd_en,  st2_rd_en , load_busy_en, divider_busy_en };
        assign busy_rd_idx  = {que_rd_idx, st0_rd_idx, st1_rd_idx, st2_rd_idx, load_rd_idx , divider_busy_idx};
    end
    else begin : busy_no_div
        assign busy_id      = {que_id,     st0_id,     st1_id,     st2_id    , load_id     };
        assign busy_rd_en   = {que_rd_en,  st0_rd_en,  st1_rd_en,  st2_rd_en , load_busy_en};
        assign busy_rd_idx  = {que_rd_idx, st0_rd_idx, st1_rd_idx, st2_rd_idx, load_rd_idx };
    end
    */
    always_comb begin
        automatic int idx = 0;
        if ( ENABLE_MUL && MUL_ITERATIVE ) begin
            busy_id    [idx] = multiplier_busy_id  ;
            busy_rd_en [idx] = multiplier_busy_en  ;
            busy_rd_idx[idx] = multiplier_busy_idx ;
            idx++;
        end
        if ( ENABLE_DIV ) begin
            busy_id    [idx] = divider_busy_id     ;
            busy_rd_en [idx] = divider_busy_en     ;
            busy_rd_idx[idx] = divider_busy_idx    ;
            idx++;
        end
        for ( int i = 0; i < LS_UNITS; i++ ) begin
            busy_id    [idx] = load_id       [i];
            busy_rd_en [idx] = load_busy_en  [i];
            busy_rd_idx[idx] = load_rd_idx   [i];
            idx++;
        end
        // ALU pipeline
        busy_id    [idx] = st2_id       ;
        busy_rd_en [idx] = st2_rd_en    ;
        busy_rd_idx[idx] = st2_rd_idx   ;
        idx++;
        busy_id    [idx] = st1_id       ;
        busy_rd_en [idx] = st1_rd_en    ;
        busy_rd_idx[idx] = st1_rd_idx   ;
        idx++;
        busy_id    [idx] = st0_id       ;
        busy_rd_en [idx] = st0_rd_en    ;
        busy_rd_idx[idx] = st0_rd_idx   ;
        idx++;
        for ( int i = 0; i < LS_UNITS; i++ ) begin
            for ( int j = 0; j < LOAD_QUES; j++ ) begin
                busy_id    [idx] = que_id       [i][j];
                busy_rd_en [idx] = que_rd_en    [i][j];
                busy_rd_idx[idx] = que_rd_idx   [i][j];
                idx++;
            end
        end
    end
    

    // write back arbiter
    localparam int ARB_NUM = LS_UNITS + (ENABLE_DIV ? 1 : 0) + (ENABLE_MUL && MUL_ITERATIVE ? 1 : 0) + 1;
    id_t    [ARB_NUM-1:0]   arb_id      ;
    pc_t    [ARB_NUM-1:0]   arb_pc      ;
    instr_t [ARB_NUM-1:0]   arb_instr   ;
    logic   [ARB_NUM-1:0]   arb_rd_en   ;
    ridx_t  [ARB_NUM-1:0]   arb_rd_idx  ;
    rval_t  [ARB_NUM-1:0]   arb_rd_val  ;
    /* verilator lint_off UNOPTFLAT */
    logic   [ARB_NUM-1:0]   arb_valid   ;
    logic   [ARB_NUM-1:0]   arb_ready   ;
    /* verilator lint_on UNOPTFLAT */
    always_comb begin
        automatic int idx = 0;

        // load
        for ( int i = 0; i < LS_UNITS; i++ ) begin
            arb_id     [idx] = load_id    [i];
            arb_pc     [idx] = load_pc    [i];
            arb_instr  [idx] = load_instr [i];
            arb_rd_en  [idx] = load_rd_en [i];
            arb_rd_idx [idx] = load_rd_idx[i];
            arb_rd_val [idx] = load_rd_val[i];
            arb_valid  [idx] = load_valid [i];
            load_ready [i] = arb_ready[idx];
            idx++;
        end

        // multiplier
        if ( ENABLE_MUL && MUL_ITERATIVE ) begin
            arb_id     [idx] = multiplier_id    ;
            arb_pc     [idx] = multiplier_pc    ;
            arb_instr  [idx] = multiplier_instr ;
            arb_rd_en  [idx] = multiplier_rd_en ;
            arb_rd_idx [idx] = multiplier_rd_idx;
            arb_rd_val [idx] = multiplier_rd_val;
            arb_valid  [idx] = multiplier_valid ;
            multiplier_ready = arb_ready[idx];
            idx++;
        end

        // divider
        if ( ENABLE_DIV ) begin
            arb_id     [idx] = divider_id    ;
            arb_pc     [idx] = divider_pc    ;
            arb_instr  [idx] = divider_instr ;
            arb_rd_en  [idx] = divider_rd_en ;
            arb_rd_idx [idx] = divider_rd_idx;
            arb_rd_val [idx] = divider_rd_val;
            arb_valid  [idx] = divider_valid ;
            divider_ready = arb_ready[idx];
            idx++;
        end

        // ALU pipeline
        arb_id     [idx] = st2_id    ;
        arb_pc     [idx] = st2_pc    ;
        arb_instr  [idx] = st2_instr ;
        arb_rd_en  [idx] = st2_rd_en ;
        arb_rd_idx [idx] = st2_rd_idx;
        arb_rd_val [idx] = st2_mul ? st2_mulp_rd_val : st2_rd_val ;
        arb_valid  [idx] = st2_valid ;
        st2_ready = arb_ready[idx];
        idx++;
    end

    assign st1_ready = !(st2_valid && st2_rd_en) || st2_ready;

    jelly3_jfive_execution_arbiter
            #(
                .N              (ARB_NUM        ),
                .XLEN           (XLEN           ),
                .THREADS        (THREADS        ),
                .ID_BITS        (ID_BITS        ),
                .id_t           (id_t           ),
                .PC_BITS        (PC_BITS        ),
                .pc_t           (pc_t           ),
                .INSTR_BITS     (INSTR_BITS     ),
                .instr_t        (instr_t        ),
                .ridx_t         (ridx_t         ),
                .rval_t         (rval_t         ),
                .DEVICE         (DEVICE         ),
                .SIMULATION     (SIMULATION     ),
                .DEBUG          (DEBUG          )
            )
        u_jfive_execution_arbiter
            (
                .s_id           (arb_id         ),
                .s_pc           (arb_pc         ),
                .s_instr        (arb_instr      ),
                .s_rd_en        (arb_rd_en      ),
                .s_rd_idx       (arb_rd_idx     ),
                .s_rd_val       (arb_rd_val     ),
                .s_valid        (arb_valid      ),
                .s_ready        (arb_ready      ),

                .m_id           (wb_id          ),
                .m_pc           (wb_pc          ),
                .m_instr        (wb_instr       ),
                .m_rd_en        (wb_rd_en       ),
                .m_rd_idx       (wb_rd_idx      ),
                .m_rd_val       (wb_rd_val      )
            );


    // debug
    (* mark_debug = DEBUG *)    id_t        exe_id        ;
    (* mark_debug = DEBUG *)    pc_t        exe_pc        ;
    (* mark_debug = DEBUG *)    instr_t     exe_instr     ;
    (* mark_debug = DEBUG *)    logic       exe_rs1_en    ;
    (* mark_debug = DEBUG *)    ridx_t      exe_rs1_idx   ;
    (* mark_debug = DEBUG *)    rval_t      exe_rs1_val   ;
    (* mark_debug = DEBUG *)    logic       exe_rs2_en    ;
    (* mark_debug = DEBUG *)    ridx_t      exe_rs2_idx   ;
    (* mark_debug = DEBUG *)    rval_t      exe_rs2_val   ;
    (* mark_debug = DEBUG *)    logic       exe_valid     ;

    always_ff @(posedge clk) begin
        exe_id        <= st0_id       ;
        exe_pc        <= st0_pc       ;
        exe_instr     <= st0_instr    ;
        exe_rs1_en    <= st0_rs1_en   ;
        exe_rs1_idx   <= st0_rs1_idx  ;
        exe_rs1_val   <= st0_rs1_val  ;
        exe_rs2_en    <= st0_rs2_en   ;
        exe_rs2_idx   <= st0_rs2_idx  ;
        exe_rs2_val   <= st0_rs2_val  ;
        exe_valid     <= cke && st0_valid && st0_ready   ;
    end


endmodule


`default_nettype wire


// End of file
