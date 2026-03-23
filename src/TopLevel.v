`include "PipelineDefs.vh"
`include "ALUControlDefs.vh"
`include "BranchDefs.vh"
`include "MemoryDefs.vh"

module TopLevel(
    input wire clock,
    input wire reset,
    output wire [31:0] pc,
    output wire [31:0] instruction,
    output wire [31:0] alu_result,
    output wire        zero_flag,
    output wire [31:0] mem_read_data,
    output wire [31:0] reg_write_data,
    output wire [4:0]  reg_write_addr,
    output wire        reg_write_enable,
    output wire        halted
);

    // Pipeline Registers
    IF_ID_Reg_t  IF_ID;
    ID_EX_Reg_t  ID_EX;
    EX_MEM_Reg_t EX_MEM;
    MEM_WB_Reg_t MEM_WB;

    // Wires for stages
    // IF Stage
    wire [31:0] if_pc_plus_4;
    wire [31:0] if_next_pc;
    wire [31:0] if_instr;
    wire [31:0] if_pc;
    
    // ID Stage
    wire [31:0] id_read_data1, id_read_data2;
    wire [31:0] id_sign_ext_imm;
    wire [5:0]  id_opcode = IF_ID.instr[31:26];
    wire [5:0]  id_funct  = IF_ID.instr[5:0];
    wire [4:0]  id_rs     = IF_ID.instr[25:21];
    wire [4:0]  id_rt     = IF_ID.instr[20:16];
    wire [4:0]  id_rd     = IF_ID.instr[15:11];
    wire [4:0]  id_shamt  = IF_ID.instr[10:6];
    ControlSignals id_ctrl;
    wire        stall;
    wire [31:0] id_final_read_data1;
    wire [31:0] id_final_read_data2;

    // EX Stage
    wire [31:0] ex_alu_result;
    wire        ex_zero;
    wire        ex_alu_overflow;
    wire [31:0] ex_alu_in_a;
    wire [31:0] ex_alu_in_b_temp;
    wire [31:0] ex_alu_in_b;
    wire [1:0]  forward_a, forward_b;
    wire [4:0]  ex_write_reg;
    wire [31:0] ex_branch_target;
    wire        ex_branch_taken;

    // MDU (HI/LO) wires
    wire        ex_mdu_busy;
    wire [31:0] ex_mdu_data_read;
    wire [2:0]  ex_mdu_operation = ID_EX.ctrl.MDUOp;
    wire        ex_mdu_is_read = (ex_mdu_operation == 3'd0) || (ex_mdu_operation == 3'd1);
    wire        ex_mdu_is_start = (ex_mdu_operation[2] == 1'b1); // 3'd4-3'd7
    wire        ex_mdu_start_pulse;
    wire        ex_mdu_stall;

    reg         ex_mdu_inflight;

    // MEM Stage
    wire [31:0] mem_read_result;

    // WB Stage
    wire [31:0] wb_write_data;

    // --- IF Stage ---
    assign if_pc_plus_4 = if_pc + 4;
    
    // PC Mux logic (Branch/Jump)
    wire id_is_jump = id_ctrl.Jump;
    
    wire [31:0] id_jump_target = {IF_ID.pc_plus_4[31:28], IF_ID.instr[25:0], 2'b00};
    
    assign if_next_pc = (ex_branch_taken) ? ex_branch_target :
                        (id_ctrl.Jump)    ? id_jump_target :
                        if_pc_plus_4;

    // Combined stall: load-use stall (HazardUnit) OR EX-stage MDU busy stall
    wire pipeline_stall = stall || ex_mdu_stall;

    // PC Module
    ProgramCounter pc_inst (
        .clk(clock),
        .reset(reset),
        .next_pc(pipeline_stall ? if_pc : if_next_pc), // Stall freezes PC
        .pc(if_pc)
    );

    InstructionMemory im_inst (
        .address(if_pc),
        .instruction(if_instr)
    );

    // IF/ID Pipeline Register
    always @(posedge clock or posedge reset) begin
        if (reset) begin
            IF_ID <= 0;
        end else if (ex_branch_taken) begin
            // MARS-style delay slot:
            // when a branch/jr/jalr is resolved in EX as taken, the instruction *after* the delay slot
            // (i.e., the one currently in IF) must be squashed.
            // Do NOT squash the delay-slot instruction (currently in ID).
            IF_ID <= 0;
        end else if (!pipeline_stall) begin
            IF_ID.pc <= if_pc;
            IF_ID.instr <= if_instr;
            IF_ID.pc_plus_4 <= if_pc_plus_4;
        end
        // If stall, keep value
    end

    // --- ID Stage ---
    ControllerUnit cu_inst (
        .opcode(id_opcode),
        .funct(id_funct),
        .rt(id_rt),
        .RegDst(id_ctrl.RegDst),
        .RegWrite(id_ctrl.RegWrite),
        .MemToReg(id_ctrl.MemToReg),
        .ALUSrc(id_ctrl.ALUSrc),
        .ALUControl(id_ctrl.ALUControl),
        .TrapOverflow(id_ctrl.TrapOverflow),
        .MDUEnable(id_ctrl.MDUEnable),
        .MDUOp(id_ctrl.MDUOp),
        .MemRead(id_ctrl.MemRead),
        .MemWrite(id_ctrl.MemWrite),
        .MemSize(id_ctrl.MemSize),
        .MemUnsigned(id_ctrl.MemUnsigned),
        .Branch(id_ctrl.Branch),
        .BranchType(id_ctrl.BranchType),
        .Jump(id_ctrl.Jump),
        .JumpReg(id_ctrl.JumpReg),
        .Link(id_ctrl.Link),
        .LinkToRd(id_ctrl.LinkToRd),
        .Syscall(id_ctrl.Syscall),
        .SignExt(id_ctrl.SignExt)
    );

    wire wb_overflow_exception = MEM_WB.overflow_exception;
    wire mem_wb_reg_write = MEM_WB.ctrl.RegWrite && !wb_overflow_exception;
    wire [4:0] mem_wb_write_reg = MEM_WB.write_reg;

    wire [31:0] rf_v0;
    wire [31:0] rf_a0;

    GeneralPurposeRegisters regs_inst (
        .clock(clock),
        .reset(reset),
        .writeEnabled(mem_wb_reg_write),
        .programCounter(MEM_WB.pc),
        .readReg1(id_rs),
        .readReg2(id_rt),
        .writeReg(mem_wb_write_reg),
        .writeInput(wb_write_data),
        .readData1(id_read_data1),
        .readData2(id_read_data2),
        .debug_v0(rf_v0),
        .debug_a0(rf_a0)
    );

    // WB -> ID Forwarding
    assign id_final_read_data1 = (mem_wb_reg_write && mem_wb_write_reg != 0 && mem_wb_write_reg == id_rs) ? wb_write_data : id_read_data1;
    assign id_final_read_data2 = (mem_wb_reg_write && mem_wb_write_reg != 0 && mem_wb_write_reg == id_rt) ? wb_write_data : id_read_data2;

    assign id_sign_ext_imm = id_ctrl.SignExt ? {{16{IF_ID.instr[15]}}, IF_ID.instr[15:0]} : {16'b0, IF_ID.instr[15:0]};

    // Hazard Detection
    wire [4:0] id_ex_rt = ID_EX.rt;
    wire id_ex_mem_read = ID_EX.ctrl.MemRead;

    HazardUnit hu_inst (
        .IF_ID_Rs(id_rs),
        .IF_ID_Rt(id_rt),
        .ID_EX_Rt(id_ex_rt),
        .ID_EX_MemRead(id_ex_mem_read),
        .Stall(stall)
    );

    // ID/EX Pipeline Register
    always @(posedge clock or posedge reset) begin
        // MARS-style delay slot:
        // do NOT flush ID/EX on taken branch/jr/jalr; that would incorrectly kill the delay slot.
        if (reset) begin
            ID_EX <= 0;
        end else if (ex_mdu_stall) begin
            // Hold instruction in EX while MDU is busy (or just started)
            ID_EX <= ID_EX;
        end else if (stall) begin // load-use stall inserts bubble
            ID_EX <= 0;
        end else begin
            ID_EX.pc <= IF_ID.pc;
            ID_EX.instr <= IF_ID.instr;
            ID_EX.pc_plus_4 <= IF_ID.pc_plus_4;
            ID_EX.read_data1 <= id_final_read_data1;
            ID_EX.read_data2 <= id_final_read_data2;
            ID_EX.sign_ext_imm <= id_sign_ext_imm;
            ID_EX.rs <= id_rs;
            ID_EX.rt <= id_rt;
            ID_EX.rd <= id_rd;
            ID_EX.shamt <= id_shamt;
            ID_EX.ctrl <= id_ctrl;
        end
    end

    // --- EX Stage ---
    wire [4:0] id_ex_rs = ID_EX.rs;
    wire [4:0] id_ex_rt_for_fwd = ID_EX.rt; // Rename to avoid conflict if needed, but id_ex_rt is defined above? No, that was wire.
    
    wire [4:0] ex_mem_write_reg = EX_MEM.write_reg;
    wire ex_mem_reg_write = EX_MEM.ctrl.RegWrite;

    ForwardingUnit fu_inst (
        .ID_EX_Rs(id_ex_rs),
        .ID_EX_Rt(id_ex_rt),
        .EX_MEM_Rd(ex_mem_write_reg),
        .EX_MEM_RegWrite(ex_mem_reg_write),
        .MEM_WB_Rd(mem_wb_write_reg),
        .MEM_WB_RegWrite(mem_wb_reg_write),
        .ForwardA(forward_a),
        .ForwardB(forward_b)
    );

    // ALU Input Muxes (Forwarding)
    assign ex_alu_in_a = (forward_a == 2'b10) ? EX_MEM.alu_result :
                         (forward_a == 2'b01) ? wb_write_data :
                         ID_EX.read_data1;

    assign ex_alu_in_b_temp = (forward_b == 2'b10) ? EX_MEM.alu_result :
                              (forward_b == 2'b01) ? wb_write_data :
                              ID_EX.read_data2;

    wire [4:0] id_ex_alu_control = ID_EX.ctrl.ALUControl;

    assign ex_alu_in_b = (ID_EX.ctrl.ALUSrc) ? ID_EX.sign_ext_imm : ex_alu_in_b_temp;

    ArithmeticLogicUnit alu_inst (
        .A(ex_alu_in_a),
        .B(ex_alu_in_b),
        .lu_control(id_ex_alu_control),
        .shamt(ID_EX.shamt),
        .result(ex_alu_result),
        .Over(ex_alu_overflow),
        .Zero(ex_zero)
    );

    wire ex_overflow_exception = ID_EX.ctrl.TrapOverflow && ex_alu_overflow;

    // Multiply/Divide Unit instance (HI/LO)
    assign ex_mdu_start_pulse = ID_EX.ctrl.MDUEnable && ex_mdu_is_start && !ex_mdu_busy && !ex_mdu_inflight;
    assign ex_mdu_stall = ID_EX.ctrl.MDUEnable && (ex_mdu_busy || (ex_mdu_is_start && !ex_mdu_inflight));

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            ex_mdu_inflight <= 1'b0;
        end else if (ex_branch_taken) begin
            ex_mdu_inflight <= 1'b0;
        end else if (!(ID_EX.ctrl.MDUEnable && ex_mdu_is_start)) begin
            ex_mdu_inflight <= 1'b0;
        end else if (ex_mdu_start_pulse) begin
            ex_mdu_inflight <= 1'b1;
        end else if (ex_mdu_inflight && !ex_mdu_busy) begin
            ex_mdu_inflight <= 1'b0;
        end
    end

    MultiplicationDivisionUnit mdu_inst (
        .reset(reset),
        .clock(clock),
        .operand1(ex_alu_in_a),
        .operand2(ex_alu_in_b_temp),
        .operation(ex_mdu_operation),
        .start(ex_mdu_start_pulse),
        .busy(ex_mdu_busy),
        .dataRead(ex_mdu_data_read)
    );


    // Branch Resolution (EX)
    // Branch target: PC+4 + (imm << 2)
    assign ex_branch_target = (ID_EX.ctrl.JumpReg) ? ex_alu_in_a : // jr target is rs
                              (ID_EX.pc_plus_4 + (ID_EX.sign_ext_imm << 2));

    wire ex_eq = (ex_alu_in_a == ex_alu_in_b_temp);
    wire signed [31:0] ex_a_signed = $signed(ex_alu_in_a);
    reg ex_branch_cond_met;
    always @(*) begin
        ex_branch_cond_met = 1'b0;
        case (ID_EX.ctrl.BranchType)
            `BR_BEQ:  ex_branch_cond_met = ex_eq;
            `BR_BNE:  ex_branch_cond_met = ~ex_eq;
            `BR_BLEZ: ex_branch_cond_met = (ex_a_signed <= 0);
            `BR_BGTZ: ex_branch_cond_met = (ex_a_signed > 0);
            `BR_BGEZ: ex_branch_cond_met = (ex_a_signed >= 0);
            `BR_BLTZ: ex_branch_cond_met = (ex_a_signed < 0);
            default:  ex_branch_cond_met = 1'b0;
        endcase
    end

    assign ex_branch_taken = (ID_EX.ctrl.Branch && ex_branch_cond_met) || ID_EX.ctrl.JumpReg;

    // Destination Register Mux
    assign ex_write_reg = (ID_EX.ctrl.Link && ID_EX.ctrl.LinkToRd) ? ID_EX.rd :
                          (ID_EX.ctrl.Link) ? 5'd31 :
                          (ID_EX.ctrl.RegDst) ? ID_EX.rd : ID_EX.rt;

    // EX/MEM Pipeline Register
    always @(posedge clock or posedge reset) begin
        if (reset) begin
            EX_MEM <= 0;
        end else if (ex_mdu_stall) begin
            // Bubble downstream while holding EX (prevents repeated side effects)
            EX_MEM <= 0;
        end else begin
            EX_MEM.pc <= ID_EX.pc;
            EX_MEM.instr <= ID_EX.instr;
            EX_MEM.pc_plus_4 <= ID_EX.pc_plus_4;
            // MARS delay slot: jal/jalr link value is PC+8 (return to after the delay-slot).
            EX_MEM.alu_result <= (ID_EX.ctrl.Link) ? (ID_EX.pc_plus_4 + 32'd4) :
                                 (ID_EX.ctrl.MDUEnable && ex_mdu_is_read) ? ex_mdu_data_read :
                                 ex_alu_result;
            EX_MEM.write_data <= ex_alu_in_b_temp;
            EX_MEM.write_reg <= ex_write_reg;
            EX_MEM.overflow_exception <= ex_overflow_exception;
            EX_MEM.ctrl <= ID_EX.ctrl;
        end
    end

    // --- MEM Stage ---
    wire ex_mem_mem_write = EX_MEM.ctrl.MemWrite;
    wire [1:0] ex_mem_mem_size = EX_MEM.ctrl.MemSize;
    wire ex_mem_mem_unsigned = EX_MEM.ctrl.MemUnsigned;
    DataMemory dmem_inst (
        .clock(clock),
        .reset(reset),
        .writeEnabled(ex_mem_mem_write),
        .programCounter(EX_MEM.pc),
        .address(EX_MEM.alu_result),
        .writeInput(EX_MEM.write_data),
        .accessSize(ex_mem_mem_size),
        .unsignedLoad(ex_mem_mem_unsigned),
        .readResult(mem_read_result)
    );

    // MEM/WB Pipeline Register
    always @(posedge clock or posedge reset) begin
        if (reset) begin
            MEM_WB <= 0;
        end else begin
            MEM_WB.pc <= EX_MEM.pc;
            MEM_WB.instr <= EX_MEM.instr;
            MEM_WB.pc_plus_4 <= EX_MEM.pc_plus_4;
            MEM_WB.mem_read_data <= mem_read_result;
            MEM_WB.alu_result <= EX_MEM.alu_result;
            MEM_WB.write_reg <= EX_MEM.write_reg;
            MEM_WB.overflow_exception <= EX_MEM.overflow_exception;
            MEM_WB.ctrl <= EX_MEM.ctrl;
        end
    end

    always @(negedge clock) begin
        if (MEM_WB.overflow_exception) begin
            $display("Runtime exception at 0x%08h: arithmetic overflow", MEM_WB.pc);
            $finish;
        end
    end

    // --- WB Stage ---
    assign wb_write_data = (MEM_WB.ctrl.MemToReg) ? MEM_WB.mem_read_data : MEM_WB.alu_result;

    // Syscall handling (simulation behavior):
    // $v0 = syscall number, $a0 = argument
    // - syscall 10: exit program
    // - syscall 1: print integer (signed)
    localparam [31:0] SYSCALL_PRINT_INT = 32'd1;
    localparam [31:0] SYSCALL_EXIT      = 32'd10;

    always @(posedge clock) begin
        if (!reset && MEM_WB.ctrl.Syscall) begin
            if (rf_v0 == SYSCALL_PRINT_INT) begin
                $display("%0d", $signed(rf_a0));
            end else if (rf_v0 == SYSCALL_EXIT) begin
                $finish;
            end else begin
                $display("WARNING: Unsupported syscall %0d (a0=0x%08h) at PC=0x%08h", rf_v0, rf_a0, MEM_WB.pc);
            end
        end

    end

    // Outputs
    assign pc = if_pc;
    assign instruction = if_instr;
    assign alu_result = ex_alu_result; // Observation: EX stage result
    assign zero_flag = ex_zero;
    assign mem_read_data = mem_read_result;
    assign reg_write_data = wb_write_data;
    assign reg_write_addr = MEM_WB.write_reg;
    assign reg_write_enable = MEM_WB.ctrl.RegWrite && !wb_overflow_exception;

    wire halted_is_exit = MEM_WB.ctrl.Syscall && (rf_v0 == SYSCALL_EXIT);
    wire halted_is_overflow = wb_overflow_exception;
    assign halted = halted_is_exit || halted_is_overflow;

endmodule
