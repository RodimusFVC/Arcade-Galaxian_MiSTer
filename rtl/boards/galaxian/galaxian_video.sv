//  Line buffer / tile merge logic from "FPGA GALAXIAN" by Katsumi Degawa (c) 2004
//  Based on MAME galaxian_v.cpp (Aaron Giles, Couriersud, Robbbert, BSD-3-Clause)
//  Based on MAME fastfred.cpp (Zsolt Vasvari, BSD-3-Clause)
//  Based on MAME 119.cpp (David Haywood, BSD-3-Clause)

module galaxian_video
(
    input               clk,
    input         [2:0] ph,
    input         [8:0] hcnt,
    input         [8:0] vcnt,

    input               flip_x,
    input               flip_y,
    input               crt_flip,       // mirrors shells / missile, which the flip latches do not move in X
    input               stars_on,
    input               pause,
    input               bullet_mode,
    input               rgb_gbr,
    input               gfx_packed,
    input               spr_hi,
    input               spr_ad,
    input         [3:0] ext_mode,
    input         [3:0] vflags2,        // [0] second sprite generator (objram 60-7F), [1] shells at objram C0,
    input         [7:0] vflags3,        // Frogger: [0] scroll and sprite Y nibbles swapped, [1] colour rotated right,
    input         [7:0] vflags4,
    input         [6:0] vflags5,
    input               bgp_we,
    input               bg_en,
    input         [2:0] bg_rgb,
    input         [3:0] gfxbank,
    input               wide,           // Video Eight: 32K planes, tile code = {wide_bank, code}, sprite = {wide_bank, code}
    input         [3:0] wide_bank,
    input         [2:0] col_hi,         // colour bank: palette index bits 7:5 (Video Eight game, Ghostmuncher Galaxian game)
    input               nmy,            // Namennayo: row attributes, sprites on PROM 2, opaque playfield
    input               vt,             // Nuova Videotron: tiles {vt_gb0, code} in the lower 8K, sprites {vt_gb1, code} upper
    input         [1:0] vt_gb0,
    input         [1:0] vt_gb1,
    input               xa_we,
    input         [4:0] xa_a,
    input         [7:0] xa_d,
    output        [7:0] xa_q,
    input               dp,             // Dark Planet: red / blue palette, bullet colour
    input               dp_bc,
    input               gfxbank4,
    input               stars_232,
    input               xb,             // extra boards (fastfred.cpp / 119.cpp): 3 bitplanes in the KN layout (below)
    input         [1:0] xmap,           // 0 Jump Coaster, 1 Fast Freddie, 2 Imago, 3 119
    input               kn_boggy,       // Boggy '84 sprite code / flip bits
    input         [1:0] kn_cbank,       // Kaneko colour bank (palette index bits 7:6)
    input         [1:0] kn_chbank,      // Kaneko char bank (tile code bits 9:8)
    input         [7:0] kn_bgc,         // Kaneko background colour (palette index)
    input         [1:0] x19_bank,       // 119: [1] tile code 0x200, [0] sprite codes C0-FF (else 40-7F)
    input               dma_we,         // Imago sprite DMA: one byte of each plane (gfx2 thirds -> sprite RAM)
    input        [10:0] dma_off,
    input        [12:0] dma_base,

    input         [9:0] cpu_addr,
    input         [7:0] cpu_dout,
    input               vram_we,
    input               obj_we,
    output        [7:0] vram_q,
    output        [7:0] obj_q,

    input        [24:0] ioctl_addr,
    input         [7:0] ioctl_dout,
    input               gfx2_we,
    input               gfxw_we,
    input               tb_we,
    input         [4:0] tb_addr,
    input         [2:0] tb_d,
    input         [7:0] col_bank,
    input               db,
    input         [7:0] db_bg,
    input         [7:0] db_split,
    input               bd_patch,
    input               pal_we,
    input               rcl,
    input         [8:0] rc_h,
    input         [7:0] rc_v,
    input        [11:0] rc_addr,
    input               rc_we,
    output        [7:0] rc_q,
    input               rcg_we,

    output ram_pool_pkg::pram_i_t [5:0] vr_i,
    input  ram_pool_pkg::pram_o_t [5:0] vr_o,
    output ram_pool_pkg::pram_i_t [3:0] gr_i,
    input  ram_pool_pkg::pram_o_t [3:0] gr_o,
    output ram_pool_pkg::pram_i_t       vr7_i,      // Imago sprite RAM planes 0 / 1 (RAM pool block 7)
    input  ram_pool_pkg::pram_o_t       vr7_o,
    output ram_pool_pkg::pram_i_t       vr9_i,      // colour PROM (000-0FF) + background / column PROM (100-17F, D3-D0)
    input  ram_pool_pkg::pram_o_t       vr9_o,      // (RAM pool block 9)

    output              n3a,

    output reg    [7:0] r = 8'd0,
    output reg    [7:0] g = 8'd0,
    output reg    [7:0] b = 8'd0
);

localparam [63:0] RG_LUT = {8'd224, 8'd195, 8'd162, 8'd133, 8'd91, 8'd62, 8'd29, 8'd0};
localparam [31:0] B_LUT  = {8'd217, 8'd148, 8'd69, 8'd0};
localparam [63:0] DP_LUT = {8'hFF, 8'hDE, 8'hB8, 8'h97, 8'h68, 8'h47, 8'h21, 8'h00};   // Dark Planet R / B: 21 / 47 / 97 weights
localparam [31:0] ST_LUT = {8'd255, 8'd214, 8'd194, 8'd0};
// Kaneko colour PROM 4-bit level (1K / 470 / 220 / 100 ohm, 470 ohm pulldown, rounded)
localparam [127:0] KN_LUT = {8'd255, 8'd241, 8'd224, 8'd210, 8'd189, 8'd175, 8'd159, 8'd144,
                             8'd111, 8'd96, 8'd80, 8'd66, 8'd45, 8'd31, 8'd14, 8'd0};

// Extra boards (xb): gfx in the KN layout of the existing gfx blocks (plane n = third n of the ROM region, MSB third 2)
//   block 0: 0000 tiles plane 0 (8K), 2000 sprites plane 0 / Imago web (4K), 3000 red PROM, 4000 tiles plane 2 (8K),
//            6000 sprites plane 2 (4K) / Imago DMA source plane 2 (8K)
//   block 1: 0000 tiles plane 1, 2000 sprites plane 1 / Imago fg, 3000 green PROM, 4000 / 6000 Imago DMA planes 0 / 1
//   block 2: 000 blue PROM
// Plane 2 is a second read of block 0 port B (tiles, ph6) / port A (sprites, ph5-ph0) in slots the other planes leave free;
// the palette read uses port A during the active line (ph4), the Imago DMA source read ph1-ph2.
wire       kn   = xb && xmap != 2'd3;
wire       kff  = xb && xmap == 2'd1;
wire       kim  = xb && xmap == 2'd2;
wire       k19  = xb && xmap == 2'd3;
reg        xb_p2 = 1'b0, xb_s2 = 1'b0, xb_pal = 1'b0, xb_dma = 1'b0, dma_s = 1'b0, im_fw = 1'b0;
reg  [7:0] kn_idx = 8'd0;
reg [14:0] im_b0 = 15'd0, im_b1 = 15'd0;
reg [10:0] dma_o = 11'd0;
reg [12:0] dma_b = 13'd0;

