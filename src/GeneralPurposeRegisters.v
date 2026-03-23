module GeneralPurposeRegisters(
    input wire clock,
    input wire reset,
    input wire writeEnabled,
    input wire [31:0] programCounter,
    input wire [4:0] readReg1,
    input wire [4:0] readReg2,
    input wire [4:0] writeReg,
    input wire [31:0] writeInput,
    output wire [31:0] readData1,
    output wire [31:0] readData2,
    output wire [31:0] debug_v0,
    output wire [31:0] debug_a0
);
    reg [31:0] regfile [0:31];
    integer i;

    // Asynchronous read ports. Register $0 is hardwired to 0.
    assign readData1 = (readReg1 == 5'd0) ? 32'b0 : regfile[readReg1];
    assign readData2 = (readReg2 == 5'd0) ? 32'b0 : regfile[readReg2];

    // Debug/observer outputs (architectural state)
    assign debug_v0 = regfile[5'd2];
    assign debug_a0 = regfile[5'd4];

    // Synchronous write and reset. Keep $0 == 0.
    always @(posedge clock or posedge reset) begin
        if (reset) begin
            for (i = 0; i < 32; i = i + 1)
                regfile[i] <= 32'b0;
        end else begin
            if (writeEnabled) begin
                // Suppress reset/bubble artifacts (e.g. PC==0 during early pipeline fill).
                // Still log all architectural writes (including writes to $0) once PC is valid.
                if (programCounter != 32'h00000000) begin
                    $display("@%h: $%d <= %h", programCounter, writeReg, writeInput);
                end
                if (writeReg != 5'd0) begin
                    regfile[writeReg] <= writeInput;
                end
            end
        end
    end
endmodule
