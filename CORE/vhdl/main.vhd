----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Wrapper for the MiSTer core that runs exclusively in the core's clock domain
--
-- Operation Wolf (Taito 1987): Jotego's jtrastan core
--
--   CPU code, sound code and ADPCM samples: HyperRAM (hr_rom_cache.vhd)
--   Tile and sprite graphics, C-chip ROMs:  BRAM, loaded by QNICE
--   Work RAM, video RAMs:                   BRAM (jtrastan_m65.v)
--   Light gun:                              joystick / cursor keys or a 1351 mouse in port 1
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.video_modes_pkg.all;
use work.globals.all;

entity main is
   generic (
      G_VDNUM                 : natural                     -- amount of virtual drives
   );
   port (
      clk_main_i              : in  std_logic;
      reset_soft_i            : in  std_logic;
      reset_hard_i            : in  std_logic;
      pause_i                 : in  std_logic;

      -- MiSTer core main clock speed:
      -- Make sure you pass very exact numbers here, because they are used for avoiding clock drift at derived clocks
      clk_main_speed_i        : in  natural;

      -- Video output (native 320x240, 5 bits per colour)
      video_ce_o              : out std_logic;
      video_ce_ovl_o          : out std_logic;
      video_red_o             : out std_logic_vector(4 downto 0);
      video_green_o           : out std_logic_vector(4 downto 0);
      video_blue_o            : out std_logic_vector(4 downto 0);
      video_vs_o              : out std_logic;
      video_hs_o              : out std_logic;
      video_hblank_o          : out std_logic;
      video_vblank_o          : out std_logic;

      -- Audio output (Signed PCM)
      audio_left_o            : out signed(15 downto 0);
      audio_right_o           : out signed(15 downto 0);

      -- M2M Keyboard interface
      kb_key_num_i            : in  integer range 0 to 79;    -- cycles through all MEGA65 keys
      kb_key_pressed_n_i      : in  std_logic;                -- low active: debounced feedback: is kb_key_num_i pressed right now?

      -- MEGA65 joysticks and paddles/mouse/potentiometers
      joy_1_up_n_i            : in  std_logic;
      joy_1_down_n_i          : in  std_logic;
      joy_1_left_n_i          : in  std_logic;
      joy_1_right_n_i         : in  std_logic;
      joy_1_fire_n_i          : in  std_logic;

      joy_2_up_n_i            : in  std_logic;
      joy_2_down_n_i          : in  std_logic;
      joy_2_left_n_i          : in  std_logic;
      joy_2_right_n_i         : in  std_logic;
      joy_2_fire_n_i          : in  std_logic;

      pot1_x_i                : in  std_logic_vector(7 downto 0);
      pot1_y_i                : in  std_logic_vector(7 downto 0);
      pot2_x_i                : in  std_logic_vector(7 downto 0);
      pot2_y_i                : in  std_logic_vector(7 downto 0);

      -- On-Screen-Menu selections (core clock domain)
      osm_control_i           : in  std_logic_vector(255 downto 0);

      -- ROM download from QNICE into BRAM (QNICE clock domain)
      dn_clk_i                : in  std_logic;
      dn_addr_i               : in  std_logic_vector(18 downto 0);   -- byte offset within the file
      dn_data_i               : in  std_logic_vector(7 downto 0);
      dn_scr_wr_i             : in  std_logic;
      dn_obj_wr_i             : in  std_logic;
      dn_mask_wr_i            : in  std_logic;                      -- C-chip uPD78C11 mask ROM
      dn_eprom_wr_i           : in  std_logic;                      -- C-chip EPROM

      -- HyperRAM: Avalon master in the core clock domain (mega65.vhd adds the clock domain crossing)
      hr_reset_i              : in  std_logic;                      -- HyperRAM reset, synchronized to clk_main_i
      hr_write_o              : out std_logic;
      hr_read_o               : out std_logic;
      hr_address_o            : out std_logic_vector(31 downto 0);
      hr_writedata_o          : out std_logic_vector(15 downto 0);
      hr_byteenable_o         : out std_logic_vector( 1 downto 0);
      hr_burstcount_o         : out std_logic_vector( 7 downto 0);
      hr_readdata_i           : in  std_logic_vector(15 downto 0);
      hr_readdatavalid_i      : in  std_logic;
      hr_waitrequest_i        : in  std_logic;
      hr_error_o              : out std_logic                       -- a HyperRAM line fill timed out (debug)
   );
