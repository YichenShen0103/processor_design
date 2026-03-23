`ifndef PIPELINE_DEFS_VH
`define PIPELINE_DEFS_VH

typedef struct packed {
    logic RegDst;
    logic RegWrite;
    logic MemToReg;
    logic ALUSrc;
    logic [4:0] ALUControl;
    logic TrapOverflow; // for add/addi/sub (signed) overflow exception
    logic MDUEnable;
    logic [2:0] MDUOp;
    logic MemRead;
    logic MemWrite;
    logic [1:0] MemSize;
    logic MemUnsigned; // for loads: 1=zero-extend, 0=sign-extend (lb/lh vs lbu/lhu)
    logic Branch;
    logic [2:0] BranchType;
    logic Jump;
    logic JumpReg;
    logic Link;
    logic LinkToRd; // for jalr: write return address to rd (vs $31)
    logic Syscall;
    logic SignExt;
} ControlSignals;

typedef struct packed {
    logic [31:0] pc;
    logic [31:0] instr;
    logic [31:0] pc_plus_4;
} IF_ID_Reg_t;

typedef struct packed {
    logic [31:0] pc;
    logic [31:0] instr;
    logic [31:0] pc_plus_4;
    logic [31:0] read_data1;
    logic [31:0] read_data2;
    logic [31:0] sign_ext_imm;
    logic [4:0]  rs;
    logic [4:0]  rt;
    logic [4:0]  rd;
    logic [4:0]  shamt;
    ControlSignals ctrl;
} ID_EX_Reg_t;

typedef struct packed {
    logic [31:0] pc;
    logic [31:0] instr;
    logic [31:0] pc_plus_4;
    logic [31:0] alu_result;
    logic [31:0] write_data; // Data to be written to memory (from rt)
    logic [4:0]  write_reg;  // Destination register (rd or rt or 31)
    logic        overflow_exception;
    ControlSignals ctrl;
} EX_MEM_Reg_t;

typedef struct packed {
    logic [31:0] pc;
    logic [31:0] instr;
    logic [31:0] pc_plus_4;
    logic [31:0] mem_read_data;
    logic [31:0] alu_result;
    logic [4:0]  write_reg;
    logic        overflow_exception;
    ControlSignals ctrl;
} MEM_WB_Reg_t;

`endif
