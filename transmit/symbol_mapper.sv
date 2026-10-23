module symbol_mapper #(
    parameter int unsigned N_SYMBOLS = 64
) (
    input logic     clk,
    input logic     rst,
    input logic [2*N_SYMBOLS-1:0] data_in,

    output logic signed [2:0] pam4_symbols [N_SYMBOLS-1:0]
);
    // Symbol 0 is earliest in time. Within each pair, the earliest PRBS
    // bit is the MSB of the Gray label: {data_in[2*i], data_in[2*i+1]}.
    // Gray labels in increasing amplitude order: 00, 01, 11, 10.
    // Outputs are signed digital amplitudes, not voltages.
    always_ff @(posedge clk or negedge rst) begin
        if (!rst) begin
            for (int i = 0; i < N_SYMBOLS; i++)
                pam4_symbols[i] <= 3'sd0;
        end 
        else begin
            for (int i = 0; i < N_SYMBOLS; i++) begin
                case ({data_in[2*i], data_in[2*i+1]})
                    2'b00: pam4_symbols[i] <= -3'sd3;
                    2'b01: pam4_symbols[i] <= -3'sd1;
                    2'b11: pam4_symbols[i] <=  3'sd1;
                    2'b10: pam4_symbols[i] <=  3'sd3;
                    default: pam4_symbols[i] <= 'x;
                endcase
            end
        end
    end

endmodule