end entity main;

architecture synthesis of main is

-- Keyboard: low active, one bit per MEGA65 key number (see keyboard.vhd)
signal keyboard_n        : std_logic_vector(79 downto 0);

constant m65_1           : integer := 56; -- Player 1 start
constant m65_2           : integer := 59; -- Player 2 start
constant m65_5           : integer := 16; -- Coin 1
constant m65_6           : integer := 19; -- Coin 2
constant m65_9           : integer := 32; -- Service
constant m65_up_crsr     : integer := 73; -- Up
constant m65_vert_crsr   : integer := 7;  -- Down
constant m65_left_crsr   : integer := 74; -- Left
constant m65_horz_crsr   : integer := 2;  -- Right
constant m65_z           : integer := 12; -- Bullet  (button 1)
constant m65_x           : integer := 23; -- Grenade (button 2)
constant m65_space       : integer := 60; -- Bullet
constant m65_return      : integer := 1;  -- Grenade
constant m65_capslock    : integer := 72; -- Pause

signal reset             : std_logic;

-- Cabinet
signal cab_1p            : std_logic_vector(1 downto 0);
signal coin              : std_logic_vector(1 downto 0);
signal joystick1         : std_logic_vector(5 downto 0);
signal joystick2         : std_logic_vector(5 downto 0);
signal dsw_a             : std_logic_vector(7 downto 0);
signal dsw_b             : std_logic_vector(7 downto 0);
signal fire2_1_n         : std_logic;
-- POTX button: only trusted once the line has been seen high (something drives it)
signal potx_armed        : std_logic := '0';
signal potx_low_cnt      : unsigned(24 downto 0) := (others => '0');
signal mouse_mode        : std_logic;   -- Commodore 1351 (proportional) in port 1
signal amiga_mode        : std_logic;   -- Amiga (quadrature) mouse in port 1
signal any_mouse         : std_logic;
signal bullet_n          : std_logic;
signal grenade_n         : std_logic;

-- Light gun
signal vs                : std_logic;
signal vs_d              : std_logic := '0';
signal gun_joy           : std_logic_vector(3 downto 0);
signal gun_sensty        : std_logic_vector(1 downto 0);
signal mouse_old_x       : unsigned(6 downto 0) := (others => '0');
signal mouse_old_y       : unsigned(6 downto 0) := (others => '0');
signal mouse_dx          : std_logic_vector(7 downto 0) := (others => '0');
signal mouse_dy          : std_logic_vector(7 downto 0) := (others => '0');
signal mouse_strobe      : std_logic := '0';
-- Amiga mouse: synchronised quadrature lines {right, down} (X) and {left, up} (Y), and the
-- movement counted since the last frame
signal amq_x, amq_x_d    : std_logic_vector(1 downto 0) := "11";
signal amq_y, amq_y_d    : std_logic_vector(1 downto 0) := "11";
signal amq_x_s           : std_logic_vector(1 downto 0) := "11";
signal amq_y_s           : std_logic_vector(1 downto 0) := "11";
signal am_acc_x          : signed(7 downto 0) := (others => '0');
signal am_acc_y          : signed(7 downto 0) := (others => '0');
-- Mouse speed: remainders (in quarter counts) carried from frame to frame
signal mres_x, mres_y    : signed(2 downto 0) := (others => '0');
signal mouse_mul         : integer range 1 to 6;

-- C-chip ROMs
signal cchip_mask_addr   : std_logic_vector(11 downto 0);
signal cchip_mask_data   : std_logic_vector(7 downto 0);
signal cchip_eprom_addr  : std_logic_vector(12 downto 0);
signal cchip_eprom_data  : std_logic_vector(7 downto 0);

-- Video
signal pxl_cen           : std_logic;
signal pxl2_cen          : std_logic;
signal lhbl              : std_logic;
signal lvbl              : std_logic;

