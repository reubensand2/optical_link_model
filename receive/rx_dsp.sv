module rx_dsp #(
    parameter int unsigned N_SYMBOLS = 64,  // Must be positive
    parameter int unsigned B_ADC = 7,
    parameter int unsigned B_DSP = 12, // Must be >= B_ADC for this bypass
    parameter int unsigned N_TAPS = 3
) (
    input logic     clk,
    input logic     rst,
    input logic     valid_in,
    input logic signed [B_ADC-1:0] adc_data_in [N_SYMBOLS-1:0],
    input real fir_taps [N_TAPS-1:0],

    output logic signed [B_DSP-1:0] dsp_data [N_SYMBOLS-1:0],
    output logic valid_out
);

    // Registered FIR bypass. Preserve ADC code units, with sign extension.
    // No fractional bits are added; fir_taps is reserved and currently unused.
    always_ff @(posedge clk or negedge rst) begin
        if (!rst) begin
            valid_out <= 1'b0;
            for (int i = 0; i < N_SYMBOLS; i++)
                dsp_data[i] <= '0;
        end else begin
            valid_out <= valid_in;
            if (valid_in)
                for (int i = 0; i < N_SYMBOLS; i++)
                    dsp_data[i] <= adc_data_in[i];
        end
    end
endmodule
