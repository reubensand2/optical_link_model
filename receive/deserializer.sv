`timescale 1ps / 1fs

module deserializer_1to64_128G (
    input   logic           clk_64g,
    input   logic           rst_n,
    input   logic           data_in,
    output  logic   [63:0]  data_out,
    output  logic           global_error
);

    logic clk_32g, clk_16g, clk_8g, clk_4g, clk_2g;
    logic [31:0] data_32b;
    logic [15:0] data_16b;
    logic [7:0]  data_8b;
    logic [3:0]  data_4b;
    logic [1:0]  data_2b;
    logic [63:0] error_bus;

    clk_divider clk_64to32 (
        .clk(clk_64g),
        .rst_n(rst_n),
        .clk_divided(clk_32g)
    );

    clk_divider clk_32to16 (
        .clk(clk_32g),
        .rst_n(rst_n),
        .clk_divided(clk_16g)
    );

    clk_divider clk_16to8 (
        .clk(clk_16g),
        .rst_n(rst_n),
        .clk_divided(clk_8g)
    );

    clk_divider clk_8to4 (
        .clk(clk_8g),
        .rst_n(rst_n),
        .clk_divided(clk_4g)
    );

    clk_divider clk_4to2 (
        .clk(clk_4g),
        .rst_n(rst_n),
        .clk_divided(clk_2g)
    );

    des_stage #(.WIDTH(1)) des_1to2 (
        .clk(clk_64g),
        .rst_n(rst_n),
        .data_in(data_in),
        .data_out(data_2b)
    );

    des_stage #(.WIDTH(2)) des_2to4 (
        .clk(clk_32g),
        .rst_n(rst_n),
        .data_in(data_2b),
        .data_out(data_4b)
    );

    des_stage #(.WIDTH(4)) des_4to8 (
        .clk(clk_16g),
        .rst_n(rst_n),
        .data_in(data_4b),
        .data_out(data_8b)
    );

    des_stage #(.WIDTH(8)) des_8to16 (
        .clk(clk_8g),
        .rst_n(rst_n),
        .data_in(data_8b),
        .data_out(data_16b)
    );

    des_stage #(.WIDTH(16)) des_16to32 (
        .clk(clk_4g),
        .rst_n(rst_n),
        .data_in(data_16b),
        .data_out(data_32b)
    );

    des_stage #(.WIDTH(32)) des_32to64 (
        .clk(clk_2g),
        .rst_n(rst_n),
        .data_in(data_32b),
        .data_out(data_out)
    );
    
    PRBS07_DCheck_1bit prbs7_check_array [63:0] (
        .clk(clk_2g),
        .rstb(rst_n),
        .prbs_in(data_out),
        .error(error_bus)
    );

    assign global_error = |error_bus;

endmodule


module des_stage #(
    parameter WIDTH = 8
) (
    input   logic                   clk,
    input   logic                   rst_n,
    input   logic [WIDTH-1:0]       data_in,
    output  logic [(2*WIDTH)-1:0]   data_out
);
    logic [WIDTH-1:0] out_upper_buff;

    always_ff @(posedge clk) begin
        if (!rst_n)
            out_upper_buff <= '0;
        else
            out_upper_buff <= data_in;
    end

    always_ff @(negedge clk) begin
        if (!rst_n)
            data_out <= '0;
        else begin
            data_out[(2*WIDTH)-1:WIDTH] <= out_upper_buff;
            data_out[WIDTH-1:0]         <= data_in;
        end
    end
endmodule

// already defined in serializer.sv
// module clk_divider (
//     input   logic   clk,
//     input   logic   rst_n,
//     output  logic   clk_divided
// );

//     always_ff @(posedge clk or negedge rst_n) begin
//         if (!rst_n)
//             clk_divided <= '0;
//         else    
//             clk_divided <= ~clk_divided;
//     end
    
// endmodule

module PRBS07_DCheck_1bit(
    input   logic   clk,              // Clock input
    input   logic   rstb,             // Asynchronous active-low reset  
    input   logic   prbs_in,          // PRBS input from Rx `des
    output  logic   error             // Error output, high if mismatch detected
);

    // Internal registers for holding the shift register state and ignore counter
    logic [6:0] shift_reg;

    // Feedback wire for PRBS07
    logic feedback;
    assign feedback =  shift_reg[6] ^ shift_reg[5];

    always @(posedge clk or negedge rstb) begin
        if (!rstb) begin
            shift_reg <= 7'b1;  // Non-zero initial state
            error <= 1'b0;
        end else begin
                error <= feedback^prbs_in; 
                shift_reg <= shift_reg << 1;
                shift_reg[0] <= prbs_in;
        end
    end

endmodule