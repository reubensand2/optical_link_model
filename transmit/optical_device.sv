module optical_device #(
    parameter real P_LASER = 2.0e-3,     // Input CW laser power, W; no insertion loss
    parameter real V_PI = 6.0,           // Differential voltage for pi arm-phase change, V
    parameter real V_BIAS = -V_PI / 2.0  // Effective differential bias; increasing quadrature
) (
    input real v_p,
    input real v_n,
    input real bias_offset_v, // Runtime differential bias offset; zero for static runs
    output real p_opt_out
);
    localparam real PI = 3.14159265358979323846;
    real v_diff;

    // Lossless, memoryless push-pull MZM intensity response. v_p-v_n is already
    // differential; no extra factor of two is applied. V_BIAS is an effective
    // phase-bias voltage, independent of the electrical input common mode.
    // V_BIAS=-V_PI/2 gives P=P_LASER/2 at zero drive and positive dP/dV.
    // The bench supplies bias drift through bias_offset_v; no noise/bandwidth model.
    always_comb begin
        v_diff = v_p - v_n;
        p_opt_out = 0.5 * P_LASER * (1.0 + $cos(PI * (V_BIAS + bias_offset_v + v_diff) / V_PI));
    end
endmodule
