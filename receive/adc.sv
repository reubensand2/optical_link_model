module adc #(
    parameter int unsigned N_SYMBOLS = 64,  // Must be even and >= 2
    parameter int unsigned B_ADC = 7,      // ADC resolution; 3..30 for this model
    parameter real V_FS_DIFF = 4.0         // Differential input range, volts
) (
    input logic     clk, // Full-rate sampling clock; one sample per rising edge
    input logic     rst, // Active-low asynchronous reset
    input real      v_p,
    input real      v_n,

    output logic signed [B_ADC-1:0] adc_data_out [N_SYMBOLS-1:0],
    output logic valid_out, // Word available; held high after first complete group
    output logic clk_parallel // clk/N_SYMBOLS; capture on rising edges
);
    localparam real V_LSB = V_FS_DIFF / (2.0**B_ADC);
    localparam int MAX_CODE = (2**(B_ADC-1))-1;
    localparam int MIN_CODE = -(2**(B_ADC-1));

    logic signed [B_ADC-1:0] sample_buffer [N_SYMBOLS-1:0];
    integer sample_index;

    // Publish on a sampling rising edge, capture on the following falling edge.
    // The output bank therefore has half a sampling period of setup time before
    // each parallel rising edge. No parallel edges occur before the first word.
    // This is an ideal related-clock interface, not an asynchronous CDC bridge.
    always_ff @(negedge clk or negedge rst) begin
        if (!rst)
            clk_parallel <= 1'b0;
        else if (valid_out && sample_index == 0)
            clk_parallel <= 1'b1;
        else if (sample_index == N_SYMBOLS/2)
            clk_parallel <= 1'b0;
    end

    // Ideal time-interleaving behavior: each edge fills the next logical lane.
    // Lane 0 is earliest in time. No explicit SAR or 8x8 hierarchy is modeled.
    // Conversion is instantaneous; the output group is published on its last
    // sampling edge. Sample with a defined phase away from DAC transitions.
    always_ff @(posedge clk or negedge rst) begin
        real code_real;
        integer code;
        if (!rst) begin
            sample_index <= 0;
            valid_out <= 1'b0;
            for (int i = 0; i < N_SYMBOLS; i++) begin
                sample_buffer[i] <= '0;
                adc_data_out[i] <= '0;
            end
        end else begin
            code_real = (v_p-v_n) / V_LSB;

            // Saturate before real-to-integer conversion. $rtoi truncates,
            // so explicitly round to nearest, with half-code ties away from 0.
            if (code_real >= MAX_CODE)
                code = MAX_CODE;
            else if (code_real <= MIN_CODE)
                code = MIN_CODE;
            else if (code_real >= 0.0)
                code = $rtoi(code_real + 0.5);
            else
                code = $rtoi(code_real - 0.5);

            sample_buffer[sample_index] <= code;
            if (sample_index == N_SYMBOLS-1) begin
                // Include the current sample directly: its buffer NBA has
                // not executed yet at this edge.
                for (int i = 0; i < N_SYMBOLS; i++) begin
                    if (i == N_SYMBOLS-1) adc_data_out[i] <= code;
                    else adc_data_out[i] <= sample_buffer[i];
                end
                valid_out <= 1'b1;
                sample_index <= 0;
            end else begin
                sample_index <= sample_index + 1;
            end
        end
    end
endmodule
