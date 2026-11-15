`timescale 1ns / 1ps

module tb_prbs13_checker;
    parameter int ACQUIRE_WORDS = 3;
    logic clk = 0;
    logic rst_n = 0, en = 0, clear_counts = 0, valid_in = 0;
    logic [127:0] data_in = 0;
    wire ready, global_error;
    wire [127:0] bit_errors;
    wire [63:0] error_count, bit_count;
    logic [12:0] tx_state = 13'h1537;
    logic [127:0] word_data, damaged, mask;

    prbs13_checker_128b #(.ACQUIRE_WORDS(ACQUIRE_WORDS)) dut (.*);
    always #5 clk = ~clk;

    // Independent stimulus source, advanced only when producing another word.
    task automatic next_word(output logic [127:0] value);
        for (int i = 0; i < 128; i++) begin
            value[i] = tx_state[0];
            tx_state = {tx_state[12]^tx_state[2]^tx_state[1]^tx_state[0],
                        tx_state[12:1]};
        end
    endtask

    task automatic send(input logic [127:0] value);
        @(negedge clk);
        data_in = value;
        valid_in = 1;
        @(posedge clk);
        #1;
        valid_in = 0;
    endtask

    task automatic expect_counts(input logic [63:0] bits_expected,
                                 input logic [63:0] errors_expected);
        if (bit_count !== bits_expected || error_count !== errors_expected)
            $fatal(1, "Counts: got %0d/%0d, expected %0d/%0d errors/bits",
                   error_count, bit_count, errors_expected, bits_expected);
    endtask

    task automatic acquire;
        for (int i = 0; i < ACQUIRE_WORDS; i++) begin
            next_word(word_data);
            send(word_data);
            if (ready !== (i == ACQUIRE_WORDS-1))
                $fatal(1, "Incorrect acquisition length at word %0d", i);
            expect_counts(0, 0);
        end
    endtask

    initial begin
        #1 rst_n = 1;
        #1 rst_n = 0;
        @(negedge clk);
        rst_n = 1;
        en = 1;

        // All-zero and unknown words must never establish a phase.
        send('0);
        send('x);
        send('z);
        if (ready !== 0) $fatal(1, "Invalid data acquired lock");
        expect_counts(0, 0);

        // A corrupted seed must fail its own continuation check.
        next_word(word_data);
        damaged = word_data;
        damaged[0] = ~damaged[0];
        send(damaged);
        if (ready !== 0) $fatal(1, "Corrupted seed acquired lock");

        // Error outside the seed also fails validation.
        next_word(word_data);
        damaged = word_data;
        damaged[80] = ~damaged[80];
        send(damaged);
        if (ready !== 0) $fatal(1, "Damaged candidate acquired lock");

        if (ACQUIRE_WORDS > 1) begin
            next_word(word_data);
            send(word_data);
            // Invalid cycles neither validate nor advance the candidate.
            repeat (4) @(negedge clk);
            if (ready !== 0) $fatal(1, "Idle cycles acquired lock");
            next_word(word_data);
            damaged = word_data;
            damaged[90] = ~damaged[90];
            send(damaged);
            if (ready !== 0) $fatal(1, "Failed verification acquired lock");
        end
        acquire(); // Must retry from scratch after failed verification.

        next_word(word_data);
        send(word_data);
        expect_counts(128, 0);
        if (global_error !== 0 || bit_errors !== 0)
            $fatal(1, "Clean word flagged");

        // One input error -> exactly one measured error; no error multiplication.
        mask = 128'b1 << 17;
        next_word(word_data);
        send(word_data ^ mask);
        expect_counts(256, 1);
        if (bit_errors !== mask || global_error !== 1 || ready !== 1)
            $fatal(1, "Incorrect single-error result");
        repeat (3) @(negedge clk);
        expect_counts(256, 1);
        next_word(word_data);
        send(word_data);
        expect_counts(384, 1);
        if (global_error !== 0) $fatal(1, "Error changed reference phase");

        // Burst and X/Z bits are counted individually; reference stays locked.
        next_word(word_data);
        damaged = word_data ^ 128'hf;
        damaged[60] = 1'bx;
        damaged[61] = 1'bz;
        send(damaged);
        expect_counts(512, 7);
        if (ready !== 1) $fatal(1, "Errors dropped lock");
        next_word(word_data);
        send(word_data);
        expect_counts(640, 7);
        if (global_error !== 0) $fatal(1, "Burst changed reference phase");

        // Clear on a valid edge: drop that word from counts, but consume phase.
        @(negedge clk);
        clear_counts = 1;
        next_word(word_data);
        data_in = ~word_data;
        valid_in = 1;
        @(posedge clk);
        #1;
        valid_in = 0;
        expect_counts(0, 0);
        if (ready !== 1 || global_error !== 0 || bit_errors !== 0)
            $fatal(1, "Counter clear lost lock or retained error results");
        @(negedge clk);
        clear_counts = 0;
        next_word(word_data);
        send(word_data);
        expect_counts(128, 0);

        // Clear with no valid data also preserves phase.
        @(negedge clk);
        clear_counts = 1;
        @(posedge clk);
        #1;
        expect_counts(0, 0);
        @(negedge clk);
        clear_counts = 0;
        next_word(word_data);
        send(word_data);
        expect_counts(128, 0);

        // Disabling explicitly discards phase and requires full reacquisition.
        @(negedge clk);
        en = 0;
        @(posedge clk);
        #1;
        if (ready !== 0) $fatal(1, "Disable retained lock");
        expect_counts(0, 0);
        @(negedge clk);
        en = 1;
        acquire();
        next_word(word_data);
        send(word_data);
        expect_counts(128, 0);

        // Asynchronous reset clears lock even without a sampling edge.
        @(negedge clk);
        rst_n = 0;
        #1;
        if (ready !== 0) $fatal(1, "Reset retained lock");
        expect_counts(0, 0);
        $display("PASS: validated PRBS13 checker (ACQUIRE_WORDS=%0d)", ACQUIRE_WORDS);
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Checker test timed out");
    end
endmodule
