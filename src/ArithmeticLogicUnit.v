module ArithmeticLogicUnit(
    input  [31:0]     A,
    input  [31:0]     B,
    input  [4:0]      lu_control,
    input  [4:0]      shamt,
    output reg [31:0] result,
    output reg        Over,       
    output            Zero         // 用于 beq
);
    `include "ALUControlDefs.vh"

    // Zero flag
    assign Zero = (result == 0);

    always @(*) begin
        Over  = 0;
        result = 32'b0;

        case (lu_control)
            `ALU_ADD: begin
                result = A + B;
                // signed overflow: A and B same sign, result different sign
                Over = (~(A[31] ^ B[31])) & (result[31] ^ A[31]);
            end
            `ALU_SUB: begin
                result = A - B;
                // signed overflow: A and B different sign, result different sign than A
                Over = (A[31] ^ B[31]) & (result[31] ^ A[31]);
            end
            `ALU_AND:   result = A & B;
            `ALU_OR:    result = A | B;
            `ALU_XOR:   result = A ^ B;
            `ALU_NOR:   result = ~(A | B);
            `ALU_SLT:   result = ($signed(A) < $signed(B)) ? 32'd1 : 32'd0;
            `ALU_SLTU:  result = (A < B) ? 32'd1 : 32'd0;

            `ALU_SLL:   result = B << shamt;
            `ALU_SRL:   result = B >> shamt;
            `ALU_SRA:   result = $signed(B) >>> shamt;
            `ALU_SLLV:  result = B << A[4:0];
            `ALU_SRLV:  result = B >> A[4:0];
            `ALU_SRAV:  result = $signed(B) >>> A[4:0];

            `ALU_LUI:   result = B << 16;
            `ALU_PASSB: result = B;

            default:   result = 32'b0;
        endcase
    end
endmodule
