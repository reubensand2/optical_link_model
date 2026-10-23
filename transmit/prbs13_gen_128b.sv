module prbs13_gen_128b #(
    parameter int unsigned N_BITS = 128,
    parameter logic [12:0] SEED = 13'h1fff
) (
    input  logic              clk,
    input  logic              rst,
    input  logic              en,
    output logic [N_BITS-1:0] data_out
);

    // PRBS13: x^13 + x^12 + x^2 + x + 1  (period 2^13 - 1 = 8191)
    // Fibonacci LFSR: next_bit = s[12] ^ s[2] ^ s[1] ^ s[0]
    // s[0] is the oldest bit (next to be emitted), s[12] the newest.

    logic [12:0]        lfsr_q, lfsr_d;
    logic [N_BITS-1:0]  bits_d;

    // Unroll N_BITS serial LFSR steps into one clock cycle
    always_comb begin
        logic [12:0] s;
        logic        fb;

        s = lfsr_q;
        for (int i = 0; i < N_BITS; i++) begin
            bits_d[i] = s[0];                    // bit i of this word (i=0 is earliest in time)
            fb        = s[12] ^ s[2] ^ s[1] ^ s[0];
            s         = {fb, s[12:1]};
        end
        lfsr_d = s;
    end

    always_ff @(posedge clk or negedge rst) begin
        if (!rst) begin
            lfsr_q   <= SEED;
            data_out <= '0;
        end else if (en) begin
            lfsr_q   <= lfsr_d;
            data_out <= bits_d;
        end
    end


endmodule