-- ROM buses (JTFRAME naming)
signal main_addr         : std_logic_vector(18 downto 1);
signal main_cs           : std_logic;
signal main_data         : std_logic_vector(15 downto 0);
signal main_ok           : std_logic;
signal snd_addr          : std_logic_vector(15 downto 0);
signal snd_cs            : std_logic;
signal snd_data16        : std_logic_vector(15 downto 0);
signal snd_ok            : std_logic;
signal pcm0_addr         : std_logic_vector(18 downto 0);
signal pcm0_cs           : std_logic;
signal pcm0_data16       : std_logic_vector(15 downto 0);
signal pcm0_ok           : std_logic;
signal pcm1_addr         : std_logic_vector(18 downto 0);
signal pcm1_cs           : std_logic;
signal pcm1_data16       : std_logic_vector(15 downto 0);
signal pcm1_ok           : std_logic;
signal scr0_addr         : std_logic_vector(19 downto 2);
signal scr0_cs           : std_logic;
signal scr0_data         : std_logic_vector(31 downto 0);
signal scr0_ok           : std_logic;
signal scr1_addr         : std_logic_vector(19 downto 2);
signal scr1_cs           : std_logic;
signal scr1_data         : std_logic_vector(31 downto 0);
signal scr1_ok           : std_logic;
signal obj_addr          : std_logic_vector(19 downto 2);
signal obj_cs            : std_logic;
signal obj_data          : std_logic_vector(31 downto 0);
signal obj_ok            : std_logic;

signal hr_cs             : std_logic_vector(3 downto 0);
signal hr_ok             : std_logic_vector(3 downto 0);

-- Tile ROM: one BRAM port, shared by the two PC080SN layers
signal scr_rom_addr      : std_logic_vector(16 downto 0);
signal scr_rom_q         : std_logic_vector(31 downto 0);
signal scr_turn          : std_logic := '0';
signal scr_turn_d        : std_logic := '0';
signal scr_tag0          : std_logic_vector(18 downto 2) := (others => '1');
signal scr_tag1          : std_logic_vector(18 downto 2) := (others => '1');
signal scr_issue_addr    : std_logic_vector(18 downto 2);
signal scr_pending       : std_logic_vector(18 downto 2) := (others => '1');
signal scr0_q            : std_logic_vector(31 downto 0);
signal scr1_q            : std_logic_vector(31 downto 0);
signal scr_val0          : std_logic := '0';
signal scr_val1          : std_logic := '0';

-- Sprite ROM
signal obj_rom_q         : std_logic_vector(31 downto 0);
signal obj_tag           : std_logic_vector(18 downto 2) := (others => '1');
signal obj_val           : std_logic := '0';

