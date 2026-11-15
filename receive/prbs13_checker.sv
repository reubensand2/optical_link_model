// Check one word containing 128 CONSECUTIVE PRBS bits, bit 0 earliest.
// Same serial recurrence as the TX: b[n+13]=b[n+12]^b[n+2]^b[n+1]^b[n].
// Acquire from received bits, validate, then run an independent reference.
module prbs13_checker_128b #(
    // Includes the candidate word (115 checked bits) and subsequent full words.
    // All validation bits must match. The word establishing lock is not counted.
    parameter int unsigned ACQUIRE_WORDS = 3 // Must be >= 1
) (
    input  logic clk,
    input  logic rst_n,
    input  logic en,
    input  logic clear_counts, // Synchronous; preserves phase and acquisition.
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
    integer unsigned verified_words;

    initial begin
        if (ACQUIRE_WORDS < 1)
            $fatal(1, "ACQUIRE_WORDS must be >= 1");
    end

    always_comb begin
        logic [12:0] s;
        // SEEK: first 13 bits propose a phase; the remaining 115 validate it.
        // VERIFY/LOCKED: advance only the candidate/independent reference.
        if (!ready && verified_words == 0) s = data_in[12:0];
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
            verified_words <= 0;
        end else if (!en) begin
            // Disabling starts a fresh measurement and reacquisition.
            expected_state <= '0;
            ready <= 1'b0;
            global_error <= 1'b0;
            bit_errors <= '0;
            error_count <= '0;
            bit_count <= '0;
            verified_words <= 0;
        end else begin
            if (clear_counts) begin
                error_count <= '0;
                bit_count <= '0;
                global_error <= 1'b0;
                bit_errors <= '0;
            end
            if (valid_in) begin
                if (!ready) begin
                    // No BER counts or error results until lock. A failed
                    // candidate is discarded; try a fresh seed next valid word.
                    if (!$isunknown(data_in) && data_in[12:0] != 13'b0 &&
                        word_errors == 0) begin
                        expected_state <= expected_next;
                        if (verified_words == ACQUIRE_WORDS-1) begin
                            ready <= 1'b1;
                        end else begin
                            verified_words <= verified_words + 1;
                        end
                    end else begin
                        verified_words <= 0;
                    end
                end else begin
                    // Never reseed on measurement errors. Even on a counter
                    // clear, consume the word so sequence phase is preserved.
                    expected_state <= expected_next;
                    if (!clear_counts) begin
                        bit_errors <= errors_next;
                        global_error <= |errors_next;
                        error_count <= error_count + word_errors;
                        bit_count <= bit_count + 64'd128;
                    end
                end
            end
        end
    end
endmodule
