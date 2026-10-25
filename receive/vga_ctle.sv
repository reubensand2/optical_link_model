// Ideal differential analog front-end bypass. Gain and CTLE frequency response
// can be added later without changing the voltage interfaces. No clock needed.
module vga_ctle (
    input real v_p_in,
    input real v_n_in,
    output real v_p_out,
    output real v_n_out
);
    always_comb begin
        v_p_out = v_p_in;
        v_n_out = v_n_in;
    end
endmodule
