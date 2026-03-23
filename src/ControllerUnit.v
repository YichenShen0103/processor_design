module ControllerUnit(
    input  wire [5:0] opcode,      // instr[31:26]
    input  wire [5:0] funct,       // instr[5:0]
    input  wire [4:0] rt,          // instr[20:16] (needed for REGIMM branches)

    // 寄存器写回控制
    output reg        RegDst,      // 0=rt, 1=rd
    output reg        RegWrite,    // 寄存器是否写入
    output reg        MemToReg,    // 0=ALU, 1=Memory

    // ALU 控制相关
    output reg        ALUSrc,      // ALU 第二操作数来自立即数?
    output reg [4:0]  ALUControl,  // 给 ALU 的操作选择码

    // Exception control
    output reg        TrapOverflow, // signed overflow traps (add/addi/sub)

    // Multiply/Divide Unit (HI/LO)
    output reg        MDUEnable,
    output reg [2:0]  MDUOp,

    // Memory 控制
    output reg        MemRead,     // lw
    output reg        MemWrite,    // sw
    output reg [1:0]  MemSize,     // byte/half/word
    output reg        MemUnsigned, // for loads

    // 跳转控制
    output reg        Branch,      // beq
    output reg [2:0]  BranchType,  // branch condition type
    output reg        Jump,        // jal/j
    output reg        JumpReg,     // jr
    output reg        Link,        // jal 写 $31
    output reg        LinkToRd,    // jalr writes to rd

    // 特殊指令
    output reg        Syscall,     // syscall
    output reg        SignExt      // 1=Sign Extend, 0=Zero Extend
);
    `include "ALUControlDefs.vh"
    `include "BranchDefs.vh"
    `include "MemoryDefs.vh"

    // MDU operation encoding (must match MultiplicationDivisionUnit.sv)
    localparam [2:0] MDU_READ_HI            = 3'd0;
    localparam [2:0] MDU_READ_LO            = 3'd1;
    localparam [2:0] MDU_WRITE_HI           = 3'd2;
    localparam [2:0] MDU_WRITE_LO           = 3'd3;
    localparam [2:0] MDU_START_SIGNED_MUL   = 3'd4;
    localparam [2:0] MDU_START_UNSIGNED_MUL = 3'd5;
    localparam [2:0] MDU_START_SIGNED_DIV   = 3'd6;
    localparam [2:0] MDU_START_UNSIGNED_DIV = 3'd7;

    // 1. 分类指令 R I J
    localparam R_TYPE = 6'b000000;
    localparam J_TYPE_J   = 6'b000010;
    localparam J_TYPE_JAL = 6'b000011;

    always @(*) begin
        RegDst = 0;
        RegWrite = 0;
        MemToReg = 0;
        ALUSrc = 0;
        ALUControl = 4'b1111;
        TrapOverflow = 0;
        MDUEnable = 0;
        MDUOp = MDU_READ_HI;
        MemRead = 0;
        MemWrite = 0;
        MemSize = `MEM_WORD;
        MemUnsigned = 0;
        Branch = 0;
        BranchType = `BR_NONE;
        Jump = 0;
        JumpReg = 0;
        Link = 0;
        LinkToRd = 0;
        Syscall = 0;
        SignExt = 0;
        ALUControl = `ALU_INVALID;

        case (opcode)
            R_TYPE: begin
                // R 型指令
                RegDst   = 1;
                RegWrite = 0;
                MemToReg = 0;
                ALUSrc   = 0;
                TrapOverflow = 0;
                MDUEnable = 0;
                MDUOp = MDU_READ_HI;
                MemRead  = 0;
                MemWrite = 0;
                MemSize  = `MEM_WORD;
                MemUnsigned = 0;
                Branch   = 0;
                Jump     = 0;
                JumpReg  = 0;
                Link     = 0;
                LinkToRd = 0;
                Syscall  = 0;
                SignExt  = 0; // Don't care for R-type

                case (funct)
                    6'b100000: begin RegWrite = 1; ALUControl = `ALU_ADD; TrapOverflow = 1; end // add
                    6'b100001: begin RegWrite = 1; ALUControl = `ALU_ADD;  end // addu
                    6'b100010: begin RegWrite = 1; ALUControl = `ALU_SUB; TrapOverflow = 1; end // sub
                    6'b100011: begin RegWrite = 1; ALUControl = `ALU_SUB;  end // subu

                    6'b000000: begin RegWrite = 1; ALUControl = `ALU_SLL;  end // sll
                    6'b000010: begin RegWrite = 1; ALUControl = `ALU_SRL;  end // srl
                    6'b000011: begin RegWrite = 1; ALUControl = `ALU_SRA;  end // sra
                    6'b000100: begin RegWrite = 1; ALUControl = `ALU_SLLV; end // sllv
                    6'b000110: begin RegWrite = 1; ALUControl = `ALU_SRLV; end // srlv
                    6'b000111: begin RegWrite = 1; ALUControl = `ALU_SRAV; end // srav

                    6'b100100: begin RegWrite = 1; ALUControl = `ALU_AND;  end // and
                    6'b100101: begin RegWrite = 1; ALUControl = `ALU_OR;   end // or
                    6'b100110: begin RegWrite = 1; ALUControl = `ALU_XOR;  end // xor
                    6'b100111: begin RegWrite = 1; ALUControl = `ALU_NOR;  end // nor
                    6'b101010: begin RegWrite = 1; ALUControl = `ALU_SLT;  end // slt
                    6'b101011: begin RegWrite = 1; ALUControl = `ALU_SLTU; end // sltu

                    6'b001000: begin JumpReg = 1; RegWrite = 0; ALUControl = `ALU_PASSB; end // jr
                    6'b001001: begin JumpReg = 1; RegWrite = 1; Link = 1; LinkToRd = 1; ALUControl = `ALU_PASSB; end // jalr
                    6'b001100: begin Syscall = 1; RegWrite = 0; ALUControl = `ALU_PASSB; end // syscall

                    // HI/LO + Multiply/Divide
                    6'b010000: begin // mfhi
                        RegWrite = 1;
                        RegDst   = 1;
                        MDUEnable = 1;
                        MDUOp = MDU_READ_HI;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b010010: begin // mflo
                        RegWrite = 1;
                        RegDst   = 1;
                        MDUEnable = 1;
                        MDUOp = MDU_READ_LO;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b010001: begin // mthi
                        RegWrite = 0;
                        MDUEnable = 1;
                        MDUOp = MDU_WRITE_HI;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b010011: begin // mtlo
                        RegWrite = 0;
                        MDUEnable = 1;
                        MDUOp = MDU_WRITE_LO;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b011000: begin // mult
                        RegWrite = 0;
                        MDUEnable = 1;
                        MDUOp = MDU_START_SIGNED_MUL;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b011001: begin // multu
                        RegWrite = 0;
                        MDUEnable = 1;
                        MDUOp = MDU_START_UNSIGNED_MUL;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b011010: begin // div
                        RegWrite = 0;
                        MDUEnable = 1;
                        MDUOp = MDU_START_SIGNED_DIV;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b011011: begin // divu
                        RegWrite = 0;
                        MDUEnable = 1;
                        MDUOp = MDU_START_UNSIGNED_DIV;
                        ALUControl = `ALU_PASSB;
                    end

                    default: begin
                        RegWrite = 0;
                        ALUControl = `ALU_INVALID;
                    end
                endcase
            end

            J_TYPE_J: begin
                // j 指令
                RegDst   = 0;
                RegWrite = 0;
                MemToReg = 0;
                ALUSrc   = 0;
                MemRead  = 0;
                MemWrite = 0;
                MemSize  = `MEM_WORD;
                MemUnsigned = 0;
                Branch   = 0;
                Jump     = 1;
                JumpReg  = 0;
                Link     = 0;
                LinkToRd = 0;
                Syscall  = 0;
                SignExt  = 0; // Don't care
                ALUControl = `ALU_INVALID;
            end

            J_TYPE_JAL: begin
                // jal 指令
                RegDst   = 0; // 写入 $31
                RegWrite = 1;
                MemToReg = 0; // PC+4 写入寄存器由顶层处理
                ALUSrc   = 0;
                MemRead  = 0;
                MemWrite = 0;
                MemSize  = `MEM_WORD;
                MemUnsigned = 0;
                Branch   = 0;
                Jump     = 1;
                JumpReg  = 0;
                Link     = 1; // 标记
                LinkToRd = 0;
                Syscall  = 0;
                SignExt  = 0; // Don't care
            end

            default: begin
                // I 型指令: lw, sw, beq, addi/addiu, andi/ori/xori, slti/sltiu, lui
                RegDst   = 0;
                RegWrite = 0;
                MemToReg = 0;
                ALUSrc   = 1;
                TrapOverflow = 0;
                MDUEnable = 0;
                MDUOp = MDU_READ_HI;
                MemRead  = 0;
                MemWrite = 0;
                MemSize  = `MEM_WORD;
                MemUnsigned = 0;
                Branch   = 0;
                BranchType = `BR_NONE;
                Jump     = 0;
                JumpReg  = 0;
                Link     = 0;
                LinkToRd = 0;
                Syscall  = 0;
                SignExt  = 1;
                ALUControl = `ALU_INVALID;

                case (opcode)
                    6'b100000,
                    6'b100100,
                    6'b100001,
                    6'b100101,
                    6'b100011: begin // lb/lbu/lh/lhu/lw
                        RegWrite = 1;
                        MemToReg = 1;
                        MemRead  = 1;
                        ALUSrc   = 1;
                        SignExt  = 1;
                        ALUControl = `ALU_ADD;
                        TrapOverflow = (opcode == 6'b001000); // addi traps, addiu does not

                        case (opcode)
                            6'b100000: begin MemSize = `MEM_BYTE; MemUnsigned = 0; end // lb
                            6'b100100: begin MemSize = `MEM_BYTE; MemUnsigned = 1; end // lbu
                            6'b100001: begin MemSize = `MEM_HALF; MemUnsigned = 0; end // lh
                            6'b100101: begin MemSize = `MEM_HALF; MemUnsigned = 1; end // lhu
                            default:   begin MemSize = `MEM_WORD; MemUnsigned = 0; end // lw
                        endcase
                    end
                    6'b101000,
                    6'b101001,
                    6'b101011: begin // sb/sh/sw
                        RegWrite = 0;
                        MemWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 1;
                        ALUControl = `ALU_ADD;

                        case (opcode)
                            6'b101000: begin MemSize = `MEM_BYTE; end // sb
                            6'b101001: begin MemSize = `MEM_HALF; end // sh
                            default:   begin MemSize = `MEM_WORD; end // sw
                        endcase
                    end

                    6'b000100: begin // beq
                        RegWrite = 0;
                        Branch   = 1;
                        BranchType = `BR_BEQ;
                        ALUSrc   = 0;
                        SignExt  = 1;
                        ALUControl = `ALU_SUB;
                    end
                    6'b000101: begin // bne
                        RegWrite = 0;
                        Branch   = 1;
                        BranchType = `BR_BNE;
                        ALUSrc   = 0;
                        SignExt  = 1;
                        ALUControl = `ALU_SUB;
                    end
                    6'b000110: begin // blez
                        RegWrite = 0;
                        Branch   = 1;
                        BranchType = `BR_BLEZ;
                        ALUSrc   = 0;
                        SignExt  = 1;
                        ALUControl = `ALU_PASSB;
                    end
                    6'b000111: begin // bgtz
                        RegWrite = 0;
                        Branch   = 1;
                        BranchType = `BR_BGTZ;
                        ALUSrc   = 0;
                        SignExt  = 1;
                        ALUControl = `ALU_PASSB;
                    end

                    6'b000001: begin // REGIMM: bltz/bgez distinguished by rt
                        RegWrite = 0;
                        Branch   = 1;
                        ALUSrc   = 0;
                        SignExt  = 1;
                        ALUControl = `ALU_PASSB;
                        case (rt)
                            5'b00000: BranchType = `BR_BLTZ; // bltz
                            5'b00001: BranchType = `BR_BGEZ; // bgez
                            default: begin
                                BranchType = `BR_NONE;
                                Branch = 0;
                                ALUControl = `ALU_INVALID;
                            end
                        endcase
                    end

                    6'b001000,
                    6'b001001: begin // addi/addiu
                        RegWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 1;
                        ALUControl = `ALU_ADD;
                    end
                    6'b001100: begin // andi
                        RegWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 0;
                        ALUControl = `ALU_AND;
                    end
                    6'b001101: begin // ori
                        RegWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 0;
                        ALUControl = `ALU_OR;
                    end
                    6'b001110: begin // xori
                        RegWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 0;
                        ALUControl = `ALU_XOR;
                    end
                    6'b001010: begin // slti
                        RegWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 1;
                        ALUControl = `ALU_SLT;
                    end
                    6'b001011: begin // sltiu
                        RegWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 1;
                        ALUControl = `ALU_SLTU;
                    end
                    6'b001111: begin // lui
                        RegWrite = 1;
                        ALUSrc   = 1;
                        SignExt  = 0;
                        ALUControl = `ALU_LUI;
                    end

                    default: begin
                        // leave as invalid
                    end
                endcase
            end
        endcase
    end

endmodule
