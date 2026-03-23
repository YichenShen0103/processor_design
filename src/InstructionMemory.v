module InstructionMemory(
    input  wire [31:0] address,
    output wire [31:0] instruction
);
    // PC reset base is 0x00003000 in this lab.
    // Use base-relative indexing so large programs don't wrap every 4KB.
    localparam [31:0] IMEM_BASE = 32'h00003000;

    // 4K words = 16KB instruction memory (enough for the random-asms images)
    reg [31:0] memory [0:4095];

    wire [31:0] word_index = (address - IMEM_BASE) >> 2;

    assign instruction = (word_index < 32'd4096) ? memory[word_index[11:0]] : 32'b0;

    integer file, i, status;
    reg [31:0] val;

    initial begin
        // Load from index 0, PC 0x3000 truncates to index 0.
        // Allow overriding the image via simulator plusarg:
        //   vvp simv +imem=test/data/your_image.txt
        reg [1023:0] imemFile;
        if (!$value$plusargs("imem=%s", imemFile)) begin
            imemFile = "test/data/code1.txt";
        end
        
        // Initialize memory to 0
        for (i = 0; i < 4096; i = i + 1)
            memory[i] = 32'b0;

        // Use $fscanf to avoid "Not enough words" warning from $readmemh
        file = $fopen(imemFile, "r");
        if (file) begin
            i = 0;
            while (!$feof(file) && i < 4096) begin
                status = $fscanf(file, "%h", val);
                if (status == 1) begin
                    memory[i] = val;
                    i = i + 1;
                end
            end
            $fclose(file);
        end else begin
            $display("Error: Could not open file %s", imemFile);
            $finish;
        end
    end
endmodule