wire [7:0] x = hcnt[7:0];
wire [7:0] y = vcnt[7:0];
wire active  = hcnt[8];

reg  [9:0] vr_addr;
wire [7:0] vr_q;

assign vr_i[0].a_addr = {6'd0, cpu_addr};
assign vr_i[0].a_d    = cpu_dout;
assign vr_i[0].a_we   = vram_we;
assign vr_i[0].b_addr = {6'd0, vr_addr};
assign vr_i[0].b_d    = 8'd0;
assign vr_i[0].b_we   = 1'b0;
assign vram_q = vr_o[0].a_q;
assign vr_q = vr_o[0].b_q;

reg  [7:0] ot_addr;
reg  [9:0] os_addr;
wire [7:0] ot_q, os_q;

assign vr_i[1].a_addr = {6'd0, cpu_addr};
assign vr_i[1].a_d    = cpu_dout;
assign vr_i[1].a_we   = obj_we;
assign vr_i[1].b_addr = {8'd0, ot_addr};
assign vr_i[1].b_d    = 8'd0;
assign vr_i[1].b_we   = 1'b0;
assign obj_q = vr_o[1].a_q;
assign ot_q = vr_o[1].b_q;

assign vr_i[2].a_addr = {6'd0, cpu_addr};
assign vr_i[2].a_d    = cpu_dout;
assign vr_i[2].a_we   = obj_we;
assign vr_i[2].b_addr = {6'd0, os_addr};
assign vr_i[2].b_d    = 8'd0;
assign vr_i[2].b_we   = 1'b0;
assign os_q = vr_o[2].b_q;

reg  [14:0] gs_addr, gt_addr;
wire  [7:0] g0s_q, g1s_q, g0t_q, g1t_q;
wire  [7:0] g1s_raw, g1t_raw;
function [12:0] gfx_remap(input [12:0] i);
    reg [12:0] j;
    begin
        j = i;
        if (db) j = {i[12:4], i[2:0], i[3]};
        else if (vflags4[4]) begin
            j = i & 13'h1A7F;
            j[7]  = i[3] ^ i[10];
            j[8]  = i[1] ^ i[7];
            j[10] = i[0] ^ i[8];
        end
        else if (vflags5[0]) begin
            j = i & 13'h1A7F;
            j[7]  = (i[1] & i[8]) | (~i[1] & i[10]);
            j[8]  = i[7] ^ (i[1] & (i[7] ^ i[10]));
            j[10] = (i[1] & i[7]) | (~i[1] & i[8]);
        end
        else if (vflags5[1]) begin
            j = i & 13'h19BF;
            j[6]  = i[4] ^ i[9] ^ (i[2] & i[10]);
            j[9]  = i[2] ^ i[10];
            j[10] = ~(i[0] ^ i[6]);
        end
        else if (vflags4[5]) begin
            j = i & 13'h1D5F;
            j[5] = i[3] ^ i[7];
            j[7] = i[2] ^ i[9] ^ (i[0] & i[5]) ^ (i[3] & i[7] & (i[0] ^ i[5]));
            j[9] = i[0] ^ i[5] ^ (i[3] & i[7]);
        end
        gfx_remap = j;
    end
endfunction

function [12:0] pk_addr(input [12:0] a, input hi);
    pk_addr = gfx_packed ? {1'b0, a[10:3], hi, a[2:0]} : a;
endfunction

wire [14:0] gs_rd = {gs_addr[14:13], gfx_remap(gs_addr[12:0])};
wire [14:0] gt_rd = {gt_addr[14:13], gfx_remap(gt_addr[12:0])};
wire        ld0 = gfxw_we & ~ioctl_addr[15];                  // gfx block 0 / 1: one 32K download window each
wire        ld1 = gfxw_we & ioctl_addr[15];
wire [14:0] gld = ioctl_addr[14:0];
wire [14:0] ga0 = ld0 | ld1 ? gld : xb ? (xb_pal ? {7'b0110000, kn_idx} : xb_dma ? {2'b11, dma_b} : {xb_s2, gs_rd[13:0]}) :
                 {gs_rd[14:13], pk_addr(gs_rd[12:0], 1'b1)};
wire [14:0] ga1 = ld0 | ld1 ? gld : xb ? (xb_pal ? {7'b0110000, kn_idx} : xb_dma ? {1'b1, dma_s, dma_b} : gs_rd[14:0]) :
                 {gs_rd[14:13], pk_addr(gs_rd[12:0], 1'b0)};
wire  [7:0] g0s_raw, g0t_raw;

assign gr_i[0].a_addr = {1'b0, ga0};
assign gr_i[0].a_d    = ioctl_dout;
assign gr_i[0].a_we   = ld0;
assign gr_i[0].b_addr = xb ? {1'b0, im_fw ? im_b0 : {xb_p2, gt_addr[13:0]}} : {1'b0, gt_rd[14:13], pk_addr(gt_rd[12:0], 1'b1)};
assign gr_i[0].b_d    = 8'd0;
assign gr_i[0].b_we   = 1'b0;
assign g0s_raw = gr_o[0].a_q;
assign g0t_raw = gr_o[0].b_q;

assign gr_i[1].a_addr = {1'b0, ga1};
assign gr_i[1].a_d    = ioctl_dout;
assign gr_i[1].a_we   = ld1;
assign gr_i[1].b_addr = xb ? {1'b0, im_fw ? im_b1 : gt_addr[14:0]} : {1'b0, gt_rd[14:13], pk_addr(gt_rd[12:0], 1'b0)};
assign gr_i[1].b_d    = 8'd0;
assign gr_i[1].b_we   = 1'b0;
assign g1s_raw = gr_o[1].a_q;
assign g1t_raw = gr_o[1].b_q;

reg [2:0] tbank[32];
always @(posedge clk) if (tb_we) tbank[tb_addr] <= tb_d;

wire bpp3 = vflags4[7];
wire [7:0] g2s_q, g2t_q;
assign gr_i[2].a_addr = {4'd0, gfx2_we ? ioctl_addr[11:0] : xb_pal ? {4'd0, kn_idx} : gs_rd[11:0]};
assign gr_i[2].a_d    = ioctl_dout;
assign gr_i[2].a_we   = gfx2_we;
assign gr_i[2].b_addr = {4'd0, gt_rd[11:0]};
assign gr_i[2].b_d    = 8'd0;
assign gr_i[2].b_we   = 1'b0;
assign g2s_q = gr_o[2].a_q;
assign g2t_q = gr_o[2].b_q;

wire [7:0] g1s_sw = vflags3[3] ? {g1s_raw[7:2], g1s_raw[0], g1s_raw[1]} : g1s_raw;
wire [7:0] g1t_sw = vflags3[3] ? {g1t_raw[7:2], g1t_raw[0], g1t_raw[1]} : g1t_raw;
reg  [14:0] gs_rd_d, gt_rd_d;
always @(posedge clk) begin gs_rd_d <= gs_rd; gt_rd_d <= gt_rd; end
function bd_zero(input [13:0] a);
    bd_zero = a < 14'h0008 || (a >= 14'h1000 && a < 14'h10D8) || (a >= 14'h1180 && a < 14'h11D0);
endfunction
assign g0s_q = gfx_packed ? {g0s_raw[7:4], g1s_raw[7:4]} : bd_patch && bd_zero(gs_rd_d[13:0]) ? 8'd0 : g0s_raw;
assign g1s_q = gfx_packed ? {g0s_raw[3:0], g1s_raw[3:0]} : g1s_sw;
assign g0t_q = gfx_packed ? {g0t_raw[7:4], g1t_raw[7:4]} : bd_patch && bd_zero(gt_rd_d[13:0]) ? 8'd0 : g0t_raw;
assign g1t_q = gfx_packed ? {g0t_raw[3:0], g1t_raw[3:0]} : g1t_sw;

// Colour PROM and background PROM live in RAM pool block 9 (written at download on port A). Reads:
//   the PROM columns (Mariner char bank / star column / blue background, Strategy X background) once per 8-pixel column:
//   ph1 port A / B, ph2 port A of the column's first pixel, held in registers for the column (bg_tc ready by the ph5 tile
//   fetch); the colour PROM twice per pixel: ph6 port A = sprite / tile pen (pv / pv3), port B = Dambusters tile /
//   Harem pen-0 / Rock Climber background colour, read straight off the RAM outputs by the ph0 pixel register.
reg  [8:0] p9a = 9'd0, p9b = 9'd0;
reg        bg_tc = 1'b0, bg_mst = 1'b0;
reg  [3:0] bg_col = 4'd0;
wire [7:0] pal_a = vr9_o.a_q;
wire [7:0] pal_b = vr9_o.b_q;
assign vr9_i.a_addr = {7'd0, pal_we ? {1'b0, ioctl_addr[7:0]} : bgp_we ? {2'b01, ioctl_addr[6:0]} : p9a};
assign vr9_i.a_d    = bgp_we ? {4'd0, ioctl_dout[3:0]} : ioctl_dout;
assign vr9_i.a_we   = pal_we | bgp_we;
assign vr9_i.b_addr = {7'd0, p9b};
assign vr9_i.b_d    = 8'd0;
assign vr9_i.b_we   = 1'b0;
wire c4 = vflags5[6];

wire mar = vflags4[6];

// 8 bits wide: dpram_dc's byteena is width_a/8 bits, so narrower widths fail to elaborate in Quartus
reg  [7:0] lb_addr;
reg  [4:0] lb_data;
reg        lb_c3 = 1'b0;
reg        lb_we = 1'b0;
wire [4:0] lb_q;
wire [7:0] lb_q8;
assign     lb_q = lb_q8[4:0];

assign vr_i[3].a_addr = {8'd0, lb_addr};
assign vr_i[3].a_d    = {2'b00, lb_c3, lb_data};
assign vr_i[3].a_we   = lb_we;
assign vr_i[3].b_addr = 16'd0;
assign vr_i[3].b_d    = 8'd0;
assign vr_i[3].b_we   = 1'b0;
assign lb_q8 = vr_o[3].a_q;

reg  [7:0] lb2_addr;
reg  [4:0] lb2_data;
reg        lb2_we = 1'b0;
wire [7:0] lb2_q8;
wire [4:0] lb2_q = lb2_q8[4:0];

assign vr_i[4].a_addr = {8'd0, lb2_addr};
assign vr_i[4].a_d    = {3'b000, lb2_data};
assign vr_i[4].a_we   = lb2_we;
assign vr_i[4].b_addr = 16'd0;
assign vr_i[4].b_d    = 8'd0;
assign vr_i[4].b_we   = 1'b0;
assign lb2_q8 = vr_o[4].a_q;

function [10:0] tile_code(input [7:0] code, input [7:0] attr, input [2:0] bank);
    case (ext_mode)
        4'd1:    tile_code = gfxbank[3] && code[7:6] == 2'b10 ? {2'b01, gfxbank[2], gfxbank[0], code[5:0]} : {2'b00, code};
        4'd2:    tile_code = {1'b0, attr[5], code};
        4'd9:    tile_code = {gfxbank[3], gfxbank[0], code};
        4'd10:   tile_code = {gfxbank[0], 1'b0, code};
        4'd11:   tile_code = {attr[5:4], code};
        4'd13:   tile_code = (gfxbank[2] && code[7:6] == 2'b10) || (gfxbank[3] && code[7:6] == 2'b11) ?
                             {gfxbank4, ~gfxbank4, gfxbank[1], gfxbank[0], code[5:0]} : {2'b00, code};
        4'd3:    tile_code = {gfxbank[1:0], code};
        4'd5:    tile_code = {1'b0, code[7] & gfxbank[0], code};
        4'd7:    tile_code = gfxbank[3] && code[7:6] == 2'b10 ?
                             {2'b00, code} + 10'd128 + {3'd0, gfxbank[0], 6'd0} + {2'd0, gfxbank[2], 7'd0} +
                             {1'b0, ~gfxbank4, 8'd0} : {2'b00, code};
        4'd14,
        4'd15:   tile_code = {bank, code};
        default: tile_code = {2'b00, code};
    endcase
endfunction

reg  [7:0] cur_p0 = 8'd0, cur_p1 = 8'd0, nxt_p0 = 8'd0, nxt_p1 = 8'd0, cur_p2 = 8'd0, nxt_p2 = 8'd0;
reg  [7:0] cur_fg = 8'd0, nxt_fg = 8'd0, cur_web = 8'd0, nxt_web = 8'd0;          // Imago fg / web layers
wire [9:0] xt_code = k19 ? {x19_bank[1], 1'b0, vr_q} : kff ? {kn_chbank, vr_q} : {1'b0, kn_chbank[0], vr_q};
reg  [2:0] cur_col = 3'd0, nxt_col = 3'd0;
reg        cur_c3 = 1'b0, nxt_c3 = 1'b0;
reg  [2:0] t_line;
reg  [7:0] nm_xa[32];                                          // Namennayo row attributes (E000-E01F)
always @(posedge clk) if (xa_we) nm_xa[xa_a] <= xa_d;
assign xa_q = nm_xa[xa_a];
wire [7:0] xa_row = nm_xa[vr_addr[9:5]];
wire [7:0] xn    = {x[7:3] + 5'd1, 3'b000} ^ {8{flip_x}};
wire [7:0] vf    = y ^ {8{flip_y}};
wire [7:0] ot_sc = vflags3[0] ? {ot_q[3:0], ot_q[7:4]} : ot_q;
wire [7:0] t_sum = vf + ot_sc;
function [2:0] col_fix(input [2:0] c);
    col_fix = vflags3[1] ? {c[0], c[2:1]} : c;
endfunction

always @(posedge clk) begin
    if (x[2:0] == 3'd0) begin
        case (ph)
            3'd1: ot_addr <= {2'b00, xn[7:3], 1'b0};
            3'd2: ot_addr <= {2'b00, xn[7:3], 1'b1};
            3'd3: begin vr_addr <= {t_sum[7:3], xn[7:3]}; t_line <= t_sum[2:0]; end
            3'd4: begin nxt_col <= nmy && !ot_q[0] ? xa_row[2:0] : col_fix(ot_q[2:0]); nxt_c3 <= c4 & ot_q[6]; end
            3'd5: if (xb) gt_addr <= {2'b00, xt_code, t_line};
                  else if (db) gt_addr <= {2'b00, ~db_bg[7] || xn[7:3] == 5'd28 ? 2'b11 : 2'b00, vr_q, t_line};
                  else if (vt) gt_addr <= {2'b00, vt_gb0, vr_q, t_line};
                  else if (nmy) gt_addr <= {1'b0, ot_q[0] ? {ot_q[7:1] == 7'b0010000, 2'b00} : xa_row[5:3], vr_q, t_line};
                  else gt_addr <= {wide ? {wide_bank, vr_q} :
                                   {1'b0, tile_code(vr_q, ot_q, ext_mode == 4'd14 ? {1'b0, col_bank[xn[7:5]], 1'b0} : tbank[xn[7:3]]) |
                                          {2'b00, mar & bg_tc, 8'd0}}, t_line};
            3'd6: xb_p2 <= xb;                                    // KN: plane 2 = second read of block 0
            3'd7: if (xb) begin nxt_p2 <= g0t_q; nxt_p1 <= g1t_q; end  // pen = {plane 2, plane 1, plane 0}
                  else begin nxt_p0 <= g0t_q; nxt_p1 <= g1t_q; nxt_p2 <= g2t_q; end
            3'd0: if (xb) begin nxt_p0 <= g0t_q; xb_p2 <= 1'b0; end
            default: ;
        endcase
    end
    if (kim && x[2:0] == 3'd2) begin                      // Imago fg (code from block 6, 1 plane) and web (tile_index & 1FF)
        case (ph)
            3'd3: begin
                im_b0 <= {3'b010, vf[6:3], xn[7:3], vf[2:0]};
                im_b1 <= {4'b0100, vr_o[5].b_q, vf[2:0]};
                im_fw <= 1'b1;
            end
            3'd5: begin nxt_fg <= g1t_q; nxt_web <= g0t_q; im_fw <= 1'b0; end
            default: ;
        endcase
    end
    if (ph == 3'd0 && x[2:0] == 3'd7) begin
        cur_p0  <= nxt_p0;
        cur_p1  <= nxt_p1;
        cur_p2  <= nxt_p2;
        cur_col <= nxt_col;
        cur_c3  <= nxt_c3;
        cur_fg  <= nxt_fg;
        cur_web <= nxt_web;
    end
end

wire [2:0] t_bit = ~(x[2:0] ^ {3{flip_x}});
wire [1:0] t_pen = {cur_p0[t_bit], cur_p1[t_bit]};
wire [2:0] t_pen3 = {cur_p0[t_bit], cur_p1[t_bit], cur_p2[t_bit]};

wire       blank_h = ~active;
wire [2:0] sn      = x[6:4];
wire [7:0] s_vf    = y ^ {8{flip_y}};

reg  [7:0] s_sum;
reg  [5:0] s_code;
reg        s_fx, s_fy, s_hit;
reg  [2:0] s_color;
reg        s_c3, r_c3, spr_c3;
reg  [7:0] s_attr;
reg  [7:0] s_x;
reg  [7:0] sp0h0, sp0h1, sp1h0, sp1h1, sp2h0, sp2h1;

reg        r_hit = 1'b0, r_fx;
reg  [2:0] r_color;
reg  [7:0] r_x;
reg  [7:0] rp0h0, rp0h1, rp1h0, rp1h1, rp2h0, rp2h1;

reg        shell_v = 1'b0, missile_v = 1'b0;
reg  [7:0] shell_x, missile_x, b_y;

wire [3:0] s_row = s_sum[3:0] ^ {4{s_fy}};

function [7:0] spr_ext(input [5:0] code, input [7:0] attr);
    case (ext_mode)
        4'd1:    spr_ext = gfxbank[3] && code[5:4] == 2'b10 ? (rcl ? {2'b01, gfxbank[0], gfxbank[2], code[3:0]} :
                                                                      {2'b01, gfxbank[2], gfxbank[0], code[3:0]}) : {2'b00, code};
        4'd2:    spr_ext = {1'b0, attr[5], code};
        4'd3:    spr_ext = {gfxbank[1:0], code};
        4'd4,
        4'd5:    spr_ext = {2'b01, code};
        4'd6:    spr_ext = {attr[5:4], code};
        4'd7:    spr_ext = gfxbank[3] && code[5:4] == 2'b10 ?
                           {2'b00, code} + 8'd32 + {3'd0, gfxbank[0], 4'd0} + {2'd0, gfxbank[2], 5'd0} +
                           {1'b0, ~gfxbank4, 6'd0} : {2'b00, code};
        4'd8:    spr_ext = {2'b10, code};
        4'd9:    spr_ext = {gfxbank[3], gfxbank[0], code};
        4'd10,
        4'd14:   spr_ext = {gfxbank[0], 1'b1, code};
        4'd11:   spr_ext = {attr[5:4], code};
        4'd12:   spr_ext = {1'b0, attr[4], code};
        4'd13:   spr_ext = (gfxbank[2] && code[5:4] == 2'b10) || (gfxbank[3] && code[5:4] == 2'b11) ?
                           {gfxbank4, ~gfxbank4, gfxbank[1], gfxbank[0], code[3:0]} : {2'b00, code};
        default: spr_ext = {2'b00, code};
    endcase
endfunction

reg  [7:0] s_code8;
wire [7:0] spr_code = db ? {2'b01, s_code} : nmy ? {1'b0, s_attr[3], s_code} : vflags5[3] ? s_code8 : spr_ad ? {s_attr[5], s_attr[4] | s_code8[6], s_code8[5:0]} :
                      spr_ext(s_code, s_attr);

// extra boards: Jump Coaster (code | 40, X flip inverted), Boggy '84 / Fast Freddie (7-bit code, Y flip only; Fast
// Freddie inverted, sprite ROM at 2000), Imago (6-bit code, sprite RAM), 119 (Galaxian code | 40 / C0 by the bank)
wire [7:0] xs_code = k19 ? {x19_bank[0], 1'b1, s_code8[5:0]} : kff || kn_boggy ? {1'b0, s_code8[6:0]} :
                     kim ? {2'b00, s_code8[5:0]} : {2'b01, s_code8[5:0]};
wire [9:0] s_sel = xb ? {1'b0, kff, xs_code} : wide ? {wide_bank, s_code} : vt ? {2'b01, vt_gb1, s_code} : {1'b0, spr_hi, spr_code};
wire [7:0] y16   = y + 8'd16;
wire [1:0] spage = vflags2[3] ? y16[7:6] : 2'b00;
wire [2:0] shb   = vflags2[1] ? 3'b110 : 3'b011;

reg  [7:0] s2_sum;
reg  [5:0] s2_code;
reg        s2_fx, s2_fy, s2_hit;
reg  [2:0] s2_color;
reg  [7:0] s2_attr, s2_x;
reg  [7:0] s2p0h0, s2p0h1, s2p1h0, s2p1h1;
reg        r2_hit = 1'b0, r2_fx;
reg  [2:0] r2_color;
reg  [7:0] r2_x;
reg  [7:0] r2p0h0, r2p0h1, r2p1h0, r2p1h1;

wire [3:0] s2_row   = s2_sum[3:0] ^ {4{s2_fy}};
wire [7:0] spr2_code = spr_ext(s2_code, s2_attr);

always @(posedge clk) begin
    if (blank_h && x[7]) begin
        case (x[3:0])
            4'd0: case (ph)
                3'd1: os_addr <= {spage, 3'b010, sn, 2'd0};
                3'd2: os_addr <= {spage, 3'b010, sn, 2'd1};
                3'd3: begin os_addr <= {spage, 3'b010, sn, 2'd2}; s_sum <= s_vf + (vflags3[0] ? {os_q[3:0], os_q[7:4]} : os_q); end
                3'd4: begin
                    os_addr <= {spage, 3'b010, sn, 2'd3};
                    s_code <= os_q[5:0]; s_code8 <= os_q;
                    s_fx <= kn ? ~kff & ~kn_boggy & ~kim & ~os_q[6] : os_q[6] & ~vflags5[3] & ~spr_ad;
                    s_fy <= kn ? ~kim & (os_q[7] ^ kff) : os_q[7] & ~vflags5[3];
                end
                3'd5: begin s_color <= col_fix(os_q[2:0]); s_c3 <= c4 & os_q[6]; s_attr <= os_q; end
                3'd6: begin s_x <= os_q; s_hit <= s_sum[7:4] == 4'hF; end
                default: ;
            endcase
            4'd1: case (ph)
                3'd1: gs_addr <= {s_sel, s_row[3], 1'b0, s_row[2:0]};
                3'd2: gs_addr <= {s_sel, s_row[3], 1'b1, s_row[2:0]};
                3'd3: if (kim) begin sp0h0 <= vr_o[5].b_q; sp1h0 <= vr7_o.b_q; sp2h0 <= vr7_o.a_q; end
                      else if (xb) begin sp1h0 <= g1s_q; sp2h0 <= g0s_q; end
                      else begin sp0h0 <= g0s_q; sp1h0 <= g1s_q; sp2h0 <= g2s_q; end
                3'd4: if (kim) begin sp0h1 <= vr_o[5].b_q; sp1h1 <= vr7_o.b_q; sp2h1 <= vr7_o.a_q; end
                      else if (xb) begin sp1h1 <= g1s_q; sp2h1 <= g0s_q; end
                      else begin sp0h1 <= g0s_q; sp1h1 <= g1s_q; sp2h1 <= g2s_q; end
                3'd5: if (xb && !kim) begin gs_addr <= {s_sel, s_row[3], 1'b0, s_row[2:0]}; xb_s2 <= 1'b1; end
                3'd6: if (xb && !kim) gs_addr <= {s_sel, s_row[3], 1'b1, s_row[2:0]};
                3'd7: if (xb && !kim) sp0h0 <= g0s_q;
                3'd0: if (xb && !kim) begin sp0h1 <= g0s_q; xb_s2 <= 1'b0; end
                default: ;
            endcase
            4'd2: case (ph)
                3'd1: os_addr <= {2'b00, shb, sn, 2'd1};
                3'd2: os_addr <= {2'b00, shb, sn, 2'd3};
                3'd3: b_y <= s_vf + os_q;
                3'd4: if (b_y == 8'hFF && !vflags2[2]) begin
                          if (sn == 3'd7) begin missile_v <= 1'b1; missile_x <= os_q; end
                          else            begin shell_v   <= 1'b1; shell_x   <= os_q; end
                      end
                default: ;
            endcase
            4'd4: case (ph)
                3'd1: os_addr <= {spage, 3'b011, sn, 2'd0};
                3'd2: os_addr <= {spage, 3'b011, sn, 2'd1};
                3'd3: begin os_addr <= {spage, 3'b011, sn, 2'd2}; s2_sum <= s_vf + os_q; end
                3'd4: begin os_addr <= {spage, 3'b011, sn, 2'd3}; s2_code <= os_q[5:0]; s2_fx <= os_q[6]; s2_fy <= os_q[7]; end
                3'd5: begin s2_color <= os_q[2:0]; s2_attr <= os_q; end
                3'd6: begin s2_x <= os_q; s2_hit <= s2_sum[7:4] == 4'hF && vflags2[0]; end
                default: ;
            endcase
            4'd5: case (ph)
                3'd1: gs_addr <= {2'b00, spr2_code, s2_row[3], 1'b0, s2_row[2:0]};
                3'd2: gs_addr <= {2'b00, spr2_code, s2_row[3], 1'b1, s2_row[2:0]};
                3'd3: begin s2p0h0 <= g0s_q; s2p1h0 <= g1s_q; end
                3'd4: begin s2p0h1 <= g0s_q; s2p1h1 <= g1s_q; end
                default: ;
            endcase
            default: ;
        endcase
    end
    if (ph == 3'd1 && blank_h && x == 8'h80) begin shell_v <= 1'b0; missile_v <= 1'b0; end
    if (ph == 3'd0 && blank_h && x[7] && x[3:0] == 4'h7) begin
        r_hit <= s_hit; r_fx <= s_fx; r_color <= s_color; r_c3 <= s_c3; r_x <= s_x;
        rp0h0 <= sp0h0; rp0h1 <= sp0h1; rp1h0 <= sp1h0; rp1h1 <= sp1h1; rp2h0 <= sp2h0; rp2h1 <= sp2h1;
        r2_hit <= s2_hit; r2_fx <= s2_fx; r2_color <= s2_color; r2_x <= s2_x;
        r2p0h0 <= s2p0h0; r2p0h1 <= s2p0h1; r2p1h0 <= s2p1h0; r2p1h1 <= s2p1h1;
    end
end

wire       rend  = blank_h ? x >= 8'h88 : x < 8'h08;
wire [3:0] ri    = x[3:0] ^ 4'd8;
wire [3:0] rc    = ri ^ {4{r_fx}};
wire [2:0] rbit  = ~rc[2:0];
wire [1:0] r_pen = rc[3] ? {rp0h1[rbit], rp1h1[rbit]} : {rp0h0[rbit], rp1h0[rbit]};
wire [2:0] r_pen3 = rc[3] ? {rp0h1[rbit], rp1h1[rbit], rp2h1[rbit]} : {rp0h0[rbit], rp1h0[rbit], rp2h0[rbit]};
wire [7:0] wa    = r_x + {4'd0, ri};
wire [3:0] rc2   = ri ^ {4{r2_fx}};
wire [2:0] rbit2 = ~rc2[2:0];
wire [1:0] r2_pen = rc2[3] ? {r2p0h1[rbit2], r2p1h1[rbit2]} : {r2p0h0[rbit2], r2p1h0[rbit2]};
wire [7:0] wa2   = r2_x + {4'd0, ri};

function [4:0] lb_merge(input [4:0] buf_v, input [1:0] pn, input [2:0] col);
    reg [1:0] bp;
    reg [2:0] bc;
    reg       any;
    begin
        bp  = buf_v[4:3];
        bc  = buf_v[2:0];
        any = |pn;
        lb_merge[3]  = bp[0] | (pn[0] & ~bp[1]);
        lb_merge[4]  = bp[1] | (pn[1] & ~bp[0]);
        lb_merge[0]  = bc[0] | (any & col[0] & ~bc[1] & ~bc[2]);
        lb_merge[1]  = bc[1] | (any & col[1] & ~bc[2] & ~bc[0]);
        lb_merge[2]  = bc[2] | (any & col[2] & ~bc[0] & ~bc[1]);
    end
endfunction

wire [7:0] ra = flip_x ? 8'd254 - x : x - 8'd1;
reg  [4:0] spr, spr2;

always @(posedge clk) begin
    case (ph)
        3'd1: begin lb_addr <= ra; lb2_addr <= ra; end
        3'd3: begin
            spr  <= lb_q;  spr_c3 <= lb_q8[5]; lb_data  <= 5'd0; lb_c3 <= 1'b0; lb_we  <= active;
            spr2 <= lb2_q; lb2_data <= 5'd0; lb2_we <= active;
        end
        3'd4: begin lb_addr <= wa; lb_we <= 1'b0; lb2_addr <= wa2; lb2_we <= 1'b0; end
        3'd6: begin
            lb_data  <= bpp3 | xb ? (lb_q[4:2] == 3'd0 && r_pen3 != 3'd0 ? {r_pen3, r_color[1:0]} : lb_q) :
                                    lb_merge(lb_q, r_pen, r_color);
            lb_c3    <= xb ? (lb_q[4:2] != 3'd0 ? lb_q8[5] : r_color[2]) : lb_q[4:3] != 2'b00 ? lb_q8[5] : |r_pen & r_c3;
            // 119: sprites clipped 64 pixels on the right, not 16 on the left
            lb_we    <= rend & r_hit & (k19 ? wa <= 8'd190 : (|wa[7:4] | (bpp3 & ~xb)));
            lb2_data <= lb_merge(lb2_q, r2_pen, r2_color);  lb2_we <= rend & r2_hit & |wa2[7:4];
        end
        default: begin lb_we <= 1'b0; lb2_we <= 1'b0; end
    endcase
end

reg  [10:0] rcv_addr;
wire  [7:0] rcv_q;

// block 6 (4K): Rock Climber background RAM (000-7FF), or Imago sprite plane 2 (000-7FF) + fg video RAM (800-BFF, CPU on
// port A); block 7 (4K): Imago sprite planes 0 / 1 (000 / 800). Port B (and block 7 A) = sprite fetch, fg read, DMA write.
reg  [11:0] im6b = 12'd0, im7a = 12'd0, im7b = 12'd0;
reg   [7:0] im6b_d = 8'd0, im7a_d = 8'd0, im7b_d = 8'd0, dd0 = 8'd0, dd1 = 8'd0, dd2 = 8'd0;
reg         im6b_we = 1'b0, im7a_we = 1'b0, im7b_we = 1'b0, dma_pend = 1'b0, dma_wr = 1'b0;
wire [10:0] s_xa = {xs_code[5:0], s_row[3], ph == 3'd2, s_row[2:0]};
always @(posedge clk) begin
    im6b_we <= 1'b0; im7a_we <= 1'b0; im7b_we <= 1'b0;
    if (dma_we) begin dma_pend <= 1'b1; dma_o <= dma_off; dma_b <= dma_base; end
    if (kim) begin
        if (blank_h && x[7] && x[3:0] == 4'd1 && (ph == 3'd1 || ph == 3'd2)) begin
            im7a <= {1'b0, s_xa}; im7b <= {1'b1, s_xa}; im6b <= {1'b0, s_xa};
        end
        if (x[2:0] == 3'd2 && ph == 3'd1) im6b <= {2'b10, vf[7:3], xn[7:3]};
        case (ph)
            3'd1: if (dma_pend && !dma_we) begin xb_dma <= 1'b1; dma_s <= 1'b0; dma_pend <= 1'b0; end
            3'd2: dma_s <= 1'b1;
            3'd3: if (xb_dma) begin dd0 <= gr_o[1].a_q; dd2 <= gr_o[0].a_q; end
            3'd4: if (xb_dma) begin dd1 <= gr_o[1].a_q; xb_dma <= 1'b0; dma_wr <= 1'b1; end
            3'd6: if (dma_wr) begin
                im7a <= {1'b0, dma_o}; im7a_d <= dd0; im7a_we <= 1'b1;
                im7b <= {1'b1, dma_o}; im7b_d <= dd1; im7b_we <= 1'b1;
                im6b <= {1'b0, dma_o}; im6b_d <= dd2; im6b_we <= 1'b1;
                dma_wr <= 1'b0;
            end
            default: ;
        endcase
    end
    else begin xb_dma <= 1'b0; dma_wr <= 1'b0; end
end

assign vr7_i.a_addr = {4'd0, im7a};
assign vr7_i.a_d    = im7a_d;
assign vr7_i.a_we   = im7a_we;
assign vr7_i.b_addr = {4'd0, im7b};
assign vr7_i.b_d    = im7b_d;
assign vr7_i.b_we   = im7b_we;

assign vr_i[5].a_addr = {4'd0, rc_addr};
assign vr_i[5].a_d    = cpu_dout;
assign vr_i[5].a_we   = rc_we;
assign vr_i[5].b_addr = kim ? {4'd0, im6b} : {5'd0, rcv_addr};
assign vr_i[5].b_d    = im6b_d;
assign vr_i[5].b_we   = kim & im6b_we;
assign rc_q = vr_o[5].a_q;
assign rcv_q = vr_o[5].b_q;

reg  [11:0] rcg_addr;
wire  [7:0] rcg_hi, rcg_lo;

assign gr_i[3].a_addr = {3'd0, rcg_we ? ioctl_addr[12:0] : {1'b0, rcg_addr}};
assign gr_i[3].a_d    = ioctl_dout;
assign gr_i[3].a_we   = rcg_we;
assign gr_i[3].b_addr = {3'd0, 1'b1, rcg_addr};
assign gr_i[3].b_d    = 8'd0;
assign gr_i[3].b_we   = 1'b0;
assign rcg_hi = gr_o[3].a_q;
assign rcg_lo = gr_o[3].b_q;

reg  [2:0] rc_row, rc_col;
reg  [3:0] rc_pen = 4'd0;
wire [8:0] rc_bx = {1'b0, x ^ {8{crt_flip}}} + rc_h;
wire [7:0] rc_by = (y ^ {8{crt_flip}}) + rc_v;

always @(posedge clk) begin
    case (ph)
        3'd1: begin rcv_addr <= {rc_by[7:3], rc_bx[8:3]}; rc_row <= rc_by[2:0]; rc_col <= rc_bx[2:0]; end
        3'd3: rcg_addr <= {rcv_q, rc_row, rc_col[2]};
        3'd5: rc_pen <= {rcg_hi[{1'b0, rc_col[1:0]}], rcg_hi[{1'b1, rc_col[1:0]}], rcg_lo[{1'b0, rc_col[1:0]}], rcg_lo[{1'b1, rc_col[1:0]}]};
        default: ;
    endcase
end

localparam [63:0] RC_RG = {8'hFF, 8'hDE, 8'hB8, 8'h97, 8'h68, 8'h47, 8'h21, 8'h00};
localparam [31:0] RC_B  = {8'hFF, 8'hAD, 8'h52, 8'h00};
wire  [7:0] rcp    = pal_b;
wire [23:0] rc_rgb = {RC_RG[rcp[2:0]*8 +: 8], RC_RG[rcp[5:3]*8 +: 8], RC_B[rcp[7:6]*8 +: 8]};

reg  [16:0] sr = 17'd0;
reg   [1:0] sr_hold = 2'd0;
reg  [16:0] sr_frame = 17'd0;
wire [16:0] sr_n = {sr[12] ^ ~sr[0], sr[16:1]};
wire        vsync = ~vcnt[8];
assign      n3a   = ~sr[0];

function [6:0] star(input [16:0] s);
    star = {(s & 17'h1FE01) == 17'h1FE00, ~s[8:3]};
endfunction

reg [6:0] star_a, star_b;

reg  [25:0] blink_cnt = 26'd0;
reg   [1:0] blink = 2'd0;
always @(posedge clk) begin
    if (!pause) begin
        if (blink_cnt == 26'd40874802) begin blink_cnt <= 26'd0; blink <= blink + 2'd1; end
        else blink_cnt <= blink_cnt + 26'd1;
    end
end

always @(posedge clk) begin
    if (!stars_on || (vflags3[5] && vsync)) sr <= 17'd0;
    else if (vsync && pause) sr <= sr_frame;
    else if (active && !vsync && (ph == 3'd2 || ph == 3'd5)) begin
        if (sr_hold != 2'd2 && !flip_x) sr_hold <= sr_hold + 2'd1;
        else sr <= sr_n;
    end
    if (vsync) sr_hold <= 2'd0;
    if (vsync && !pause) sr_frame <= sr;
    if (ph == 3'd1) begin star_a <= star(sr); star_b <= star(sr_n); end
end

wire [4:0] mix = spr2[4:3] != 2'b00 ? spr2 : lb_merge(spr, t_pen, cur_col);
wire [1:0] pen = mix[4:3];
wire       mc3 = spr[4:3] != 2'b00 ? spr_c3 : cur_c3;
wire       nm_spr = nmy & (spr[4:3] != 2'b00);                // Namennayo sprites: second PROM (entries 32-63)
wire [7:0] pv_i = {col_hi | {2'b00, (c4 & mc3) | nm_spr}, mix[2:0], pen};
wire [4:0] m3  = spr[4:2] != 3'd0 ? spr : {t_pen3, cur_col[1:0]};
wire [7:0] pv3_i = {3'b000, m3[1:0], m3[4:2]};
wire       bp3 = bpp3 | k19;
wire       pen_on = bp3 ? m3[4:2] != 3'd0 : pen != 2'd0;
wire [7:0] pvx = pal_a;

wire [7:0] bx = crt_flip ? 8'd255 - x : x;
localparam [191:0] MSH_BUL = {24'h000000, 24'h0000FF, 24'hFF0000, 24'hFF00FF, 24'h00FF00, 24'h00FFFF, 24'hFFFF00, 24'hFFFFFF};
wire [8:0] shell_d   = {1'b0, bx} + {1'b0, shell_x}   - 9'd251;
wire [8:0] missile_d = {1'b0, bx} + {1'b0, missile_x} - 9'd251;
wire       shell_on   = shell_v   & (bullet_mode ? (shell_d == 9'h1FE || shell_d == 9'h1FF) : shell_d < 9'd4);
wire       missile_on = missile_v & (bullet_mode ? (missile_d == 9'h1FE || missile_d == 9'h1FF) : missile_d < 9'd4);

wire       m_st   = bg_mst;
wire       st_en  = (y[0] ^ flip_y) ^ (x[3] ^ flip_x);
wire [6:0] st     = star_b[6] ? star_b : star_a;
wire       st_blk = !vflags3[5] || (blink == 2'd0 ? st[5] : blink == 2'd1 ? st[3] : blink == 2'd2 ? y[1] : 1'b1);
wire       st_on  = stars_on & st_en & st[6] & st_blk & ~(stars_232 & bx >= 8'd232) & ~(vflags4[2] & x[7]) & (~mar | m_st);

wire bg_blue = vflags3[2] & (flip_x ? x >= 8'd128 : x < 8'd128);

wire [7:0] gi    = x < 8'd128 ? x : x < 8'd248 ? x - 8'd120 : 8'd0;
wire [7:0] mi    = x - 8'd128;
wire       brown = vflags4[1] && x >= 8'd128 && x < 8'd248;
wire [8:0] br_r  = {1'b0, mi} + {2'b00, mi[7:1]};
wire [7:0] bg_grad = gi;
wire [1:0] sp    = bg_col[1:0];
wire [4:0] mc    = x[7:3];
wire [3:0] mbg   = mc == 5'd31 ? 4'd0 : bg_col;
wire [7:0] mblue = (mbg[0] ? 8'h0E : 8'h00) + (mbg[1] ? 8'h1F : 8'h00) + (mbg[2] ? 8'h43 : 8'h00) + (mbg[3] ? 8'h8F : 8'h00);
wire [23:0] strat = {~sp[1] & bg_rgb[2] ? 8'h7C : 8'h00, ~sp[1] & bg_rgb[1] ? 8'h3C : 8'h00, ~sp[0] & bg_rgb[0] ? 8'h47 : 8'h00};

wire [8:0] db_edge = 9'd256 - {1'b0, db_split};
wire       db_side = flip_x ? {1'b0, x} >= db_edge : {1'b0, x} < db_edge;
wire [2:0] db_col  = db_side ? db_bg[2:0] : db_bg[6:4];
wire [23:0] db_bgc = {db_col[0] ? 8'h47 : 8'h00, db_col[1] ? 8'h47 : 8'h00, db_col[2] ? 8'h47 : 8'h00};
wire       db_hide = db & db_bg[3] & db_side;
wire [7:0] db_tv   = pal_b;
// Harem (ext 14): tile layer opaque, pen 0 = PROM colour entry 0 of the tile colour (sky / sand)
wire       hm_bg   = ext_mode == 4'd14 || (nmy && (flip_x ? x >= 8'd72 : x < 8'd184));  // + Namennayo playfield
wire [7:0] hm_tv   = pal_b;
always @(posedge clk) begin
    if (x[2:0] == 3'd0) begin
        case (ph)
            3'd1: begin p9a <= {4'b0110, xn[7:3]}; p9b <= {4'b0110, x[7:3] + 5'd1}; end
            3'd2: p9a <= mar ? (flip_x ? {4'b0101, 5'd30 - x[7:3]} : {4'b0100, x[7:3] + 5'd1}) :
                               {4'b0100, flip_x ? ~x[7:3] : x[7:3]};
            3'd3: begin bg_tc <= pal_a[0]; bg_mst <= pal_b[2]; end
            3'd4: bg_col <= pal_a[3:0];
            default: ;
        endcase
    end
    if (ph == 3'd6) begin
        p9a <= {1'b0, bp3 ? pv3_i : pv_i};
        p9b <= {1'b0, db ? {3'b000, cur_col, t_pen} : hm_bg ? {3'b000, cur_col, 2'b00} : {2'b10, rc_pen}};
    end
end

function [23:0] db_rgb(input [7:0] v);
    db_rgb = {RG_LUT[v[5:3]*8 +: 8], B_LUT[v[7:6]*8 +: 8], RG_LUT[v[2:0]*8 +: 8]};
endfunction

reg [23:0] rgb;
always @(*) begin
    if (db_hide)                     rgb = t_pen != 2'd0 && cur_col[2] ? db_rgb(db_tv) :
                                           st_on ? {ST_LUT[{st[4], st[5]}*8 +: 8], ST_LUT[{st[2], st[3]}*8 +: 8], ST_LUT[{st[0], st[1]}*8 +: 8]} :
                                           db_bgc;
    else if ((missile_on | shell_on) && vflags5[4]) rgb = bx[6] ? 24'hFF00FF : MSH_BUL[bx[4:2]*24 +: 24];
    else if ((missile_on | shell_on) && dp) rgb = dp_bc ? 24'h0000EF : 24'hEF0000;
    else if (missile_on)             rgb = vflags3[6] ? 24'hFF00FF : 24'hFFFF00;
    else if (shell_on)               rgb = bullet_mode ? 24'hFFFF00 : 24'hFFFFFF;
    else if (pen_on && db)           rgb = db_rgb(pvx);
    else if (pen_on && dp)           rgb = {DP_LUT[pvx[2:0]*8 +: 8], 8'h00, DP_LUT[pvx[5:3]*8 +: 8]};
    else if (pen_on && vflags5[5])   rgb = {RG_LUT[pvx[2:0]*8 +: 8], B_LUT[pvx[7:6]*8 +: 8], RG_LUT[pvx[5:3]*8 +: 8]};
    else if (pen_on)                 rgb = {RG_LUT[pvx[2:0]*8 +: 8], RG_LUT[pvx[5:3]*8 +: 8], B_LUT[pvx[7:6]*8 +: 8]};
    else if (hm_bg)                  rgb = {RG_LUT[hm_tv[2:0]*8 +: 8], RG_LUT[hm_tv[5:3]*8 +: 8], B_LUT[hm_tv[7:6]*8 +: 8]};
    else if (rcl)                    rgb = rc_rgb;
    else if (st_on)                  rgb = {ST_LUT[{st[4], st[5]}*8 +: 8], ST_LUT[{st[2], st[3]}*8 +: 8], ST_LUT[{st[0], st[1]}*8 +: 8]};
    else if (bg_blue)                rgb = 24'h000047;
    else if (vflags3[4] && bg_en)    rgb = 24'h000056;
    else if (vflags5[2] && bg_en && (flip_x ? x >= 8'd200 : x < 8'd56)) rgb = 24'h000056;
    else if (vflags4[0] && bg_en)    rgb = brown ? {br_r[7:0], mi - {2'b00, mi[7:2]}, {1'b0, mi[7:1]}} :
                                                   {8'h00, bg_grad, bg_grad[6:0], 1'b0};
    else if (vflags4[3])             rgb = strat;
    else if (mar)                    rgb = {16'h0000, mblue};
    else if (db)                     rgb = db_bgc;
    else if (vflags3[7])             rgb = {bg_rgb[2] ? 8'h55 : 8'h00, bg_rgb[1] ? 8'h47 : 8'h00, bg_rgb[0] ? 8'h55 : 8'h00};
    else                             rgb = 24'd0;
end

// Kaneko pixel: Imago fg > sprites > tiles > (Imago stars > web | background
// colour); the index is read from the colour PROMs in gfx blocks 0-2 (port A, ph4 -> ph6)
reg  [1:0] kn_src = 2'd0;
reg        kn_web = 1'b0;
reg [23:0] kn_star = 24'd0;
reg  [3:0] kn_r4 = 4'd0, kn_g4 = 4'd0, kn_b4 = 4'd0;
wire       kn_sp = spr[4:2] != 3'd0;
wire       kn_tp = t_pen3 != 3'd0;
wire       kn_fg = kim & cur_fg[t_bit];
always @(posedge clk) begin
    if (ph == 3'd4) begin
        kn_idx  <= kn_fg ? 8'd17 : kn_sp ? {kn_cbank, spr_c3, spr[1:0], spr[4:2]} : kn_tp ? {kn_cbank, cur_col, t_pen3} : kn_bgc;
        kn_src  <= kn_fg | kn_sp | kn_tp | ~kim ? 2'd0 : st_on ? 2'd1 : 2'd2;
        kn_web  <= cur_web[t_bit];
        kn_star <= {ST_LUT[{st[4], st[5]}*8 +: 8], ST_LUT[{st[2], st[3]}*8 +: 8], ST_LUT[{st[0], st[1]}*8 +: 8]};
        xb_pal  <= kn & active;
    end
    if (ph == 3'd6) begin
        if (xb_pal) begin kn_r4 <= gr_o[0].a_q[3:0]; kn_g4 <= gr_o[1].a_q[3:0]; kn_b4 <= gr_o[2].a_q[3:0]; end
        xb_pal <= 1'b0;
    end
end
wire [23:0] kn_rgb = kn_src == 2'd0 ? {KN_LUT[kn_r4*8 +: 8], KN_LUT[kn_g4*8 +: 8], KN_LUT[kn_b4*8 +: 8]} :
                     kn_src == 2'd1 ? kn_star : kn_web ? 24'h000000 : 24'h500000;

always @(posedge clk) begin
    if (ph == 3'd0) {r, g, b} <= kn ? kn_rgb : rgb_gbr ? {rgb[15:0], rgb[23:16]} : rgb;
end

endmodule
