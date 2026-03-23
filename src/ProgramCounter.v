module ProgramCounter (
    input wire clk,
    input wire reset,
    input wire [31:0] next_pc,
    output reg [31:0] pc
);
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            pc <= 32'h00003000;  // PC should be initialized to 0x3000 on reset
        end else begin
            pc <= next_pc;
        end
    end
endmodule