module DataMemory(
    input wire clock,                 
    input wire reset,                
    input wire writeEnabled,
    input wire [31:0] programCounter,
    input wire [31:0] address,       
    input wire [31:0] writeInput,    
    input wire [1:0] accessSize,
    input wire unsignedLoad,
    output wire [31:0] readResult     
);
    `include "MemoryDefs.vh"
    reg [31:0] data [0:2047];
    
    wire [10:0] index = address[12:2];
    wire [1:0]  byteOffset = address[1:0];

    wire [31:0] word = data[index];

    // Read path with sub-word extract + extend
    reg [31:0] readValue;
    always @(*) begin
        readValue = word;
        case (accessSize)
            `MEM_BYTE: begin
                case (byteOffset)
                    2'b00: readValue = unsignedLoad ? {24'b0, word[7:0]}   : {{24{word[7]}},  word[7:0]};
                    2'b01: readValue = unsignedLoad ? {24'b0, word[15:8]}  : {{24{word[15]}}, word[15:8]};
                    2'b10: readValue = unsignedLoad ? {24'b0, word[23:16]} : {{24{word[23]}}, word[23:16]};
                    default: readValue = unsignedLoad ? {24'b0, word[31:24]} : {{24{word[31]}}, word[31:24]};
                endcase
            end
            `MEM_HALF: begin
                // Use address[1] to choose lower/upper half; misaligned accesses are not trapped here.
                if (byteOffset[1] == 1'b0)
                    readValue = unsignedLoad ? {16'b0, word[15:0]} : {{16{word[15]}}, word[15:0]};
                else
                    readValue = unsignedLoad ? {16'b0, word[31:16]} : {{16{word[31]}}, word[31:16]};
            end
            default: begin
                readValue = word;
            end
        endcase
    end

    assign readResult = readValue;

    integer i;
    always @(posedge clock) begin
        if (reset) begin
            for (i = 0; i < 2048; i = i + 1) begin
                data[i] <= 32'b0;     
            end
        end 
        else if (writeEnabled) begin
            reg [31:0] newWord;
            reg [31:0] alignedAddress;
            alignedAddress = {address[31:2], 2'b00};
            newWord = word;
            case (accessSize)
                `MEM_BYTE: begin
                    case (byteOffset)
                        2'b00: newWord = {word[31:8],  writeInput[7:0]};
                        2'b01: newWord = {word[31:16], writeInput[7:0], word[7:0]};
                        2'b10: newWord = {word[31:24], writeInput[7:0], word[15:0]};
                        default: newWord = {writeInput[7:0], word[23:0]};
                    endcase
                end
                `MEM_HALF: begin
                    if (byteOffset[1] == 1'b0)
                        newWord = {word[31:16], writeInput[15:0]};
                    else
                        newWord = {writeInput[15:0], word[15:0]};
                end
                default: begin
                    newWord = writeInput;
                end
            endcase

            data[index] <= newWord;
            // MARS-like behavior/logging: treat store as a write to the containing word
            // Example: @0x00003004: *0x00001230  = 0xaabb11dd
            $display("@%08h: *%08h <= %08h", programCounter, alignedAddress, newWord);
        end
    end
endmodule
