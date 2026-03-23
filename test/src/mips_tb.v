module mips_tb;

reg reset, clock;

// Change the TopLevel module's name to yours
TopLevel topLevel(.reset(reset), .clock(clock));

integer k;
integer i;
initial begin
    // Hold reset for one cycle
    reset = 1;
    clock = 0; #1;
    clock = 1; #1;
    clock = 0; #1;
    reset = 0; #1;

    #1;
    for (k = 0; k < 50000; k = k + 1) begin // 500 clocks
        clock = 1; #1;
        clock = 0; #1;
    end

    // Please finish with `syscall`, finishes here may mean the clocks are not enough
    $finish;
end

    
endmodule

