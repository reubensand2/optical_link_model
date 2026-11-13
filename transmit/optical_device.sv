module optical_device #(
    parameter real P_BIAS = 1.0e-3,       // Output power at zero differential drive, W
    parameter real K_W_PER_V = 0.25e-3,   // Ideal intensity-modulation slope, W/V
    parameter real P_LASER = 2.0e-3       // Maximum available optical power, W
) (
    input real v_p,
    input real v_n,
    output real p_opt_out
);
    // Ideal linear intensity modulator, not a physical MZM transfer yet.
    // Optical power cannot be negative or exceed the available laser power.
    // Bandwidth, insertion loss, and nonlinear modulation can be added later.
    always_comb begin
        p_opt_out = P_BIAS + K_W_PER_V * (v_p-v_n);
        if (p_opt_out < 0.0)
            p_opt_out = 0.0;
        else if (p_opt_out > P_LASER)
            p_opt_out = P_LASER;
    end
endmodule
