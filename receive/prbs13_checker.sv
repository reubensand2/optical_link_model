// Check one word containing 128 CONSECUTIVE PRBS bits, bit 0 earliest.
// Same serial recurrence as the TX: b[n+13]=b[n+12]^b[n+2]^b[n+1]^b[n].
// en starts/stops a measurement; valid_in marks a new word within that run.
module prbs13_checker_128b (
    input  logic clk,
    input  logic rst_n,
    input  logic en,
    input  logic valid_in, // Hold state/counts between complete received words.
    input  logic [127:0] data_in,
    output logic ready,
    output logic global_error,
    output logic [127:0] bit_errors,
    output logic [63:0] error_count,
    output logic [63:0] bit_count
);
    logic [12:0] expected_state, expected_next;
    logic [127:0] errors_next;
    integer word_errors;

    always_comb begin
        logic [12:0] s;
        // 1. First word: its first 13 bits establish the unknown sequence phase.
        //    Later words: use only our independent reference state.
        if (!ready) s = data_in[12:0];
        else        s = expected_state;
        errors_next = '0;
        word_errors = 0;
        // 2. Predict/check 128 consecutive bits, exactly like unrolling the TX.
        for (int i = 0; i < 128; i++) begin
            // Case inequality counts an unknown received bit as an error.
            errors_next[i] = (data_in[i] !== s[0]);
            word_errors = word_errors + errors_next[i];
            s = {s[12] ^ s[2] ^ s[1] ^ s[0], s[12:1]};
        end
        expected_next = s; // Reference is now positioned at the NEXT word.
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expected_state <= '0;
            ready <= 1'b0;
            global_error <= 1'b0;
            bit_errors <= '0;
            error_count <= '0;
            bit_count <= '0;
        end else if (!en) begin
            // Disabling starts a fresh measurement and reacquisition.
            expected_state <= '0;
            ready <= 1'b0;
            global_error <= 1'b0;
            bit_errors <= '0;
            error_count <= '0;
            bit_count <= '0;
        end else if (!valid_in) begin
            // No word this cycle. Keep phase, counters, and last check result.
        end else if (!ready) begin
            // The acquisition word is excluded from BER counts. It must be
            // clean: acquisition learns phase, rather than proving PRBS lock.
            if (!$isunknown(data_in) && data_in[12:0] != 13'b0) begin
                expected_state <= expected_next;
                ready <= 1'b1;
            end
            global_error <= $isunknown(data_in) || data_in[12:0] == 13'b0;
        end else begin
            // 3. Count mismatches. Received errors never alter the reference.
            expected_state <= expected_next;
            bit_errors <= errors_next;
            global_error <= |errors_next;
            error_count <= error_count + word_errors;
            bit_count <= bit_count + 64'd128;
        end
    end
endmodule
