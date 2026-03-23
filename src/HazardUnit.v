module HazardUnit(
    input wire [4:0] IF_ID_Rs,
    input wire [4:0] IF_ID_Rt,
    input wire [4:0] ID_EX_Rt,
    input wire       ID_EX_MemRead,
    output reg       Stall
);

    always @(*) begin
        Stall = 0;
        if (ID_EX_MemRead && ((ID_EX_Rt == IF_ID_Rs) || (ID_EX_Rt == IF_ID_Rt))) begin
            Stall = 1;
        end
    end

endmodule
