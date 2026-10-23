module tx_dsp #(
    parameter int unsigned N_SYMBOLS = 64,
    parameter int unsigned N_TAPS = 3,
    parameter int unsigned B_DAC = 7        // DAC resolution; must be >= 3
) (
    input logic     clk,
    input logic     rst,
    input logic signed [2:0] pam4_symbols [N_SYMBOLS-1:0],
    input real fir_taps [N_TAPS-1:0],

    output logic signed [B_DAC-1:0] dsp_data_out [N_SYMBOLS-1:0]
);
    // Registered FIR bypass. Keep the coefficient interface for the future
    // filter; fir_taps is currently unused. Symbol 0 remains earliest in time.
    // The signed source is sign-extended on assignment, preserving its value.
    always_ff @(posedge clk or negedge rst) begin
        if (!rst) begin
            for (int i = 0; i < N_SYMBOLS; i++)
                dsp_data_out[i] <= '0;
        end else begin
            for (int i = 0; i < N_SYMBOLS; i++)
                dsp_data_out[i] <= pam4_symbols[i];
        end
    end
endmodule
