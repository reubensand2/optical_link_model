module tx_dsp #(
    parameter int unsigned N_SYMBOLS = 64,
    parameter int unsigned N_TAPS = 3,
    parameter int unsigned B_DAC = 7,       // DAC resolution; must be >= 3
    parameter int OUTPUT_GAIN = ((2**(B_DAC-1))-1) / 3 // Positive integer; 21 at 7 bits
) (
    input logic     clk,
    input logic     rst,
    input logic signed [2:0] pam4_symbols [N_SYMBOLS-1:0],
    input real fir_taps [N_TAPS-1:0],

    output logic signed [B_DAC-1:0] dsp_data_out [N_SYMBOLS-1:0]
);
    // Registered FIR bypass. Keep the coefficient interface for the future
    // filter; fir_taps is currently unused. Symbol 0 remains earliest in time.
    // Scale the centered amplitudes into DAC codes. Reduce OUTPUT_GAIN later
    // if the FIR needs headroom. Saturation prevents two's-complement wraparound.
    localparam int MAX_CODE = (2**(B_DAC-1))-1;
    localparam int MIN_CODE = -(2**(B_DAC-1));

    always_ff @(posedge clk or negedge rst) begin
        integer scaled;
        if (!rst) begin
            for (int i = 0; i < N_SYMBOLS; i++)
                dsp_data_out[i] <= '0;
        end else begin
            for (int i = 0; i < N_SYMBOLS; i++) begin
                scaled = int'($signed(pam4_symbols[i])) * OUTPUT_GAIN;
                if (scaled > MAX_CODE)
                    dsp_data_out[i] <= MAX_CODE;
                else if (scaled < MIN_CODE)
                    dsp_data_out[i] <= MIN_CODE;
                else
                    dsp_data_out[i] <= scaled;
            end
        end
    end
endmodule
