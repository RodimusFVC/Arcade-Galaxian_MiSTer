//  Based on MAME galaxian.cpp (Aaron Giles, Couriersud, Stephane Humbert, Robbbert, BSD-3-Clause)

// ioctl index 0 map: one window per store, each set's data packed from the store's start
//   00000-0FFFF prog_rom 0-64K        14000-140FF colour PROM       14100-1415F background / column PROM
//   16000-16FFF gfx block 2           18000-1BFFF rom0 (sound CPU)  1C000-1FFFF aux (samples / speech ROMs, 16K)
//   2C000-2DFFF gfx block 3           30000-3FFFF prog_rom 64-128K  40000-47FFF gfx block 0   48000-4FFFF gfx block 1
// aux: Moon Shuttle samples / Digitalker / TMS5110 data from 0, 8039 program from 0 and data from 1000 (Space Battle);
// the A.D. 2083 sequencer PROM (aux 2000-201F) is also latched by tmsprom.
module selector
(
    input  logic [24:0] ioctl_addr,
    output logic        prog_cs,
    output logic        snd_cs,
    output logic        bgp_cs,
    output logic        gfx2_cs,
    output logic        pal_cs,
    output logic        aux_cs,
    output logic        tmsp_cs,
    output logic        rcg_cs,
    output logic        progh_cs,
    output logic        gfxw_cs
);
    always_comb begin
        {prog_cs, gfx2_cs, pal_cs, snd_cs, bgp_cs, aux_cs, tmsp_cs, rcg_cs, progh_cs, gfxw_cs} = '0;

        if      (ioctl_addr < 25'h10000) prog_cs = 1'b1;
        else if (ioctl_addr >= 25'h14000 && ioctl_addr < 25'h14100) pal_cs = 1'b1;   // 256 entries (Video Eight)
        else if (ioctl_addr >= 25'h14100 && ioctl_addr < 25'h14160) bgp_cs = 1'b1;
        else if (ioctl_addr >= 25'h16000 && ioctl_addr < 25'h17000) gfx2_cs = 1'b1;
        else if (ioctl_addr >= 25'h18000 && ioctl_addr < 25'h1C000) snd_cs = 1'b1;
        else if (ioctl_addr >= 25'h1C000 && ioctl_addr < 25'h20000) aux_cs = 1'b1;
        else if (ioctl_addr >= 25'h2C000 && ioctl_addr < 25'h2E000) rcg_cs  = 1'b1;
        else if (ioctl_addr >= 25'h30000 && ioctl_addr < 25'h40000) progh_cs = 1'b1;   // program ROM 10000-1FFFF
        else if (ioctl_addr >= 25'h40000 && ioctl_addr < 25'h50000) gfxw_cs = 1'b1;    // gfx blocks 0 / 1 (32K each)
        tmsp_cs = aux_cs && ioctl_addr[13:5] == 9'h100;
    end
endmodule
