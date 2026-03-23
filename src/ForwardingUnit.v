module ForwardingUnit(
    input wire [4:0] ID_EX_Rs,
    input wire [4:0] ID_EX_Rt,
    input wire [4:0] EX_MEM_Rd,
    input wire       EX_MEM_RegWrite,
    input wire [4:0] MEM_WB_Rd,
    input wire       MEM_WB_RegWrite,
    output reg [1:0] ForwardA,
    output reg [1:0] ForwardB
);

    always @(*) begin
        // ForwardA
        ForwardA = 2'b00;
        if (EX_MEM_RegWrite && (EX_MEM_Rd != 0) && (EX_MEM_Rd == ID_EX_Rs)) begin
            ForwardA = 2'b10;
        end else if (MEM_WB_RegWrite && (MEM_WB_Rd != 0) && (MEM_WB_Rd == ID_EX_Rs)) begin
            ForwardA = 2'b01;
        end

        // ForwardB
        ForwardB = 2'b00;
        if (EX_MEM_RegWrite && (EX_MEM_Rd != 0) && (EX_MEM_Rd == ID_EX_Rt)) begin
            ForwardB = 2'b10;
        end else if (MEM_WB_RegWrite && (MEM_WB_Rd != 0) && (MEM_WB_Rd == ID_EX_Rt)) begin
            ForwardB = 2'b01;
        end
    end

endmodule
