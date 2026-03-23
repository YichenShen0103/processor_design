`ifndef ALU_CONTROL_DEFS_VH
`define ALU_CONTROL_DEFS_VH

`define ALU_ADD   5'b00000
`define ALU_SUB   5'b00001
`define ALU_AND   5'b00010
`define ALU_OR    5'b00011
`define ALU_XOR   5'b00100
`define ALU_NOR   5'b00101
`define ALU_SLT   5'b00110
`define ALU_SLTU  5'b00111

`define ALU_SLL   5'b01000
`define ALU_SRL   5'b01001
`define ALU_SRA   5'b01010
`define ALU_SLLV  5'b01011
`define ALU_SRLV  5'b01100
`define ALU_SRAV  5'b01101

`define ALU_LUI   5'b01110
`define ALU_PASSB 5'b01111

`define ALU_INVALID 5'b11111

`endif
