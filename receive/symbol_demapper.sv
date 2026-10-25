module symbol_demapper #(
    parameter int unsigned N_SYMBOLS = 64
) (
    input logic     clk,
    input logic     rst,
    input logic     valid_in,
    input logic signed [2:0] pam4_symbols [N_SYMBOLS-1:0],

    output logic [2*N_SYMBOLS-1:0] data_out,
    output logic valid_out
);
    // Inverse TX Gray mapping. Restore the earliest bit to data_out[2*i]
    // and the second bit to data_out[2*i+1]; symbol 0 is earliest in time.
    always_ff @(posedge clk or negedge rst) begin
        if (!rst) begin
            data_out <= '0;
            valid_out <= 1'b0;
        end
        else begin
            valid_out <= valid_in;
            if (valid_in) begin
                for (int i = 0; i < N_SYMBOLS; i++) begin
                    case (pam4_symbols[i])
                        -3'sd3: {data_out[2*i], data_out[2*i+1]} <= 2'b00;
                        -3'sd1: {data_out[2*i], data_out[2*i+1]} <= 2'b01;
                         3'sd1: {data_out[2*i], data_out[2*i+1]} <= 2'b11;
                         3'sd3: {data_out[2*i], data_out[2*i+1]} <= 2'b10;
                        default: {data_out[2*i], data_out[2*i+1]} <= 'x;
                    endcase
                end
            end
        end
    end

endmodule