begin

   reset <= reset_soft_i or reset_hard_i;

   ---------------------------------------------------------------------------------------------
   -- Inputs (all active low, JTFRAME convention)
   --
   -- Operation Wolf has no joystick: the player aims the gun and has two buttons, Bullet and
   -- Grenade (jtrastan feeds them to the C-chip from joystick1 bits 4 and 5).
   --
   -- Aiming with a joystick (default): port 1 or the cursor keys move the crosshair, Fire / Z /
   --    Space shoot, the second button (POTX, e.g. a two-button pad) / X / Return throw a grenade.
   -- Aiming with a Commodore 1351 mouse (or compatible) in port 1: moving the mouse moves the
   --    crosshair, left button (joystick fire) shoots, right button (joystick up) throws a
   --    grenade. The cursor keys still move the crosshair.
   -- Aiming with an Amiga mouse in port 1: the mouse sends quadrature pulses on the four
   --    direction lines (decoded below), the left button is joystick fire and shoots, the
   --    right button is on pin 9 (POTX) and throws a grenade. The cursor keys still work.
   ---------------------------------------------------------------------------------------------

   mouse_mode <= osm_control_i(C_MENU_AIM_MOUSE);
   amiga_mode <= osm_control_i(C_MENU_AIM_AMIGA);
   any_mouse  <= mouse_mode or amiga_mode;

   -- Second button, read like a joystick's second fire button on a POT line:
   -- Joystick mode: second button of a two-button pad on POTX, pressed = POTX below 128.
   -- Amiga mode: the right mouse button is on pin 9 = POTX, pressed = POTX below 128.
   --    Measured on hardware (mouSTer, drive-LED debug build): at rest POTX and POTY are both
   --    128 or above; with the right button held POTX drops below 128, POTY does not move.
   --    The MEGA65 can only read this line, not drive it high like the Amiga's Paula, so an
   --    original Amiga mouse needs a pull-up adapter (about 2k from pin 7 to pin 9) or an
   --    adapter that drives the line (see the AExp core's documentation).
   -- 1351 mode: the POT lines carry the mouse position, the right button is joystick up.
   --
   -- An empty port also reads POTX below 128 (nothing pulls the line up), which looked like
   -- a button held down for good. So the button only counts once POTX has been seen at 128 or
   -- above, i.e. a pad or mouse is driving the line. If POTX then stays low
   -- (about 0.3 s: device unplugged, or button held that long) it stops counting until the line goes high
   -- again.
   p_potx_button : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if pot1_x_i(7) = '1' then
            potx_armed   <= '1';
            potx_low_cnt <= (others => '0');
         elsif potx_low_cnt(24) = '1' then           -- 2^24 cycles = about 0.3 s at 53 MHz
            potx_armed   <= '0';
         else
            potx_low_cnt <= potx_low_cnt + 1;
         end if;
      end if;
   end process p_potx_button;

   fire2_1_n  <= '0' when pot1_x_i(7) = '0' and potx_armed = '1' and mouse_mode = '0' else '1';

   bullet_n   <= joy_1_fire_n_i and keyboard_n(m65_z) and keyboard_n(m65_space);
   grenade_n  <= fire2_1_n and keyboard_n(m65_x) and keyboard_n(m65_return) and
                 (joy_1_up_n_i or not mouse_mode);

   -- {button 2, button 1, up, down, left, right}: the game only reads the buttons
   joystick1  <= grenade_n & bullet_n & "1111";
   joystick2  <= (others => '1');

   -- Crosshair movement by direction, active high {up, down, left, right}. With a mouse the
   -- joystick lines carry mouse data, so only the cursor keys move the crosshair digitally.
   gun_joy(3) <= not (keyboard_n(m65_up_crsr)   and (joy_1_up_n_i    or any_mouse));
   gun_joy(2) <= not (keyboard_n(m65_vert_crsr) and (joy_1_down_n_i  or any_mouse));
   gun_joy(1) <= not (keyboard_n(m65_left_crsr) and (joy_1_left_n_i  or any_mouse));
   gun_joy(0) <= not (keyboard_n(m65_horz_crsr) and (joy_1_right_n_i or any_mouse));

   -- Mouse speed: crosshair movement per mouse count = mouse_mul / 2
   mouse_mul  <= 1 when osm_control_i(C_MENU_MSPD_SLOW)   = '1' else   -- x0.5
                 4 when osm_control_i(C_MENU_MSPD_FAST)   = '1' else   -- x2
                 6 when osm_control_i(C_MENU_MSPD_FASTER) = '1' else   -- x3
                 2;                                                    -- x1 (normal)

   -- Crosshair speed with the joystick (jtframe_lightgun_joyemu: pixels per frame)
   gun_sensty <= "10" when osm_control_i(C_MENU_AIMSPD_SLOW)   = '1' else   -- 3
                 "11" when osm_control_i(C_MENU_AIMSPD_MEDIUM) = '1' else   -- 5
                 "01" when osm_control_i(C_MENU_AIMSPD_FASTER) = '1' else   -- 9
                 "00";                                                      -- 7 (fast)

   -- Commodore 1351 in proportional mode: POTX/POTY bits 6..1 hold the mouse position modulo
   -- 64, bit 0 is noise. Like the 1351 driver, take the 7-bit difference to the last value as a
   -- signed number and halve it. Moving the mouse up increases POTY, which is the "+up" that
   -- jtframe_mouse_abspos expects. Sampled once per frame (falling edge of VS).
   --
   -- Amiga mouse: X pulses on {right, down} and Y pulses on {left, up}. Each step of the
   -- 2-bit Gray code is one count; the direction tables are the ones the MEGA65 core uses
   -- (mouse_input.vhdl), which give +X for right and +Y for up, the same as the 1351. The
   -- counts are added up over a frame and handed over at VS like the 1351 deltas. One Amiga
   -- count equals one 1351 count, so both mice move the crosshair at the same rate.
   p_mouse : process (clk_main_i)
      variable d     : unsigned(6 downto 0);
      variable bits  : std_logic_vector(3 downto 0);
      variable stepx : integer range -1 to 1;
      variable stepy : integer range -1 to 1;
      variable sx    : signed(8 downto 0);
      variable sy    : signed(8 downto 0);
      variable hx, hy         : signed(9 downto 0);
      variable tx, ty, ox, oy : signed(12 downto 0);
   begin
      if rising_edge(clk_main_i) then
         -- Two-stage synchroniser for the quadrature lines, then edge history
         amq_x_s <= joy_1_right_n_i & joy_1_down_n_i;
         amq_y_s <= joy_1_left_n_i  & joy_1_up_n_i;
         amq_x   <= amq_x_s;
         amq_y   <= amq_y_s;
         amq_x_d <= amq_x;
         amq_y_d <= amq_y;

         stepx := 0;
         bits  := amq_x & amq_x_d;
         case bits is
            when "0010" | "1011" | "1101" | "0100" => stepx :=  1;
            when "1110" | "0111" | "0001" | "1000" => stepx := -1;
            when others                            => null;
         end case;
         stepy := 0;
         bits  := amq_y & amq_y_d;
         case bits is
            when "1110" | "0111" | "0001" | "1000" => stepy :=  1;
            when "0010" | "1011" | "1101" | "0100" => stepy := -1;
            when others                            => null;
         end case;

         -- Saturating per-frame accumulators
         sx := resize(am_acc_x, 9) + stepx;
         sy := resize(am_acc_y, 9) + stepy;
         if sx > 127 then sx := to_signed(127, 9); elsif sx < -127 then sx := to_signed(-127, 9); end if;
         if sy > 127 then sy := to_signed(127, 9); elsif sy < -127 then sy := to_signed(-127, 9); end if;

         vs_d         <= vs;
         mouse_strobe <= '0';
         if vs = '0' and vs_d = '1' then
            mouse_old_x <= unsigned(pot1_x_i(6 downto 0));
            mouse_old_y <= unsigned(pot1_y_i(6 downto 0));

            -- Movement in half counts: the 1351 reports half counts (bit 0 of the POT value),
            -- the Amiga decoder whole counts. Scale by mouse_mul/4 and carry the remainder.
            if amiga_mode = '1' then
               hx := resize(sx, 10) + resize(sx, 10);    -- includes this cycle's step
               hy := resize(sy, 10) + resize(sy, 10);
            else
               d  := unsigned(pot1_x_i(6 downto 0)) - mouse_old_x;
               hx := resize(signed(d), 10);
               d  := unsigned(pot1_y_i(6 downto 0)) - mouse_old_y;
               hy := resize(signed(d), 10);
            end if;
            tx := resize(hx * to_signed(mouse_mul, 4), 13) + resize(mres_x, 13);
            ty := resize(hy * to_signed(mouse_mul, 4), 13) + resize(mres_y, 13);
            -- divide by 4 rounding towards zero, keep the remainder
            if tx < 0 then ox := -shift_right(-tx, 2); else ox := shift_right(tx, 2); end if;
            if ty < 0 then oy := -shift_right(-ty, 2); else oy := shift_right(ty, 2); end if;
            mres_x <= resize(tx - shift_left(ox, 2), 3);
            mres_y <= resize(ty - shift_left(oy, 2), 3);
            if ox > 127 then ox := to_signed(127, 13); elsif ox < -127 then ox := to_signed(-127, 13); end if;
            if oy > 127 then oy := to_signed(127, 13); elsif oy < -127 then oy := to_signed(-127, 13); end if;
            mouse_dx <= std_logic_vector(ox(7 downto 0));
            mouse_dy <= std_logic_vector(oy(7 downto 0));
            am_acc_x <= (others => '0');
            am_acc_y <= (others => '0');

            mouse_strobe <= any_mouse;
         else
            am_acc_x <= sx(7 downto 0);
            am_acc_y <= sy(7 downto 0);
         end if;
      end if;
   end process p_mouse;

   cab_1p     <= keyboard_n(m65_2) & keyboard_n(m65_1);
   coin       <= keyboard_n(m65_6) & keyboard_n(m65_5);

   ---------------------------------------------------------------------------------------------
   -- DIP switches (values as the 68000 reads them, see MAME taito/opwolf.cpp, set opwolf)
   ---------------------------------------------------------------------------------------------

   -- DSWA: 0 unused, 1 continue (0=yes), 2 service mode (0=on), 3 demo sounds (1=on),
   --       5..4 coin A, 7..6 coin B (Taito "World" coinage)
   dsw_a(0) <= '1';
   dsw_a(1) <= not osm_control_i(C_MENU_CONTINUE);
   dsw_a(2) <= not osm_control_i(C_MENU_SERVICE);
   dsw_a(3) <= osm_control_i(C_MENU_DEMOSND);
   dsw_a(5 downto 4) <= "00" when osm_control_i(C_MENU_COINA_4C1C) = '1' else
                        "01" when osm_control_i(C_MENU_COINA_3C1C) = '1' else
                        "10" when osm_control_i(C_MENU_COINA_2C1C) = '1' else
                        "11";
   dsw_a(7 downto 6) <= "10" when osm_control_i(C_MENU_COINB_1C3C) = '1' else
                        "01" when osm_control_i(C_MENU_COINB_1C4C) = '1' else
                        "00" when osm_control_i(C_MENU_COINB_1C6C) = '1' else
                        "11";

   -- DSWB: 1..0 difficulty, 3..2 ammo magazines at start, 5..4 unused,
   --       6 discount when continuing (0=yes), 7 language (1=Japanese)
   dsw_b(1 downto 0) <= "10" when osm_control_i(C_MENU_DIFF_EASY)    = '1' else
                        "01" when osm_control_i(C_MENU_DIFF_HARD)    = '1' else
                        "00" when osm_control_i(C_MENU_DIFF_HARDEST) = '1' else
                        "11";
   dsw_b(3 downto 2) <= "00" when osm_control_i(C_MENU_AMMO_4) = '1' else
                        "01" when osm_control_i(C_MENU_AMMO_5) = '1' else
                        "10" when osm_control_i(C_MENU_AMMO_7) = '1' else
                        "11";
   dsw_b(5 downto 4) <= "11";
   dsw_b(6) <= not osm_control_i(C_MENU_DISCOUNT);
   dsw_b(7) <= osm_control_i(C_MENU_JAPANESE);

   ---------------------------------------------------------------------------------------------
   -- The game
   ---------------------------------------------------------------------------------------------

   i_game : entity work.jtrastan_m65
      port map (
         rst            => reset,
         clk            => clk_main_i,

         pxl_cen        => pxl_cen,
         pxl2_cen       => pxl2_cen,
         red            => video_red_o,
         green          => video_green_o,
         blue           => video_blue_o,
         LHBL           => lhbl,
         LVBL           => lvbl,
         HS             => video_hs_o,
         VS             => vs,

         snd_left       => audio_left_o,
         snd_right      => audio_right_o,

         cab_1p         => cab_1p,
         coin           => coin,
         joystick1      => joystick1,
         joystick2      => joystick2,
         service        => keyboard_n(m65_9),
         tilt           => '1',
         dip_test       => '1',
         dip_pause      => keyboard_n(m65_capslock) and not pause_i,
         hold           => pause_i or not keyboard_n(m65_capslock),
         dipsw          => dsw_b & dsw_a,
         dip_flip       => open,
         gun_joy        => gun_joy,
         mouse_dx       => mouse_dx,
         mouse_dy       => mouse_dy,
         mouse_strobe   => mouse_strobe,
         gun_sensty     => gun_sensty,
         crosshair_en   => osm_control_i(C_MENU_CROSSHAIR),

         main_addr      => main_addr,
         main_cs        => main_cs,
         main_data      => main_data,
         main_ok        => main_ok,
         snd_addr       => snd_addr,
         snd_cs         => snd_cs,
         snd_data       => snd_data16(7 downto 0),
         snd_ok         => snd_ok,
         pcm0_addr      => pcm0_addr,
         pcm0_cs        => pcm0_cs,
         pcm0_data      => pcm0_data16(7 downto 0),
         pcm0_ok        => pcm0_ok,
         pcm1_addr      => pcm1_addr,
         pcm1_cs        => pcm1_cs,
         pcm1_data      => pcm1_data16(7 downto 0),
         pcm1_ok        => pcm1_ok,
         scr0rom_addr   => scr0_addr,
         scr0rom_cs     => scr0_cs,
         scr0rom_data   => scr0_data,
         scr0rom_ok     => scr0_ok,
         scr1rom_addr   => scr1_addr,
         scr1rom_cs     => scr1_cs,
         scr1rom_data   => scr1_data,
         scr1rom_ok     => scr1_ok,
         orom_addr      => obj_addr,
         orom_cs        => obj_cs,
         orom_data      => obj_data,
         orom_ok        => obj_ok,
         cchip_mask_addr  => cchip_mask_addr,
         cchip_mask_data  => cchip_mask_data,
         cchip_eprom_addr => cchip_eprom_addr,
         cchip_eprom_data => cchip_eprom_data
      ); -- i_game

   video_vs_o     <= vs;

   video_ce_o     <= pxl_cen;
   video_ce_ovl_o <= pxl2_cen;       -- OSM overlay runs at the scandoubled pixel rate (640 x 480)
   video_hblank_o <= not lhbl;
   video_vblank_o <= not lvbl;

   ---------------------------------------------------------------------------------------------
   -- CPU code, sound code and ADPCM samples from HyperRAM
   ---------------------------------------------------------------------------------------------

   hr_cs <= pcm1_cs & pcm0_cs & snd_cs & main_cs;

   main_ok <= hr_ok(0);
   snd_ok  <= hr_ok(1);
   pcm0_ok <= hr_ok(2);
   pcm1_ok <= hr_ok(3);

   i_hr_rom_cache : entity work.hr_rom_cache
      generic map (
         G_NUM       => 4,
         G_LINES_LD2 => 3,                                          -- 8 lines x 16 bytes per client
         G_WIDE      => "0001",                                     -- the 68000 reads 16-bit words
         G_BASE_0    => to_integer(unsigned(C_HMAP_OPWOLF_MAIN)) * 4096,
         G_BASE_1    => to_integer(unsigned(C_HMAP_OPWOLF_SND))  * 4096,
         G_BASE_2    => to_integer(unsigned(C_HMAP_OPWOLF_PCM))  * 4096,
         G_BASE_3    => to_integer(unsigned(C_HMAP_OPWOLF_PCM))  * 4096
      )
      port map (
         clk_i                 => clk_main_i,
         rst_i                 => reset,
         hr_rst_i              => hr_reset_i,
         cs_i                  => hr_cs,
         addr_0_i              => '0' & main_addr & '0',            -- word address -> byte address
         addr_1_i              => x"0" & snd_addr,
         addr_2_i              => '0' & pcm0_addr,
         addr_3_i              => '0' & pcm1_addr,
         data_0_o              => main_data,
         data_1_o              => snd_data16,
         data_2_o              => pcm0_data16,
         data_3_o              => pcm1_data16,
         ok_o                  => hr_ok,
         m_avm_write_o         => hr_write_o,
         m_avm_read_o          => hr_read_o,
         m_avm_address_o       => hr_address_o,
         m_avm_writedata_o     => hr_writedata_o,
         m_avm_byteenable_o    => hr_byteenable_o,
         m_avm_burstcount_o    => hr_burstcount_o,
         m_avm_readdata_i      => hr_readdata_i,
         m_avm_readdatavalid_i => hr_readdatavalid_i,
         m_avm_waitrequest_i   => hr_waitrequest_i,
         miss_count_o          => open,
         clr_i                 => reset_hard_i,
         error_o               => hr_error_o
      ); -- i_hr_rom_cache

   ---------------------------------------------------------------------------------------------
   -- Tile ROM (PC080SN, 512 kB) in BRAM
   --
   -- Each 32-bit word is {byte 4n+3, 4n+2, 4n+1, 4n} of rastan_scr.rom, i.e. one BRAM per byte lane.
   -- The two scroll layers share port A: on alternate clock cycles the port reads for layer 0
   -- and for layer 1. *_ok is only high while the stored data matches the current address.
   ---------------------------------------------------------------------------------------------

   scr_issue_addr <= scr0_addr(18 downto 2) when scr_turn = '0' else scr1_addr(18 downto 2);
   scr_rom_addr   <= scr_issue_addr;

   p_scr_arb : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         scr_turn    <= not scr_turn;
         scr_turn_d  <= scr_turn;
         scr_pending <= scr_issue_addr;

         -- The BRAM output belongs to the address issued in the previous cycle. Data and tag
         -- are stored together, so a layer's tag always describes its data register.
         if scr_turn_d = '0' then
            scr0_q   <= scr_rom_q;
            scr_tag0 <= scr_pending;
            scr_val0 <= '1';
         else
            scr1_q   <= scr_rom_q;
            scr_tag1 <= scr_pending;
            scr_val1 <= '1';
         end if;

         if reset = '1' then
            scr_val0 <= '0';
            scr_val1 <= '0';
         end if;
      end if;
   end process p_scr_arb;

   scr0_data <= scr0_q;
   scr1_data <= scr1_q;
   scr0_ok   <= scr0_cs and scr_val0 when scr_tag0 = scr0_addr(18 downto 2) else '0';
   scr1_ok   <= scr1_cs and scr_val1 when scr_tag1 = scr1_addr(18 downto 2) else '0';

   g_scr_rom : for lane in 0 to 3 generate
      signal dn_we : std_logic;
   begin
      dn_we <= dn_scr_wr_i when unsigned(dn_addr_i(1 downto 0)) = lane else '0';

      i_scr_rom : entity work.dualport_2clk_ram
         generic map (
            ADDR_WIDTH => 17,
            DATA_WIDTH => 8,
            FALLING_A  => false,
            FALLING_B  => true                                      -- QNICE port
         )
         port map (
            clock_a    => clk_main_i,
            address_a  => scr_rom_addr,
            q_a        => scr_rom_q(8*lane+7 downto 8*lane),

            clock_b    => dn_clk_i,
            address_b  => dn_addr_i(18 downto 2),
            data_b     => dn_data_i,
            wren_b     => dn_we,
            q_b        => open
         ); -- i_scr_rom
   end generate g_scr_rom;

   ---------------------------------------------------------------------------------------------
   -- Sprite ROM (PC090OJ, 512 kB) in BRAM, same layout as the tile ROM, single client
   ---------------------------------------------------------------------------------------------

   p_obj : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         obj_tag <= obj_addr(18 downto 2);
         obj_val <= not reset;
      end if;
   end process p_obj;

   obj_data <= obj_rom_q;
   obj_ok   <= obj_cs and obj_val when obj_tag = obj_addr(18 downto 2) else '0';

   g_obj_rom : for lane in 0 to 3 generate
      signal dn_we : std_logic;
   begin
      dn_we <= dn_obj_wr_i when unsigned(dn_addr_i(1 downto 0)) = lane else '0';

      i_obj_rom : entity work.dualport_2clk_ram
         generic map (
            ADDR_WIDTH => 17,
            DATA_WIDTH => 8,
            FALLING_A  => false,
            FALLING_B  => true                                      -- QNICE port
         )
         port map (
            clock_a    => clk_main_i,
            address_a  => obj_addr(18 downto 2),
            q_a        => obj_rom_q(8*lane+7 downto 8*lane),

            clock_b    => dn_clk_i,
            address_b  => dn_addr_i(18 downto 2),
            data_b     => dn_data_i,
            wren_b     => dn_we,
            q_b        => open
         ); -- i_obj_rom
   end generate g_obj_rom;

   ---------------------------------------------------------------------------------------------
   -- C-chip ROMs in BRAM: uPD78C11 mask ROM (4 kB, cchip.zip) and EPROM (8 kB, b20-18.73)
   ---------------------------------------------------------------------------------------------

   i_cchip_mask : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH => 12,
         DATA_WIDTH => 8,
         FALLING_A  => false,
         FALLING_B  => true                                         -- QNICE port
      )
      port map (
         clock_a    => clk_main_i,
         address_a  => cchip_mask_addr,
         q_a        => cchip_mask_data,

         clock_b    => dn_clk_i,
         address_b  => dn_addr_i(11 downto 0),
         data_b     => dn_data_i,
         wren_b     => dn_mask_wr_i,
         q_b        => open
      ); -- i_cchip_mask

   i_cchip_eprom : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH => 13,
         DATA_WIDTH => 8,
         FALLING_A  => false,
         FALLING_B  => true                                         -- QNICE port
      )
      port map (
         clock_a    => clk_main_i,
         address_a  => cchip_eprom_addr,
         q_a        => cchip_eprom_data,

         clock_b    => dn_clk_i,
         address_b  => dn_addr_i(12 downto 0),
         data_b     => dn_data_i,
         wren_b     => dn_eprom_wr_i,
         q_b        => open
      ); -- i_cchip_eprom

   ---------------------------------------------------------------------------------------------
   -- Keyboard
   ---------------------------------------------------------------------------------------------

   i_keyboard : entity work.keyboard
      port map (
         clk_main_i      => clk_main_i,
         key_num_i       => kb_key_num_i,
         key_pressed_n_i => kb_key_pressed_n_i,
         example_n_o     => keyboard_n
      ); -- i_keyboard

end architecture synthesis;
